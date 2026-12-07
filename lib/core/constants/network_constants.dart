/// Constantes del protocolo local AetherSync.
abstract final class NetworkConstants {
  /// Puerto preferente del servidor. No se usa 8765: es el puerto por defecto
  /// de muchos servidores WebSocket y, si otro programa lo ocupa, el celular
  /// acaba hablando con ese programa en lugar de con AetherLibra.
  static const int syncPort = 47615;

  /// Puertos de reserva consecutivos si el preferente está ocupado.
  static const int syncPortCount = 10;

  static Iterable<int> get syncPorts => Iterable<int>.generate(syncPortCount, (int i) => syncPort + i);

  static bool isSyncPort(int port) => port >= syncPort && port < syncPort + syncPortCount;

  static const String apiPrefix = '/api/v1';
  static const String protocolVersion = '1.2.0';
  static const String appVersion = '1.1.6';

  static const String tokenHeader = 'x-aether-token';
  static const String fileNameHeader = 'x-aether-file-name';
  static const String fileHashHeader = 'x-aether-file-hash';
  static const String deviceHeader = 'x-aether-device';

  /// Espera máxima del long-poll de cambios en vivo.
  static const int liveWaitSeconds = 25;

  /// Tamaño de fragmento para streaming binario.
  static const int chunkSize = 64 * 1024;

  /// Límite de subida (2 GiB) para impedir agotamiento de disco.
  static const int maxUploadBytes = 2 * 1024 * 1024 * 1024;

  static const String pairingScheme = 'aether';
  static const Duration requestTimeout = Duration(seconds: 20);
}
