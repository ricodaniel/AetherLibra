import 'package:material_ui/material_ui.dart';

import '../../../../core/constants/aether_colors.dart';
import '../../../../core/constants/aether_metrics.dart';
import '../../../../shared/widgets/glass_surface.dart';
import '../library_state.dart';

/// Isla flotante de control con los 4 accesos directos principales.
class FloatingCommandDock extends StatelessWidget {
  const FloatingCommandDock({required this.selected, required this.onSelected, super.key, this.wide = false});

  final CanvasSection selected;
  final ValueChanged<CanvasSection> onSelected;
  final bool wide;

  static const List<(CanvasSection, IconData, IconData, String, String)> _items =
      <(CanvasSection, IconData, IconData, String, String)>[
    (CanvasSection.nowReading, Icons.auto_stories_outlined, Icons.auto_stories_rounded, 'Leyendo', 'Ctrl+1'),
    (CanvasSection.library, Icons.grid_view_outlined, Icons.grid_view_rounded, 'Biblioteca', 'Ctrl+2'),
    (CanvasSection.sync, Icons.sync_alt_rounded, Icons.sync_alt_rounded, 'AetherSync', 'Ctrl+3'),
    (CanvasSection.importSearch, Icons.manage_search_outlined, Icons.manage_search_rounded, 'Importar', 'Ctrl+4'),
  ];

  @override
  Widget build(BuildContext context) {
    return GlassSurface(
      radius: 999,
      opacity: 0.74,
      padding: const EdgeInsets.all(6),
      child: SizedBox(
        height: AetherMetrics.dockHeight - 12,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            for (final (CanvasSection s, IconData off, IconData on, String label, String keys) in _items)
              _DockItem(
                icon: s == selected ? on : off,
                label: label,
                tooltip: wide ? '$label ($keys)' : label,
                active: s == selected,
                showLabel: wide || s == selected,
                onTap: () => onSelected(s),
              ),
          ],
        ),
      ),
    );
  }
}

class _DockItem extends StatelessWidget {
  const _DockItem({
    required this.icon,
    required this.label,
    required this.tooltip,
    required this.active,
    required this.showLabel,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final String tooltip;
  final bool active;
  final bool showLabel;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Semantics(
        button: true,
        selected: active,
        label: label,
        child: GestureDetector(
          onTap: onTap,
          behavior: HitTestBehavior.opaque,
          child: MouseRegion(
            cursor: SystemMouseCursors.click,
            child: AnimatedContainer(
              duration: AetherMetrics.medium,
              curve: Curves.easeOutCubic,
              padding: EdgeInsets.symmetric(horizontal: showLabel ? 18 : 16),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(999),
                color: active ? AetherColors.cyan.withValues(alpha: 0.16) : Colors.transparent,
                border: Border.all(color: active ? AetherColors.cyan.withValues(alpha: 0.55) : Colors.transparent),
                boxShadow: active
                    ? <BoxShadow>[BoxShadow(color: AetherColors.cyan.withValues(alpha: 0.22), blurRadius: 18)]
                    : null,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Icon(icon, size: 22, color: active ? AetherColors.cyan : AetherColors.textSecondary),
                  AnimatedSize(
                    duration: AetherMetrics.medium,
                    curve: Curves.easeOutCubic,
                    child: showLabel
                        ? Padding(
                            padding: const EdgeInsets.only(left: 8),
                            child: Text(
                              label,
                              style: TextStyle(
                                fontWeight: FontWeight.w700,
                                fontSize: 13,
                                color: active ? AetherColors.textPrimary : AetherColors.textSecondary,
                              ),
                            ),
                          )
                        : const SizedBox.shrink(),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
