import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';

import 'conexao_alimentador.dart';

/// Transporte via Bluetooth Low Energy usando o Nordic UART Service.
///
/// O firmware anuncia o serviço `6E400001-...`, recebe comandos na
/// characteristic RX (`6E400002-...`) e responde por notificação na TX
/// (`6E400003-...`). Cada comando é uma linha terminada em `\n`.
class ConexaoBle implements ConexaoAlimentador {
  ConexaoBle._(this.dispositivo);

  /// UUID do serviço NUS anunciado pelo firmware.
  static const String uuidServico = '6e400001-b5a3-f393-e0a9-e50e24dcca9e';

  static const String _uuidRx = '6e400002-b5a3-f393-e0a9-e50e24dcca9e';
  static const String _uuidTx = '6e400003-b5a3-f393-e0a9-e50e24dcca9e';

  static const Duration _timeoutResposta = Duration(seconds: 8);

  final BluetoothDevice dispositivo;

  BluetoothCharacteristic? _rx;
  BluetoothCharacteristic? _tx;
  StreamSubscription<List<int>>? _assinatura;
  StreamSubscription<BluetoothConnectionState>? _estadoAssinatura;

  final StringBuffer _buffer = StringBuffer();
  Completer<String>? _esperando;
  Future<void> _fila = Future<void>.value();
  bool _fechado = false;

  /// Conecta, descobre os serviços e valida que o firmware tem o NUS.
  static Future<ConexaoBle> conectar(BluetoothDevice dispositivo) async {
    final conexao = ConexaoBle._(dispositivo);
    await conexao._iniciar();
    return conexao;
  }

  @override
  String get nome {
    final anunciado = dispositivo.platformName.isNotEmpty
        ? dispositivo.platformName
        : dispositivo.advName;
    return anunciado.isNotEmpty ? anunciado : 'Alimentador';
  }

  @override
  String get descricao => 'Bluetooth • ${dispositivo.remoteId.str}';

  @override
  TipoConexao get tipo => TipoConexao.bluetooth;

  /// Mensagem curta e legível para erros do plugin.
  static String descreverErro(Object erro) {
    if (erro is FlutterBluePlusException) {
      final motivo = erro.description ?? 'erro ${erro.code}';
      return '${erro.function}: $motivo';
    }

    final texto = erro.toString();
    return texto.startsWith('Exception: ') ? texto.substring(11) : texto;
  }

  Future<void> _iniciar() async {
    // Uma tentativa anterior pode ter deixado o ESP32 ocupado: garante que
    // não existe conexão pendurada antes de abrir a nova.
    if (dispositivo.isConnected) {
      try {
        await dispositivo.disconnect();
      } catch (_) {
        // já estava desconectado
      }
    }

    try {
      debugPrint('[BLE] conectando em ${dispositivo.remoteId.str}');

      await dispositivo.connect(
        license: License.nonprofit,
        timeout: const Duration(seconds: 15),
        mtu: 512,
      );

      debugPrint('[BLE] conectado, descobrindo serviços');

      final servicos = await dispositivo.discoverServices(timeout: 15);

      BluetoothService? servico;
      for (final s in servicos) {
        if (s.uuid.toString().toLowerCase() == uuidServico) {
          servico = s;
          break;
        }
      }

      if (servico == null) {
        final vistos = servicos.map((s) => s.uuid.toString()).join(', ');
        throw Exception(
          'Serviço do alimentador não encontrado. '
          'Serviços vistos: ${vistos.isEmpty ? "nenhum" : vistos}',
        );
      }

      for (final c in servico.characteristics) {
        final uuid = c.uuid.toString().toLowerCase();
        if (uuid == _uuidRx) _rx = c;
        if (uuid == _uuidTx) _tx = c;
      }

      if (_rx == null || _tx == null) {
        throw Exception(
          'Características Bluetooth incompletas no alimentador.',
        );
      }

      // Assina antes de ligar as notificações para não perder a primeira
      // resposta do firmware.
      _assinatura = _tx!.onValueReceived.listen(_aoReceber);
      await _tx!.setNotifyValue(true);

      _estadoAssinatura = dispositivo.connectionState.listen((estado) {
        if (estado == BluetoothConnectionState.disconnected && !_fechado) {
          _concluirErro('A conexão Bluetooth caiu.');
        }
      });

      debugPrint('[BLE] pronto para enviar comandos');
    } catch (erro) {
      debugPrint('[BLE] falha ao iniciar: ${descreverErro(erro)}');

      await _assinatura?.cancel();
      _assinatura = null;
      _rx = null;
      _tx = null;

      try {
        await dispositivo.disconnect();
      } catch (_) {
        // já pode estar desconectado
      }

      rethrow;
    }
  }

  void _aoReceber(List<int> dados) {
    _buffer.write(utf8.decode(dados, allowMalformed: true));
    var texto = _buffer.toString();

    while (true) {
      final fim = texto.indexOf('\n');
      if (fim < 0) break;

      final linha = texto.substring(0, fim).replaceAll('\r', '').trim();
      texto = texto.substring(fim + 1);

      if (linha.isEmpty) continue;

      final espera = _esperando;
      if (espera != null && !espera.isCompleted) {
        espera.complete(linha);
      }
    }

    _buffer.clear();
    _buffer.write(texto);
  }

  void _concluirErro(String mensagem) {
    final espera = _esperando;
    if (espera != null && !espera.isCompleted) {
      espera.completeError(Exception(mensagem));
    }
  }

  /// Serializa os comandos: um por vez, para não misturar respostas.
  Future<String> _enviar(String comando) {
    final resultado = _fila.then((_) => _executar(comando));
    _fila = resultado.then((_) {}, onError: (_) {});
    return resultado;
  }

  Future<String> _executar(String comando) async {
    if (_fechado) {
      throw Exception('Conexão Bluetooth encerrada.');
    }

    final tx = _tx;

    if (_rx == null || tx == null) {
      throw Exception('Bluetooth não conectado.');
    }

    _buffer.clear();
    final espera = Completer<String>();
    _esperando = espera;

    try {
      await tx.write(
        utf8.encode('$comando\n'),
        withoutResponse: false,
        timeout: 8,
      );

      final resposta = await espera.future.timeout(_timeoutResposta);
      debugPrint('[BLE] $comando -> $resposta');
      return resposta;
    } on TimeoutException {
      throw Exception('O alimentador não respondeu ao comando "$comando".');
    } finally {
      _esperando = null;
    }
  }

  /// Remove o prefixo `OK|` da resposta do firmware.
  String _payload(String resposta) {
    final separador = resposta.indexOf('|');
    return separador < 0 ? resposta : resposta.substring(separador + 1);
  }

  @override
  Future<bool> lerEstado() async {
    return _payload(await _enviar('ESTADO')) == 'aberto';
  }

  @override
  Future<bool> alternar() async {
    return _payload(await _enviar('ALTERNAR')) == 'aberto';
  }

  @override
  Future<List<String>> listarHorarios() async {
    final corpo = _payload(await _enviar('LISTA'));
    return corpo.split(',').where((hora) => hora.isNotEmpty).toList();
  }

  @override
  Future<void> adicionarHorario(String hora) async {
    await _enviar('ADD|$hora');
  }

  @override
  Future<void> removerHorario(String hora) async {
    await _enviar('DEL|$hora');
  }

  @override
  Future<void> configurarWifi(String ssid, String senha) async {
    final resposta = await _enviar('WIFI|$ssid|$senha');
    if (resposta.startsWith('ERRO')) {
      throw Exception(_payload(resposta));
    }
  }

  @override
  Future<void> sincronizarHorario(DateTime agora) async {
    final epoch = agora.millisecondsSinceEpoch ~/ 1000;
    final offset = agora.timeZoneOffset.inMinutes;

    final resposta = await _enviar('HORA|$epoch|$offset');
    if (resposta.startsWith('ERRO')) {
      throw Exception(_payload(resposta));
    }
  }

  @override
  Future<void> fechar() async {
    if (_fechado) return;
    _fechado = true;

    // Libera qualquer comando que ainda esteja esperando resposta.
    _concluirErro('Conexão encerrada.');

    await _assinatura?.cancel();
    _assinatura = null;

    await _estadoAssinatura?.cancel();
    _estadoAssinatura = null;

    try {
      await dispositivo.disconnect();
    } catch (_) {
      // já pode estar desconectado
    }
  }
}
