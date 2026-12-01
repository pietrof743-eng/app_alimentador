import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:permission_handler/permission_handler.dart';

import '../models/alimentador.dart';
import '../services/conexao_ble.dart';
import '../services/conexao_http.dart';
import 'tela_controle.dart';

/// Tela inicial com os dois modos de conexão: rede local (Wi-Fi) e Bluetooth.
class TelaDescoberta extends StatelessWidget {
  const TelaDescoberta({super.key});

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Alimentadores'),
          centerTitle: true,
          bottom: const TabBar(
            tabs: [
              Tab(icon: Icon(Icons.wifi), text: 'Wi-Fi'),
              Tab(icon: Icon(Icons.bluetooth), text: 'Bluetooth'),
            ],
          ),
        ),
        body: const TabBarView(
          children: [
            _AbaWifi(),
            _AbaBluetooth(),
          ],
        ),
      ),
    );
  }
}

// ============================================================
//  Aba Wi-Fi (descoberta UDP, comportamento original)
// ============================================================
class _AbaWifi extends StatefulWidget {
  const _AbaWifi();

  @override
  State<_AbaWifi> createState() => _AbaWifiState();
}

class _AbaWifiState extends State<_AbaWifi>
    with AutomaticKeepAliveClientMixin {
  static const int portaUdp = 10871;
  static const int duracaoBuscaSegundos = 5;

  RawDatagramSocket? _socket;
  Timer? _timer;
  bool _buscando = false;

  final Map<String, Alimentador> _encontrados = {};

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    buscar();
  }

  @override
  void dispose() {
    _pararEscuta();
    super.dispose();
  }

  Future<void> buscar() async {
    await _pararEscuta();

    setState(() {
      _buscando = true;
      _encontrados.clear();
    });

    try {
      _socket = await RawDatagramSocket.bind(
        InternetAddress.anyIPv4,
        portaUdp,
        reuseAddress: true,
      );

      _socket?.listen((evento) {
        if (evento != RawSocketEvent.read) return;

        final pacote = _socket?.receive();

        if (pacote == null) return;

        final mensagem = utf8.decode(pacote.data, allowMalformed: true).trim();
        final partes = mensagem.split('|');

        if (partes.length != 3 || partes[0] != 'ALIMENTADOR') return;

        final ip = partes[1];
        final porta = int.tryParse(partes[2]);

        if (porta == null) return;

        final ipOrigem = pacote.address.address;

        if (ip != ipOrigem) return;

        final alimentador = Alimentador(ip: ip, porta: porta);

        if (mounted && !_encontrados.containsKey(ip)) {
          setState(() {
            _encontrados[ip] = alimentador;
          });
        }
      });

      _timer = Timer(
        Duration(seconds: duracaoBuscaSegundos),
        () {
          if (mounted) {
            setState(() {
              _buscando = false;
            });
          }
        },
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Erro ao escutar UDP: $e')),
        );

        setState(() {
          _buscando = false;
        });
      }
    }
  }

  Future<void> _pararEscuta() async {
    _timer?.cancel();
    _timer = null;

    _socket?.close();
    _socket = null;
  }

  void _abrir(Alimentador alimentador) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => TelaControle(conexao: ConexaoHttp(alimentador)),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);

    final lista = _encontrados.values.toList();

    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        children: [
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: _buscando ? null : buscar,
              icon: _buscando
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const Icon(Icons.search),
              label: Text(
                _buscando ? 'Procurando...' : 'Procurar alimentadores',
              ),
            ),
          ),
          const SizedBox(height: 20),
          Expanded(
            child: lista.isEmpty
                ? Center(
                    child: Text(
                      _buscando
                          ? 'Procurando na rede local...'
                          : 'Nenhum alimentador encontrado.',
                      textAlign: TextAlign.center,
                      style: const TextStyle(fontSize: 17),
                    ),
                  )
                : ListView.separated(
                    itemCount: lista.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 10),
                    itemBuilder: (context, indice) {
                      final alimentador = lista[indice];

                      return Card(
                        child: ListTile(
                          leading: const Icon(Icons.devices_other),
                          title: Text(alimentador.nome),
                          subtitle: Text(alimentador.url),
                          trailing: const Icon(Icons.chevron_right),
                          onTap: () => _abrir(alimentador),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

// ============================================================
//  Aba Bluetooth (varredura BLE)
// ============================================================
class _AbaBluetooth extends StatefulWidget {
  const _AbaBluetooth();

  @override
  State<_AbaBluetooth> createState() => _AbaBluetoothState();
}

class _AbaBluetoothState extends State<_AbaBluetooth>
    with AutomaticKeepAliveClientMixin {
  final Map<String, ScanResult> _resultados = {};

  StreamSubscription<List<ScanResult>>? _subResultados;
  StreamSubscription<bool>? _subProcurando;

  bool _procurando = false;
  bool _ligado = true;
  String? _erro;
  String? _conectando;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _preparar();
  }

  @override
  void dispose() {
    _subResultados?.cancel();
    _subProcurando?.cancel();
    FlutterBluePlus.stopScan();
    super.dispose();
  }

  Future<bool> _pedirPermissoes() async {
    if (!Platform.isAndroid) return true;

    final scan = await Permission.bluetoothScan.request();
    final connect = await Permission.bluetoothConnect.request();

    if (scan.isGranted && connect.isGranted) return true;

    // Android 11 ou anterior exige localização para varrer BLE.
    final localizacao = await Permission.locationWhenInUse.request();
    return localizacao.isGranted;
  }

  Future<void> _atualizarEstadoAdaptador() async {
    var estado = FlutterBluePlus.adapterStateNow;

    if (estado == BluetoothAdapterState.unknown) {
      try {
        estado = await FlutterBluePlus.adapterState
            .first
            .timeout(const Duration(seconds: 3));
      } catch (_) {
        estado = BluetoothAdapterState.unknown;
      }
    }

    if (mounted) {
      setState(() {
        _ligado = estado == BluetoothAdapterState.on;
      });
    }
  }

  Future<void> _preparar() async {
    final permitido = await _pedirPermissoes();

    if (!permitido) {
      if (mounted) {
        setState(() {
          _erro = 'Permissão de Bluetooth negada. '
              'Autorize nas configurações do aplicativo.';
        });
      }
      return;
    }

    await _atualizarEstadoAdaptador();

    if (mounted && _ligado) {
      await _procurar();
    }
  }

  Future<void> _ligarBluetooth() async {
    setState(() {
      _erro = null;
    });

    try {
      await FlutterBluePlus.turnOn();
      await _atualizarEstadoAdaptador();

      if (mounted && _ligado) {
        await _procurar();
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _erro = 'Não foi possível ligar o Bluetooth. '
              'Ative manualmente nas configurações do celular.';
        });
      }
    }
  }

  Future<void> _procurar() async {
    setState(() {
      _erro = null;
      _resultados.clear();
    });

    if (!_ligado) {
      setState(() {
        _erro = 'Bluetooth desligado. Ative o Bluetooth do celular.';
      });
      return;
    }

    await FlutterBluePlus.stopScan();

    _subResultados ??= FlutterBluePlus.onScanResults.listen(
      _atualizarResultados,
    );
    _subProcurando ??= FlutterBluePlus.isScanning.listen((procurando) {
      if (mounted) {
        setState(() {
          _procurando = procurando;
        });
      }
    });

    try {
      await FlutterBluePlus.startScan(
        timeout: const Duration(seconds: 10),
        androidUsesFineLocation: false,
      );
    } catch (e) {
      if (mounted) {
        setState(() {
          _erro = 'Não foi possível procurar: $e';
        });
      }
    }
  }

  /// Nome realmente anunciado pelo dispositivo (vazio quando não anunciou).
  String _nomeAnunciado(ScanResult resultado) {
    if (resultado.advertisementData.advName.isNotEmpty) {
      return resultado.advertisementData.advName;
    }
    return resultado.device.platformName;
  }

  bool _anunciaServico(ScanResult resultado) {
    return resultado.advertisementData.serviceUuids.any(
      (uuid) => uuid.toString().toLowerCase() == ConexaoBle.uuidServico,
    );
  }

  /// Aceita o dispositivo pelo nome ("Alimentador-...") ou pela UUID do
  /// serviço NUS, já que alguns celulares não recebem o nome no anúncio.
  bool _ehAlimentador(ScanResult resultado) {
    if (_nomeAnunciado(resultado).toLowerCase().startsWith('alimentador')) {
      return true;
    }

    return _anunciaServico(resultado);
  }

  String _rotulo(ScanResult resultado) {
    final nome = _nomeAnunciado(resultado);
    return nome.isNotEmpty ? nome : 'Alimentador sem nome';
  }

  /// Final do endereço, para diferenciar dois anúncios do mesmo aparelho.
  String _endereco(ScanResult resultado) {
    final id = resultado.device.remoteId.str;
    return id.length > 8 ? id.substring(id.length - 8) : id;
  }

  void _atualizarResultados(List<ScanResult> lista) {
    if (!mounted) return;

    var mudou = false;

    for (final resultado in lista) {
      if (!_ehAlimentador(resultado)) continue;

      final id = resultado.device.remoteId.str;
      final atual = _resultados[id];

      if (atual == null || resultado.rssi > atual.rssi) {
        _resultados[id] = resultado;
        mudou = true;
      }
    }

    if (mudou) {
      setState(() {});
    }
  }

  /// Um mesmo ESP32 pode chegar em mais de um relatório de anúncio (um com
  /// nome, outro sem). Agrupamos pelo nome para não listar o mesmo aparelho
  /// duas vezes; se nenhum anúncio trouxe nome, mostramos os endereços.
  List<ScanResult> _listaParaExibir() {
    final porNome = <String, ScanResult>{};
    final semNome = <String, ScanResult>{};

    for (final resultado in _resultados.values) {
      final nome = _nomeAnunciado(resultado);

      if (nome.isEmpty) {
        semNome[resultado.device.remoteId.str] = resultado;
        continue;
      }

      final chave = nome.toLowerCase();
      final atual = porNome[chave];

      if (atual == null || resultado.rssi > atual.rssi) {
        porNome[chave] = resultado;
      }
    }

    final lista = porNome.isNotEmpty ? porNome.values : semNome.values;
    return lista.toList()..sort((a, b) => b.rssi.compareTo(a.rssi));
  }

  Future<void> _conectar(ScanResult resultado) async {
    final id = resultado.device.remoteId.str;

    setState(() {
      _conectando = id;
      _erro = null;
    });

    ConexaoBle? conexao;

    try {
      await FlutterBluePlus.stopScan();

      try {
        conexao = await ConexaoBle.conectar(resultado.device);
      } catch (primeiroErro) {
        // O ESP32 pode estar ocupado com a tentativa anterior. Desconecta,
        // espera um instante e tenta mais uma vez.
        debugPrint(
          '[BLE] 1ª tentativa falhou: '
          '${ConexaoBle.descreverErro(primeiroErro)}',
        );

        try {
          await resultado.device.disconnect();
        } catch (_) {
          // já estava desconectado
        }

        await Future<void>.delayed(const Duration(seconds: 1));
        conexao = await ConexaoBle.conectar(resultado.device);
      }

      if (!mounted) {
        await conexao.fechar();
        return;
      }

      await Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => TelaControle(conexao: conexao!),
        ),
      );
    } catch (erro) {
      if (mounted) {
        setState(() {
          _erro = 'Não foi possível conectar: '
              '${ConexaoBle.descreverErro(erro)}. '
              'Toque em "Procurar alimentadores" e tente de novo.';
        });
      }

      await conexao?.fechar();
    } finally {
      if (mounted) {
        setState(() {
          _conectando = null;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);

    final tema = Theme.of(context);
    final lista = _listaParaExibir();

    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        children: [
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: _procurando
                  ? null
                  : (_ligado ? _procurar : _ligarBluetooth),
              icon: _procurando
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : Icon(_ligado ? Icons.search : Icons.bluetooth_disabled),
              label: Text(
                _procurando
                    ? 'Procurando...'
                    : (_ligado
                        ? 'Procurar alimentadores'
                        : 'Ligar Bluetooth'),
              ),
            ),
          ),
          if (_erro != null) ...[
            const SizedBox(height: 12),
            Card(
              color: tema.colorScheme.errorContainer,
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Row(
                  children: [
                    Icon(
                      Icons.error_outline,
                      color: tema.colorScheme.onErrorContainer,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        _erro!,
                        style: TextStyle(
                          color: tema.colorScheme.onErrorContainer,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
          const SizedBox(height: 16),
          Expanded(
            child: lista.isEmpty
                ? Center(
                    child: Text(
                      _procurando
                          ? 'Procurando dispositivos Bluetooth...'
                          : 'Nenhum alimentador Bluetooth encontrado.',
                      textAlign: TextAlign.center,
                      style: const TextStyle(fontSize: 17),
                    ),
                  )
                : ListView.separated(
                    itemCount: lista.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 10),
                    itemBuilder: (context, indice) {
                      final resultado = lista[indice];
                      final id = resultado.device.remoteId.str;
                      final conectando = _conectando == id;

                      return Card(
                        child: ListTile(
                          leading: const Icon(Icons.bluetooth),
                          title: Text(_rotulo(resultado)),
                          subtitle: Text(
                            'Sinal ${resultado.rssi} dBm • '
                            '${_endereco(resultado)}',
                          ),
                          trailing: conectando
                              ? const SizedBox(
                                  width: 20,
                                  height: 20,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : const Icon(Icons.chevron_right),
                          onTap: _conectando == null
                              ? () => _conectar(resultado)
                              : null,
                        ),
                      );
                    },
                  ),
          ),
          if (Platform.isAndroid)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                'No Android 11 ou anterior, a localização do celular '
                'precisa estar ligada para encontrar dispositivos.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 12,
                  color: tema.colorScheme.outline,
                ),
              ),
            ),
        ],
      ),
    );
  }
}
