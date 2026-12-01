import 'package:http/http.dart' as http;

import '../models/alimentador.dart';
import 'conexao_alimentador.dart';

/// Transporte via rede local (endpoints HTTP do ESP32).
class ConexaoHttp implements ConexaoAlimentador {
  ConexaoHttp(this.alimentador);

  final Alimentador alimentador;

  static const Duration _timeout = Duration(seconds: 6);

  @override
  String get nome => alimentador.nome;

  @override
  String get descricao => alimentador.url;

  @override
  TipoConexao get tipo => TipoConexao.wifi;

  Future<String> _get(String caminho, [Map<String, String>? parametros]) async {
    var uri = Uri.parse('${alimentador.url}$caminho');
    if (parametros != null) {
      uri = uri.replace(queryParameters: parametros);
    }

    final resposta = await http.get(uri).timeout(_timeout);

    if (resposta.statusCode >= 400) {
      throw Exception('ESP32 respondeu ${resposta.statusCode}');
    }

    return resposta.body.trim();
  }

  @override
  Future<bool> lerEstado() async {
    return (await _get('/estado')) == 'aberto';
  }

  @override
  Future<bool> alternar() async {
    return (await _get('/alternar')) == 'aberto';
  }

  @override
  Future<List<String>> listarHorarios() async {
    final corpo = await _get('/lista');
    return corpo.split(',').where((hora) => hora.isNotEmpty).toList();
  }

  @override
  Future<void> adicionarHorario(String hora) async {
    await _get('/add', {'t': hora});
  }

  @override
  Future<void> removerHorario(String hora) async {
    await _get('/del', {'t': hora});
  }

  @override
  Future<void> configurarWifi(String ssid, String senha) async {
    final resposta = await _get('/config', {'ssid': ssid, 'pass': senha});
    if (resposta.startsWith('ERRO')) {
      throw Exception(resposta);
    }
  }

  @override
  Future<void> sincronizarHorario(DateTime agora) async {
    final resposta = await _get('/hora', {
      't': (agora.millisecondsSinceEpoch ~/ 1000).toString(),
      'tz': agora.timeZoneOffset.inMinutes.toString(),
    });

    if (resposta.startsWith('ERRO')) {
      throw Exception(resposta);
    }
  }

  @override
  Future<void> fechar() async {}
}
