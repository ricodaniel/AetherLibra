/// Métricas espaciales y temporales compartidas por toda la interfaz.
abstract final class AetherMetrics {
  static const double gutter = 16;
  static const double gap = 12;
  static const double radiusS = 10;
  static const double radiusM = 16;
  static const double radiusL = 24;
  static const double radiusXL = 32;

  /// Punto de corte entre "Navegación espacial de una mano" y "Split-View".
  static const double splitViewBreakpoint = 900;
  static const double previewPanelWidth = 380;
  static const double dockHeight = 68;

  static const Duration fast = Duration(milliseconds: 160);
  static const Duration medium = Duration(milliseconds: 280);
  static const Duration slow = Duration(milliseconds: 520);

  /// Debounce del guardado de posición ("Zero-Loss Resume").
  static const Duration progressDebounce = Duration(milliseconds: 150);

  /// Ritmo por defecto cuando aún no hay historial de lectura.
  static const double defaultSecondsPerPage = 75;
}
