import 'package:material_ui/material_ui.dart';

import '../../core/constants/aether_colors.dart';

/// Lomo físico iluminado: barra vertical que se "enciende" desde la base
/// proporcionalmente al porcentaje leído.
class SpineProgressBar extends StatelessWidget {
  const SpineProgressBar({
    required this.progress,
    super.key,
    this.color = AetherColors.cyan,
    this.width = 4,
  });

  final double progress;
  final Color color;
  final double width;

  @override
  Widget build(BuildContext context) {
    final double p = progress.clamp(0, 1);
    return SizedBox(
      width: width,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: AetherColors.stroke,
          borderRadius: BorderRadius.circular(width),
        ),
        child: Align(
          alignment: Alignment.bottomCenter,
          child: TweenAnimationBuilder<double>(
            tween: Tween<double>(begin: 0, end: p),
            duration: const Duration(milliseconds: 700),
            curve: Curves.easeOutCubic,
            builder: (BuildContext context, double v, Widget? _) => FractionallySizedBox(
              heightFactor: v == 0 ? 0.0001 : v,
              widthFactor: 1,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(width),
                  gradient: LinearGradient(
                    begin: Alignment.bottomCenter,
                    end: Alignment.topCenter,
                    colors: <Color>[color, Color.lerp(color, Colors.white, 0.35)!],
                  ),
                  boxShadow: <BoxShadow>[
                    BoxShadow(color: color.withValues(alpha: 0.75), blurRadius: 10, spreadRadius: 0.5),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
