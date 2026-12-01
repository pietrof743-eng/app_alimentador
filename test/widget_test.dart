import 'package:alimentador_app/screens/tela_configuracoes.dart';
import 'package:alimentador_app/services/conexao_alimentador.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _ConexaoFake implements ConexaoAlimentador {
  @override
  String get nome => 'Alimentador teste';

  @override
  String get descricao => 'Bluetooth • teste';

  @override
  TipoConexao get tipo => TipoConexao.bluetooth;

  @override
  Future<bool> lerEstado() async => false;

  @override
  Future<bool> alternar() async => true;

  @override
  Future<List<String>> listarHorarios() async => [];

  @override
  Future<void> adicionarHorario(String hora) async {}

  @override
  Future<void> removerHorario(String hora) async {}

  @override
  Future<void> configurarWifi(String ssid, String senha) async {}

  @override
  Future<void> sincronizarHorario(DateTime agora) async {}

  @override
  Future<void> fechar() async {}
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  /// Tela alta o suficiente para todo o conteúdo caber sem rolagem.
  void telaGrande(WidgetTester tester) {
    tester.view.physicalSize = const Size(1200, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  testWidgets('tela de configurações mostra os campos e os botões', (
    tester,
  ) async {
    telaGrande(tester);
    await tester.pumpWidget(
      MaterialApp(home: TelaConfiguracoes(conexao: _ConexaoFake())),
    );
    await tester.pumpAndSettle();

    expect(find.text('Configurações'), findsOneWidget);
    expect(find.text('Nome da rede (SSID)'), findsOneWidget);
    expect(find.text('Senha'), findsOneWidget);
    expect(find.text('Enviar para o alimentador'), findsOneWidget);
    expect(find.text('Sincronizar horário'), findsOneWidget);
  });

  testWidgets('envia a configuração de Wi-Fi', (tester) async {
    telaGrande(tester);
    await tester.pumpWidget(
      MaterialApp(home: TelaConfiguracoes(conexao: _ConexaoFake())),
    );
    await tester.pumpAndSettle();

    await tester.enterText(
      find.widgetWithText(TextField, 'Nome da rede (SSID)'),
      'MinhaRede',
    );
    await tester.enterText(
      find.widgetWithText(TextField, 'Senha'),
      'segredo',
    );

    await tester.tap(find.text('Enviar para o alimentador'));
    await tester.pumpAndSettle();

    expect(
      find.text('Configuração enviada. O alimentador vai tentar reconectar.'),
      findsOneWidget,
    );
  });
}
