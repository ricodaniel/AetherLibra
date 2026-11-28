import 'package:flutter/gestures.dart' show PointerHoverEvent;
import 'package:material_ui/material_ui.dart';

import '../../../../core/constants/aether_colors.dart';

/// Botón "magnético": se desplaza sutilmente hacia el puntero y emite un
/// halo cian. En táctil responde con compresión al pulsar.
class MagneticButton extends StatefulWidget {
  const MagneticButton({required this.label, required this.onPressed, super.key, this.icon = Icons.play_arrow_rounded});

  final String label;
  final IconData icon;
  final VoidCallback onPressed;

  @override
  State<MagneticButton> createState() => _MagneticButtonState();
}

class _MagneticButtonState extends State<MagneticButton> {
  Offset _pull = Offset.zero;
  bool _hover = false;
  bool _down = false;

  void _onHover(PointerHoverEvent e, Size size) {
    final Offset c = size.center(Offset.zero);
    final Offset d = e.localPosition - c;
    setState(() {
      _pull = Offset((d.dx / size.width) * 10, (d.dy / size.height) * 8);
      _hover = true;
    });
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints c) {
        return MouseRegion(
          cursor: SystemMouseCursors.click,
          onHover: (PointerHoverEvent e) {
            final RenderBox? box = context.findRenderObject() as RenderBox?;
            if (box != null) {
              _onHover(e, box.size);
            }
          },
          onExit: (_) => setState(() {
            _pull = Offset.zero;
            _hover = false;
          }),
          child: GestureDetector(
            onTapDown: (_) => setState(() => _down = true),
            onTapCancel: () => setState(() => _down = false),
            onTapUp: (_) => setState(() => _down = false),
            onTap: widget.onPressed,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              curve: Curves.easeOutCubic,
              transform: Matrix4.translationValues(_pull.dx, _pull.dy, 0)
                ..scaleByDouble(_down ? 0.96 : (_hover ? 1.03 : 1.0), _down ? 0.96 : (_hover ? 1.03 : 1.0), 1, 1),
              transformAlignment: Alignment.center,
              padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 15),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(999),
                gradient: const LinearGradient(
                  colors: <Color>[AetherColors.cyan, Color(0xFF19A9BC)],
                ),
                boxShadow: <BoxShadow>[
                  BoxShadow(
                    color: AetherColors.cyan.withValues(alpha: _hover ? 0.55 : 0.32),
                    blurRadius: _hover ? 28 : 16,
                    offset: const Offset(0, 6),
                  ),
                ],
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Icon(widget.icon, color: AetherColors.carbon, size: 22),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      widget.label,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: AetherColors.carbon, fontWeight: FontWeight.w800, fontSize: 15),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
