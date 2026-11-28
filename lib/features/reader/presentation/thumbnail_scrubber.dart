import 'package:material_ui/material_ui.dart';

import '../../../core/constants/aether_colors.dart';
import 'reader_engine.dart';

/// Tira de miniaturas virtualizada + deslizador rápido. Sólo se construyen las
/// miniaturas visibles (ListView.builder con extensión fija).
class ThumbnailScrubber extends StatefulWidget {
  const ThumbnailScrubber({required this.handle, required this.current, required this.count, super.key});

  final ReaderEngineHandle handle;
  final int current;
  final int count;

  @override
  State<ThumbnailScrubber> createState() => _ThumbnailScrubberState();
}

class _ThumbnailScrubberState extends State<ThumbnailScrubber> {
  static const double _thumbW = 54;
  static const double _extent = _thumbW + 10;
  final ScrollController _scroll = ScrollController();
  double? _dragValue;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _center(animate: false));
  }

  @override
  void didUpdateWidget(ThumbnailScrubber old) {
    super.didUpdateWidget(old);
    if (old.current != widget.current) {
      _center(animate: true);
    }
  }

  void _center({required bool animate}) {
    if (!_scroll.hasClients) {
      return;
    }
    final double viewport = _scroll.position.viewportDimension;
    final double target = (widget.current * _extent - viewport / 2 + _extent / 2)
        .clamp(0, _scroll.position.maxScrollExtent);
    if (animate) {
      _scroll.animateTo(target, duration: const Duration(milliseconds: 260), curve: Curves.easeOutCubic);
    } else {
      _scroll.jumpTo(target);
    }
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final int count = widget.count;
    if (count <= 0) {
      return const SizedBox.shrink();
    }
    final double value = _dragValue ?? widget.current.toDouble();
    // En teléfonos girados la altura es escasa: sólo el deslizador, para que
    // el HUD no tape el texto.
    final bool showStrip = MediaQuery.sizeOf(context).height >= 520;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        if (showStrip)
          SizedBox(
          height: _thumbW * 1.42 + 18,
          child: ListView.builder(
            controller: _scroll,
            scrollDirection: Axis.horizontal,
            itemExtent: _extent,
            itemCount: count,
            padding: const EdgeInsets.symmetric(horizontal: 8),
            itemBuilder: (BuildContext context, int i) {
              final bool active = i == widget.current;
              return GestureDetector(
                onTap: () => widget.handle.goToPage(i),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 5),
                  child: Column(
                    children: <Widget>[
                      AnimatedContainer(
                        duration: const Duration(milliseconds: 180),
                        width: _thumbW,
                        height: _thumbW * 1.42,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(color: active ? AetherColors.cyan : AetherColors.stroke, width: active ? 2 : 1),
                          boxShadow: active
                              ? <BoxShadow>[BoxShadow(color: AetherColors.cyan.withValues(alpha: 0.4), blurRadius: 12)]
                              : null,
                        ),
                        clipBehavior: Clip.antiAlias,
                        child: widget.handle.delegate?.buildThumbnail(context, i, _thumbW) ?? const SizedBox.shrink(),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        '${i + 1}',
                        style: TextStyle(
                          fontSize: 10,
                          color: active ? AetherColors.cyan : AetherColors.textMuted,
                          fontWeight: active ? FontWeight.w800 : FontWeight.w500,
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
        if (count > 1)
          Slider(
            min: 0,
            max: (count - 1).toDouble(),
            divisions: count - 1 > 0 ? count - 1 : null,
            value: value.clamp(0, (count - 1).toDouble()),
            label: widget.handle.pageLabel(value.round()),
            onChanged: (double v) => setState(() => _dragValue = v),
            onChangeEnd: (double v) {
              setState(() => _dragValue = null);
              widget.handle.goToPage(v.round());
            },
          ),
      ],
    );
  }
}
