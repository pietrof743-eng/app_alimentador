/// Forma como o app está falando com o alimentador.
enum TipoConexao { wifi, bluetooth }

/// Interface comum aos transportes Wi-Fi (HTTP) e Bluetooth (BLE).
///
/// Tanto a tela de controle quanto a de configurações trabalham apenas com
/// esta abstração, então o comportamento é idêntico nos dois modos.
abstract class ConexaoAlimentador {
  String get nome;

  String get descricao;

  TipoConexao get tipo;

  /// Retorna `true` quando o alimentador está aberto.
  Future<bool> lerEstado();

  /// Alterna aberto/fechado e retorna o novo estado.
  Future<bool> alternar();

  Future<List<String>> listarHorarios();

  Future<void> adicionarHorario(String hora);

  Future<void> removerHorario(String hora);

  /// Envia SSID e senha para o alimentador gravar e tentar reconectar.
  Future<void> configurarWifi(String ssid, String senha);

  /// Envia a data/hora (e o fuso) do celular para o alimentador.
  Future<void> sincronizarHorario(DateTime agora);

  /// Encerra a conexão (no Wi-Fi não faz nada).
  Future<void> fechar();
}
