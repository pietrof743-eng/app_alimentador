import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../services/conexao_alimentador.dart';

/// Configurações do alimentador: rede Wi-Fi e sincronização de horário.
class TelaConfiguracoes extends StatefulWidget {
  const TelaConfiguracoes({super.key, required this.conexao});

  final ConexaoAlimentador conexao;

  @override
  State<TelaConfiguracoes> createState() => _TelaConfiguracoesState();
}

class _TelaConfiguracoesState extends State<TelaConfiguracoes> {
  final TextEditingController _ssidController = TextEditingController();
  final TextEditingController _senhaController = TextEditingController();

  bool _mostrarSenha = false;
  bool _enviando = false;
  bool _sincronizando = false;
  String? _mensagem;
  bool _mensagemDeErro = false;

  @override
  void initState() {
    super.initState();
    _carregarSsidSalvo();
  }

  @override
  void dispose() {
    _ssidController.dispose();
    _senhaController.dispose();
    super.dispose();
  }

  Future<void> _carregarSsidSalvo() async {
    final prefs = await SharedPreferences.getInstance();
    final salvo = prefs.getString('ssid');

    if (salvo != null && salvo.isNotEmpty && mounted) {
      setState(() {
        _ssidController.text = salvo;
      });
    }
  }

  void _avisar(String mensagem, {required bool erro}) {
    if (!mounted) return;

    setState(() {
      _mensagem = mensagem;
      _mensagemDeErro = erro;
    });
  }

  String _formatarDataHora(DateTime data) {
    String dois(int valor) => valor.toString().padLeft(2, '0');

    return '${dois(data.day)}/${dois(data.month)}/${data.year} '
        '${dois(data.hour)}:${dois(data.minute)}';
  }

  Future<void> _enviarWifi() async {
    final ssid = _ssidController.text.trim();
    final senha = _senhaController.text;

    if (ssid.isEmpty) {
      _avisar('Informe o nome da rede (SSID).', erro: true);
      return;
    }

    setState(() {
      _enviando = true;
      _mensagem = null;
    });

    try {
      await widget.conexao.configurarWifi(ssid, senha);

      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('ssid', ssid);

      _avisar(
        'Configuração enviada. O alimentador vai tentar reconectar.',
        erro: false,
      );
    } catch (e) {
      _avisar('Falha ao enviar: $e', erro: true);
    } finally {
      if (mounted) {
        setState(() {
          _enviando = false;
        });
      }
    }
  }

  Future<void> _sincronizarHorario() async {
    final agora = DateTime.now();

    setState(() {
      _sincronizando = true;
      _mensagem = null;
    });

    try {
      await widget.conexao.sincronizarHorario(agora);
      _avisar(
        'Horário ${_formatarDataHora(agora)} enviado para o alimentador.',
        erro: false,
      );
    } catch (e) {
      _avisar('Falha ao sincronizar: $e', erro: true);
    } finally {
      if (mounted) {
        setState(() {
          _sincronizando = false;
        });
      }
    }
  }

  Widget _tituloSecao(String texto) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Text(
        texto,
        style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final ehBluetooth = widget.conexao.tipo == TipoConexao.bluetooth;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Configurações'),
        centerTitle: true,
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            child: ListTile(
              leading: Icon(ehBluetooth ? Icons.bluetooth : Icons.wifi),
              title: Text(widget.conexao.nome),
              subtitle: Text(widget.conexao.descricao),
            ),
          ),
          const SizedBox(height: 24),
          _tituloSecao('Rede Wi-Fi do alimentador'),
          Text(
            'O alimentador vai gravar esses dados e tentar se conectar. '
            'Se não conseguir, ele continua acessível por Bluetooth.',
            style: TextStyle(fontSize: 13, color: tema.colorScheme.outline),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _ssidController,
            textInputAction: TextInputAction.next,
            decoration: const InputDecoration(
              labelText: 'Nome da rede (SSID)',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _senhaController,
            obscureText: !_mostrarSenha,
            decoration: InputDecoration(
              labelText: 'Senha',
              border: const OutlineInputBorder(),
              suffixIcon: IconButton(
                tooltip: _mostrarSenha ? 'Ocultar senha' : 'Mostrar senha',
                icon: Icon(
                  _mostrarSenha ? Icons.visibility_off : Icons.visibility,
                ),
                onPressed: () {
                  setState(() {
                    _mostrarSenha = !_mostrarSenha;
                  });
                },
              ),
            ),
          ),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: _enviando ? null : _enviarWifi,
              icon: _enviando
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const Icon(Icons.wifi_password),
              label: Text(_enviando ? 'Enviando...' : 'Enviar para o alimentador'),
            ),
          ),
          const SizedBox(height: 28),
          _tituloSecao('Horário'),
          Text(
            'Envia a data, a hora e o fuso do seu celular para o ESP32. '
            'Útil quando ele está conectado sem internet (só Bluetooth).',
            style: TextStyle(fontSize: 13, color: tema.colorScheme.outline),
          ),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: _sincronizando ? null : _sincronizarHorario,
              icon: _sincronizando
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const Icon(Icons.schedule),
              label: Text(
                _sincronizando ? 'Sincronizando...' : 'Sincronizar horário',
              ),
            ),
          ),
          if (_mensagem != null) ...[
            const SizedBox(height: 20),
            Card(
              color: _mensagemDeErro
                  ? tema.colorScheme.errorContainer
                  : tema.colorScheme.secondaryContainer,
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Row(
                  children: [
                    Icon(
                      _mensagemDeErro ? Icons.error_outline : Icons.check_circle,
                      color: _mensagemDeErro
                          ? tema.colorScheme.onErrorContainer
                          : tema.colorScheme.onSecondaryContainer,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        _mensagem!,
                        style: TextStyle(
                          color: _mensagemDeErro
                              ? tema.colorScheme.onErrorContainer
                              : tema.colorScheme.onSecondaryContainer,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
