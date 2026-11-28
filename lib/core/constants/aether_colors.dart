import 'package:flutter/painting.dart';

/// Paleta "Aether Canvas": Azul Petróleo profundo sobre Carbón, con acentos
/// Cian / Esmeralda / Ámbar codificando estados de lectura.
abstract final class AetherColors {
  static const Color petrol = Color(0xFF005B63);
  static const Color petrolDeep = Color(0xFF00393E);
  static const Color carbon = Color(0xFF0D1114);
  static const Color carbonRaised = Color(0xFF12181C);
  static const Color tile = Color(0xFF161C20);
  static const Color tileHover = Color(0xFF1C2429);
  static const Color stroke = Color(0x1FFFFFFF);
  static const Color strokeStrong = Color(0x33FFFFFF);

  static const Color cyan = Color(0xFF26C6DA);
  static const Color emerald = Color(0xFF2ECC8F);
  static const Color amber = Color(0xFFFFB547);
  static const Color danger = Color(0xFFFF6B6B);

  static const Color textPrimary = Color(0xFFE8F1F2);
  static const Color textSecondary = Color(0xFF9AADB2);
  static const Color textMuted = Color(0xFF61737A);

  /// Colores de subrayado disponibles en el visor.
  static const List<Color> highlightPalette = <Color>[
    Color(0xFFFFE066), // amarillo
    Color(0xFF7EE8A2), // verde
    Color(0xFF7CC8FF), // azul
    Color(0xFFFF9CC2), // rosa
    Color(0xFFFFB86B), // naranja
  ];
}
