import 'package:material_ui/material_ui.dart';

import '../constants/aether_colors.dart';
import '../constants/aether_metrics.dart';

/// Perfiles cromáticos del visor "Zen HUD".
enum ReaderPalette {
  day('day', 'Papel Día', Color(0xFFF7F5F0), Color(0xFF1F2326), Color(0xFF005B63)),
  sepia('sepia', 'Sepia Cálido', Color(0xFFF1E4C9), Color(0xFF4A3923), Color(0xFF8A5A1E)),
  carbon('carbon', 'Noche Carbón', Color(0xFF161C20), Color(0xFFD3DDE0), Color(0xFF26C6DA)),
  oled('oled', 'OLED Negro Puro', Color(0xFF000000), Color(0xFFB9C4C7), Color(0xFF26C6DA));

  const ReaderPalette(this.id, this.label, this.background, this.foreground, this.accent);

  final String id;
  final String label;
  final Color background;
  final Color foreground;
  final Color accent;

  bool get isDark => this == carbon || this == oled;

  static ReaderPalette fromId(String? id) =>
      ReaderPalette.values.firstWhere((ReaderPalette p) => p.id == id, orElse: () => carbon);

  /// Filtro de color aplicado a páginas rasterizadas (PDF/CBZ).
  ColorFilter? get documentFilter {
    switch (this) {
      case ReaderPalette.day:
        return null;
      case ReaderPalette.sepia:
        return const ColorFilter.matrix(<double>[
          0.95, 0.05, 0, 0, 0, //
          0.02, 0.88, 0.02, 0, 0,
          0, 0.05, 0.72, 0, 0,
          0, 0, 0, 1, 0,
        ]);
      case ReaderPalette.carbon:
        // Inversión con rotación de tono para conservar colores aproximados.
        return const ColorFilter.matrix(<double>[
          -0.72, 0.06, 0.06, 0, 228, //
          0.06, -0.72, 0.06, 0, 232,
          0.06, 0.06, -0.72, 0, 236,
          0, 0, 0, 1, 0,
        ]);
      case ReaderPalette.oled:
        return const ColorFilter.matrix(<double>[
          -0.78, 0, 0, 0, 200, //
          0, -0.78, 0, 0, 206,
          0, 0, -0.78, 0, 208,
          0, 0, 0, 1, 0,
        ]);
    }
  }
}

abstract final class AetherTheme {
  static ThemeData dark() {
    const ColorScheme scheme = ColorScheme.dark(
      primary: AetherColors.cyan,
      onPrimary: AetherColors.carbon,
      secondary: AetherColors.petrol,
      onSecondary: AetherColors.textPrimary,
      tertiary: AetherColors.amber,
      surface: AetherColors.tile,
      onSurface: AetherColors.textPrimary,
      surfaceContainerHighest: AetherColors.tileHover,
      error: AetherColors.danger,
      outline: AetherColors.stroke,
    );
    final ThemeData base = ThemeData(
      colorScheme: scheme,
      brightness: Brightness.dark,
      scaffoldBackgroundColor: AetherColors.carbon,
      canvasColor: AetherColors.carbon,
      splashFactory: InkSparkle.splashFactory,
      visualDensity: VisualDensity.standard,
    );
    final TextTheme text = base.textTheme.apply(
      bodyColor: AetherColors.textPrimary,
      displayColor: AetherColors.textPrimary,
    );
    return base.copyWith(
      textTheme: text.copyWith(
        displaySmall: text.displaySmall?.copyWith(fontWeight: FontWeight.w700, letterSpacing: -0.8),
        headlineMedium: text.headlineMedium?.copyWith(fontWeight: FontWeight.w700, letterSpacing: -0.6),
        headlineSmall: text.headlineSmall?.copyWith(fontWeight: FontWeight.w700, letterSpacing: -0.4),
        titleLarge: text.titleLarge?.copyWith(fontWeight: FontWeight.w700, letterSpacing: -0.2),
        titleMedium: text.titleMedium?.copyWith(fontWeight: FontWeight.w600),
        labelLarge: text.labelLarge?.copyWith(fontWeight: FontWeight.w600, letterSpacing: 0.2),
        bodySmall: text.bodySmall?.copyWith(color: AetherColors.textSecondary),
      ),
      dividerTheme: const DividerThemeData(color: AetherColors.stroke, thickness: 1, space: 1),
      iconTheme: const IconThemeData(color: AetherColors.textPrimary),
      tooltipTheme: TooltipThemeData(
        decoration: BoxDecoration(
          color: AetherColors.tileHover,
          borderRadius: BorderRadius.circular(AetherMetrics.radiusS),
          border: Border.all(color: AetherColors.strokeStrong),
        ),
        textStyle: const TextStyle(color: AetherColors.textPrimary, fontSize: 12),
        waitDuration: const Duration(milliseconds: 450),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: AetherColors.tileHover,
        contentTextStyle: const TextStyle(color: AetherColors.textPrimary),
        actionTextColor: AetherColors.cyan,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AetherMetrics.radiusM),
          side: const BorderSide(color: AetherColors.strokeStrong),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: AetherColors.carbonRaised,
        hintStyle: const TextStyle(color: AetherColors.textMuted),
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AetherMetrics.radiusM),
          borderSide: const BorderSide(color: AetherColors.stroke),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AetherMetrics.radiusM),
          borderSide: const BorderSide(color: AetherColors.stroke),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AetherMetrics.radiusM),
          borderSide: const BorderSide(color: AetherColors.cyan, width: 1.4),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: AetherColors.cyan,
          foregroundColor: AetherColors.carbon,
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AetherMetrics.radiusM)),
          textStyle: const TextStyle(fontWeight: FontWeight.w700),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: AetherColors.textPrimary,
          side: const BorderSide(color: AetherColors.strokeStrong),
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AetherMetrics.radiusM)),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(foregroundColor: AetherColors.cyan),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: AetherColors.carbonRaised,
        selectedColor: AetherColors.petrol,
        side: const BorderSide(color: AetherColors.stroke),
        labelStyle: const TextStyle(color: AetherColors.textPrimary, fontSize: 13),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      ),
      sliderTheme: const SliderThemeData(
        activeTrackColor: AetherColors.cyan,
        inactiveTrackColor: AetherColors.stroke,
        thumbColor: AetherColors.cyan,
        overlayColor: Color(0x3326C6DA),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith(
          (Set<WidgetState> s) => s.contains(WidgetState.selected) ? AetherColors.carbon : AetherColors.textSecondary,
        ),
        trackColor: WidgetStateProperty.resolveWith(
          (Set<WidgetState> s) => s.contains(WidgetState.selected) ? AetherColors.cyan : AetherColors.carbonRaised,
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: AetherColors.tile,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AetherMetrics.radiusL),
          side: const BorderSide(color: AetherColors.stroke),
        ),
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: AetherColors.tile,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(AetherMetrics.radiusXL)),
        ),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: AetherColors.tileHover,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AetherMetrics.radiusM),
          side: const BorderSide(color: AetherColors.stroke),
        ),
      ),
      progressIndicatorTheme: const ProgressIndicatorThemeData(
        color: AetherColors.cyan,
        linearTrackColor: AetherColors.stroke,
      ),
      scrollbarTheme: ScrollbarThemeData(
        thumbColor: WidgetStateProperty.all(AetherColors.strokeStrong),
        radius: const Radius.circular(8),
        thickness: WidgetStateProperty.all(6),
      ),
    );
  }
}
