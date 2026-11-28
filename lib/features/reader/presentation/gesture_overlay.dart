import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../../../core/constants/aether_colors.dart';

enum TapZone { previous, center, next }

/// Capa de gestos del visor: atenuación de brillo, franja de brillo en el
/// borde izquierdo (Android) y resolución de zonas de toque.
class GestureOverlay extends StatefulWidget {
  const GestureOverlay({required this.child, required this.dim, required this.onDimChanged, super.key});

  final Widget child;

  /// Opacidad de la capa negra (0 = brillo pleno).
  final double dim;
  final ValueChanged<double> onDimChanged;

  /// Zonas: 22 % izquierda → anterior, 22 % derecha → siguiente, resto → HUD.
  static TapZone resolve(Offset local, Size size) {
    final double x = size.width <= 0 ? 0.5 : local.dx / size.width;
    if (x < 0.22) {
      return TapZone.previous;
    }
    if (x > 0.78) {
      return TapZone.next;
    }
    return TapZone.center;
  }

  @override
  State<GestureOverlay> createState() => _GestureOverlayState();
}

class _GestureOverlayState extends State<GestureOverlay> {
  bool _adjusting = false;

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: <Widget>[
        Positioned.fill(child: widget.child),
        Positioned.fill(
          child: IgnorePointer(
            child: AnimatedOpacity(
              duration: const Duration(milliseconds: 80),
              opacity: widget.dim.clamp(0, 0.85),
              child: const ColoredBox(color: Colors.black),
            ),
          ),
        ),
        if (Platform.isAndroid)
          Positioned(
            left: 0,
            top: 80,
            bottom: 80,
            width: 26,
            child: GestureDetector(
              behavior: HitTestBehavior.translucent,
              onVerticalDragStart: (_) => setState(() => _adjusting = true),
              onVerticalDragEnd: (_) => setState(() => _adjusting = false),
              onVerticalDragCancel: () => setState(() => _adjusting = false),
              onVerticalDragUpdate: (DragUpdateDetails d) {
                final double h = context.size?.height ?? 600;
                widget.onDimChanged((widget.dim + d.delta.dy / (h * 0.8)).clamp(0, 0.85));
              },
            ),
          ),
        if (_adjusting)
          Positioned(
            left: 36,
            top: 0,
            bottom: 0,
            child: Center(
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                decoration: BoxDecoration(
                  color: AetherColors.tile.withValues(alpha: 0.92),
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(color: AetherColors.strokeStrong),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    const Icon(Icons.brightness_6_rounded, size: 18, color: AetherColors.cyan),
                    const SizedBox(width: 8),
                    Text('${((1 - widget.dim / 0.85) * 100).round()} %', style: const TextStyle(fontWeight: FontWeight.w700)),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }
}
