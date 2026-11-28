import 'dart:ui';

import 'package:material_ui/material_ui.dart';

import '../../core/constants/aether_colors.dart';
import '../../core/constants/aether_metrics.dart';

/// Superficie translúcida con desenfoque de fondo y borde de luz.
class GlassSurface extends StatelessWidget {
  const GlassSurface({
    required this.child,
    super.key,
    this.radius = AetherMetrics.radiusL,
    this.blur = 22,
    this.opacity = 0.68,
    this.padding,
    this.color,
    this.borderColor,
    this.shadow = true,
  });

  final Widget child;
  final double radius;
  final double blur;
  final double opacity;
  final EdgeInsetsGeometry? padding;
  final Color? color;
  final Color? borderColor;
  final bool shadow;

  @override
  Widget build(BuildContext context) {
    final BorderRadius br = BorderRadius.circular(radius);
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: br,
        boxShadow: shadow
            ? const <BoxShadow>[
                BoxShadow(color: Color(0x66000000), blurRadius: 32, offset: Offset(0, 14)),
              ]
            : null,
      ),
      child: ClipRRect(
        borderRadius: br,
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: blur, sigmaY: blur),
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: br,
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: <Color>[
                  (color ?? AetherColors.tile).withValues(alpha: opacity),
                  (color ?? AetherColors.carbonRaised).withValues(alpha: opacity * 0.92),
                ],
              ),
              border: Border.all(color: borderColor ?? AetherColors.strokeStrong, width: 1),
            ),
            child: Padding(padding: padding ?? EdgeInsets.zero, child: child),
          ),
        ),
      ),
    );
  }
}
