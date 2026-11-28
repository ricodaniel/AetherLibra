import 'package:material_ui/material_ui.dart';

import '../../core/constants/aether_colors.dart';
import '../../core/constants/aether_metrics.dart';

final class ActionChipItem<T> {
  const ActionChipItem({required this.value, required this.label, this.icon, this.count, this.color});

  final T value;
  final String label;
  final IconData? icon;
  final int? count;
  final Color? color;
}

/// Fila desplazable de chips de selección única con indicador luminoso.
class ActionChipRow<T> extends StatelessWidget {
  const ActionChipRow({
    required this.items,
    required this.selected,
    required this.onSelected,
    super.key,
    this.padding = const EdgeInsets.symmetric(horizontal: AetherMetrics.gutter),
  });

  final List<ActionChipItem<T>> items;
  final T selected;
  final ValueChanged<T> onSelected;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 40,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: padding,
        itemCount: items.length,
        separatorBuilder: (BuildContext context, int index) => const SizedBox(width: 8),
        itemBuilder: (BuildContext context, int i) {
          final ActionChipItem<T> item = items[i];
          final bool active = item.value == selected;
          final Color accent = item.color ?? AetherColors.cyan;
          return AnimatedContainer(
            duration: AetherMetrics.fast,
            decoration: BoxDecoration(
              color: active ? accent.withValues(alpha: 0.16) : AetherColors.carbonRaised,
              borderRadius: BorderRadius.circular(999),
              border: Border.all(color: active ? accent.withValues(alpha: 0.7) : AetherColors.stroke),
              boxShadow: active
                  ? <BoxShadow>[BoxShadow(color: accent.withValues(alpha: 0.25), blurRadius: 14)]
                  : null,
            ),
            child: Material(
              type: MaterialType.transparency,
              child: InkWell(
                borderRadius: BorderRadius.circular(999),
                onTap: () => onSelected(item.value),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      if (item.icon != null) ...<Widget>[
                        Icon(item.icon, size: 16, color: active ? accent : AetherColors.textSecondary),
                        const SizedBox(width: 6),
                      ],
                      Text(
                        item.label,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                          color: active ? AetherColors.textPrimary : AetherColors.textSecondary,
                        ),
                      ),
                      if (item.count != null) ...<Widget>[
                        const SizedBox(width: 6),
                        Text(
                          '${item.count}',
                          style: TextStyle(
                            fontSize: 12,
                            color: active ? accent : AetherColors.textMuted,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
