import 'dart:async';

import 'package:flutter/material.dart';

import '../services/conexao_alimentador.dart';
import 'tela_configuracoes.dart';

/// Tela de controle do alimentador. Funciona igual via Wi-Fi ou Bluetooth.
class TelaControle extends StatefulWidget {
  const TelaControle({super.key, required this.conexao});

  final ConexaoAlimentador conexao;

  @override
  State<TelaControle> createState() => _TelaControleState();
}

class _TelaControleState extends State<TelaControle> {
  bool _carregando = false;
  bool _aberto = false;
  List<String> _horarios = [];

  final TextEditingController _horaController = TextEditingController();

  @override
  void initState() {
    super.initState();
    atualizarEstado();
    carregarHorarios();
  }

  @override
  void dispose() {
    _horaController.dispose();
    unawaited(widget.conexao.fechar());
    super.dispose();
  }

  void _avisar(String mensagem) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(mensagem)),
    );
  }

  Future<void> atualizarEstado() async {
    setState(() {
      _carregando = true;
    });

    try {
      final aberto = await widget.conexao.lerEstado();
      if (mounted) {
        setState(() {
          _aberto = aberto;
        });
      }
    } catch (_) {
      _avisar('Não foi possível falar com o ESP32.');
    } finally {
      if (mounted) {
        setState(() {
          _carregando = false;
        });
      }
    }
  }

  Future<void> alternar() async {
    setState(() {
      _carregando = true;
    });

    try {
      final aberto = await widget.conexao.alternar();
      if (mounted) {
        setState(() {
          _aberto = aberto;
        });
      }
    } catch (_) {
      _avisar('Falha ao enviar comando.');
    } finally {
      if (mounted) {
        setState(() {
          _carregando = false;
        });
      }
    }
  }

  Future<void> carregarHorarios() async {
    try {
      final horarios = await widget.conexao.listarHorarios();
      if (mounted) {
        setState(() {
          _horarios = horarios;
        });
      }
    } catch (_) {
      // mantém a lista atual
    }
  }

  Future<void> adicionarHorario() async {
    final hora = _horaController.text.trim();

    if (hora.isEmpty) return;

    try {
      await widget.conexao.adicionarHorario(hora);
      _horaController.clear();
      await carregarHorarios();
    } catch (_) {
      _avisar('Falha ao adicionar horário.');
    }
  }

  Future<void> removerHorario(String hora) async {
    try {
      await widget.conexao.removerHorario(hora);
      await carregarHorarios();
    } catch (_) {
      _avisar('Falha ao remover horário.');
    }
  }

  void _abrirConfiguracoes() {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => TelaConfiguracoes(conexao: widget.conexao),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        title: Text(widget.conexao.nome),
        centerTitle: true,
        actions: [
          IconButton(
            tooltip: 'Configurações',
            icon: const Icon(Icons.settings),
            onPressed: _abrirConfiguracoes,
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                widget.conexao.tipo == TipoConexao.bluetooth
                    ? Icons.bluetooth
                    : Icons.wifi,
                size: 16,
                color: tema.colorScheme.outline,
              ),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  widget.conexao.descricao,
                  style: TextStyle(
                    fontSize: 13,
                    color: tema.colorScheme.outline,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          SizedBox(
            width: double.infinity,
            height: 70,
            child: FilledButton(
              onPressed: _carregando ? null : alternar,
              style: FilledButton.styleFrom(
                backgroundColor: _aberto ? Colors.green : Colors.blue,
              ),
              child: Text(
                _aberto ? 'Fechar' : 'Abrir',
                style: const TextStyle(fontSize: 22),
              ),
            ),
          ),
          const SizedBox(height: 12),
          Text(
            'Estado: ${_aberto ? 'aberto' : 'fechado'}',
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 17),
          ),
          const SizedBox(height: 28),
          const Text(
            'Horários programados',
            style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _horaController,
                  decoration: const InputDecoration(
                    labelText: 'Horário',
                    hintText: '07:30',
                    border: OutlineInputBorder(),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              FilledButton(
                onPressed: adicionarHorario,
                child: const Text('Adicionar'),
              ),
            ],
          ),
          const SizedBox(height: 16),
          if (_horarios.isEmpty)
            const Text('Nenhum horário cadastrado.')
          else
            ..._horarios.map(
              (hora) => Card(
                child: ListTile(
                  leading: const Icon(Icons.schedule),
                  title: Text(hora),
                  trailing: IconButton(
                    icon: const Icon(Icons.delete),
                    onPressed: () => removerHorario(hora),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
