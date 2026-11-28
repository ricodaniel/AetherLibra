import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../../../core/constants/aether_colors.dart';

/// Atmósfera dinámica: resplandor tipo mesh-gradient derivado del color
/// dominante de la portada activa, fusionado con Petróleo y Carbón. Deriva
/// lentamente para dar sensación de "materia viva" sin coste perceptible.
class AmbientCoverAura extends StatefulWidget {
  const AmbientCoverAura({required this.child, super.key, this.accent});

  final Color? accent;
  final Widget child;

  @override
  State<AmbientCoverAura> createState() => _AmbientCoverAuraState();
}

class _AmbientCoverAuraState extends State<AmbientCoverAura> with SingleTickerProviderStateMixin {
  late final AnimationController _drift =
      AnimationController(vsync: this, duration: const Duration(seconds: 24))..repeat();

  @override
  void dispose() {
    _drift.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: <Widget>[
        Positioned.fill(
          child: RepaintBoundary(
            child: TweenAnimationBuilder<Color?>(
              tween: ColorTween(end: widget.accent ?? AetherColors.petrol),
              duration: const Duration(milliseconds: 900),
              curve: Curves.easeOutCubic,
              builder: (BuildContext context, Color? c, Widget? _) => AnimatedBuilder(
                animation: _drift,
                builder: (BuildContext context, Widget? _) => CustomPaint(
                  painter: _MeshPainter(color: c ?? AetherColors.petrol, t: _drift.value),
                ),
              ),
            ),
          ),
        ),
        const Positioned.fill(
          child: IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: <Color>[Color(0x000D1114), Color(0x660D1114), AetherColors.carbon],
                  stops: <double>[0, 0.62, 1],
                ),
              ),
            ),
          ),
        ),
        widget.child,
      ],
    );
  }
}

class _MeshPainter extends CustomPainter {
  _MeshPainter({required this.color, required this.t});

  final Color color;
  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = AetherColors.carbon);
    final double a = t * math.pi * 2;
    final HSLColor hsl = HSLColor.fromColor(color);
    final Color vivid = hsl.withSaturation((hsl.saturation * 1.1).clamp(0.35, 0.9)).withLightness(hsl.lightness.clamp(0.32, 0.55)).toColor();
    final List<(Offset, double, Color)> blobs = <(Offset, double, Color)>[
      (Offset(size.width * (0.22 + 0.05 * math.sin(a)), size.height * (0.12 + 0.05 * math.cos(a))), 0.85, vivid.withValues(alpha: 0.62)),
      (Offset(size.width * (0.86 + 0.04 * math.cos(a * 1.3)), size.height * (0.05 + 0.06 * math.sin(a))), 0.75, AetherColors.petrol.withValues(alpha: 0.75)),
      (Offset(size.width * (0.55 + 0.08 * math.sin(a * 0.7)), size.height * (0.55 + 0.04 * math.cos(a * 0.9))), 0.6, Color.lerp(vivid, AetherColors.cyan, 0.35)!.withValues(alpha: 0.28)),
      (Offset(size.width * (0.05 + 0.03 * math.cos(a)), size.height * 0.8), 0.5, AetherColors.petrolDeep.withValues(alpha: 0.6)),
    ];
    final double base = math.max(size.width, size.height);
    for (final (Offset center, double r, Color c) in blobs) {
      final double radius = base * r * 0.6;
      canvas.drawCircle(
        center,
        radius,
        Paint()
          ..shader = RadialGradient(colors: <Color>[c, c.withValues(alpha: 0)]).createShader(
            Rect.fromCircle(center: center, radius: radius),
          ),
      );
    }
  }

  @override
  bool shouldRepaint(_MeshPainter old) => old.color != color || old.t != t;
}
