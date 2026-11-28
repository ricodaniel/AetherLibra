import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../core/constants/aether_colors.dart';

/// Anillo radial luminoso con porcentaje central.
class RadialProgressBadge extends StatelessWidget {
  const RadialProgressBadge({
    required this.progress,
    super.key,
    this.size = 56,
    this.stroke = 5,
    this.color = AetherColors.cyan,
    this.showLabel = true,
    this.child,
  });

  final double progress;
  final double size;
  final double stroke;
  final Color color;
  final bool showLabel;
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0, end: progress.clamp(0, 1)),
      duration: const Duration(milliseconds: 900),
      curve: Curves.easeOutCubic,
      builder: (BuildContext context, double v, Widget? _) => SizedBox.square(
        dimension: size,
        child: CustomPaint(
          painter: _RingPainter(progress: v, color: color, stroke: stroke),
          child: Center(
            child: child ??
                (showLabel
                    ? Text(
                        '${(v * 100).round()}%',
                        style: TextStyle(
                          fontSize: size * 0.24,
                          fontWeight: FontWeight.w700,
                          color: AetherColors.textPrimary,
                          fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
                        ),
                      )
                    : null),
          ),
        ),
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  _RingPainter({required this.progress, required this.color, required this.stroke});

  final double progress;
  final Color color;
  final double stroke;

  @override
  void paint(Canvas canvas, Size size) {
    final Rect rect = Offset.zero & size;
    final Rect arc = rect.deflate(stroke / 2 + 2);
    canvas.drawArc(
      arc,
      0,
      math.pi * 2,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke
        ..color = AetherColors.stroke,
    );
    if (progress <= 0) {
      return;
    }
    final double sweep = math.pi * 2 * progress;
    final Paint glow = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke + 4
      ..strokeCap = StrokeCap.round
      ..color = color.withValues(alpha: 0.35)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6);
    canvas.drawArc(arc, -math.pi / 2, sweep, false, glow);
    final Paint ring = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round
      ..shader = SweepGradient(
        startAngle: -math.pi / 2,
        endAngle: -math.pi / 2 + math.pi * 2,
        colors: <Color>[Color.lerp(color, AetherColors.petrol, 0.4)!, color, Color.lerp(color, Colors.white, 0.3)!],
        stops: const <double>[0, 0.7, 1],
        transform: const GradientRotation(-math.pi / 2),
      ).createShader(arc);
    canvas.drawArc(arc, -math.pi / 2, sweep, false, ring);
  }

  @override
  bool shouldRepaint(_RingPainter old) =>
      old.progress != progress || old.color != color || old.stroke != stroke;
}
