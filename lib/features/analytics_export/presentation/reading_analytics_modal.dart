import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/constants/aether_colors.dart';
import '../../../core/constants/aether_metrics.dart';
import '../../../core/di/providers.dart';
import '../../../core/utils/formatters.dart';
import '../domain/analytics_models.dart';
import 'export_controller.dart';

final FutureProvider<ExportPayload> _analyticsPayloadProvider = FutureProvider<ExportPayload>((Ref ref) {
  ref.watch(readingLogsTickProvider);
  ref.watch(booksProvider);
  return ref.watch(analyticsServiceProvider).buildPayload();
});

/// Panel de analíticas de lectura con exportación Excel/Markdown.
abstract final class ReadingAnalyticsModal {
  static Future<void> show(BuildContext context) {
    final Size size = MediaQuery.sizeOf(context);
    final bool wide = size.width > AetherMetrics.splitViewBreakpoint && size.height > 560;
    if (wide) {
      return showDialog<void>(
        context: context,
        builder: (BuildContext context) => Dialog(
          insetPadding: const EdgeInsets.all(40),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760, maxHeight: 720),
            child: const _AnalyticsBody(),
          ),
        ),
      );
    }
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (BuildContext context) => const FractionallySizedBox(heightFactor: 0.9, child: _AnalyticsBody()),
    );
  }
}

class _AnalyticsBody extends ConsumerWidget {
  const _AnalyticsBody();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AsyncValue<ExportPayload> data = ref.watch(_analyticsPayloadProvider);
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 22, 24, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              const Icon(Icons.insights_rounded, color: AetherColors.cyan),
              const SizedBox(width: 10),
              Expanded(child: Text('Analíticas de lectura', style: Theme.of(context).textTheme.titleLarge)),
              IconButton(onPressed: () => Navigator.of(context).maybePop(), icon: const Icon(Icons.close_rounded)),
            ],
          ),
          const SizedBox(height: 16),
          Expanded(
            child: data.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (Object e, StackTrace _) => Center(child: Text('Error: $e')),
              data: (ExportPayload p) => _content(context, p),
            ),
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: <Widget>[
              FilledButton.icon(
                onPressed: () => ExportController.exportExcel(context, ref),
                icon: const Icon(Icons.grid_on_rounded),
                label: const Text('Exportar a Excel (.xlsx)'),
              ),
              OutlinedButton.icon(
                onPressed: () => ExportController.exportMarkdown(context, ref),
                icon: const Icon(Icons.notes_rounded),
                label: const Text('Exportar Markdown (.md)'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _content(BuildContext context, ExportPayload p) {
    final ReadingMetrics m = p.metrics;
    final List<ExportBookRow> top = List<ExportBookRow>.of(p.books)
      ..sort((ExportBookRow a, ExportBookRow b) => b.secondsRead.compareTo(a.secondsRead));
    return ListView(
      children: <Widget>[
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: <Widget>[
            _Stat('Tiempo total', Formatters.duration(Duration(seconds: m.totalSeconds)), Icons.timer_outlined),
            _Stat('Páginas leídas', '${m.totalPagesRead}', Icons.layers_outlined),
            _Stat('Racha', '${m.streakDays} día${m.streakDays == 1 ? '' : 's'}', Icons.local_fire_department_outlined,
                color: AetherColors.amber),
            _Stat('Terminados', '${m.finished} / ${m.totalBooks}', Icons.task_alt_rounded, color: AetherColors.emerald),
            _Stat('Sesiones', '${m.sessions}', Icons.history_rounded),
            _Stat('Notas', '${m.annotations}', Icons.edit_note_rounded),
            if (m.averageSecondsPerPage != null)
              _Stat('Ritmo', '${m.averageSecondsPerPage!.round()} s/pág.', Icons.speed_rounded),
          ],
        ),
        const SizedBox(height: 22),
        const Text('Últimos 14 días', style: TextStyle(fontWeight: FontWeight.w700)),
        const SizedBox(height: 10),
        SizedBox(height: 140, child: _DailyBars(seconds: m.dailySeconds)),
        const SizedBox(height: 22),
        const Text('Más leídos', style: TextStyle(fontWeight: FontWeight.w700)),
        const SizedBox(height: 6),
        for (final ExportBookRow b in top.take(6))
          if (b.secondsRead > 0)
            ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              title: Text(b.title, maxLines: 1, overflow: TextOverflow.ellipsis),
              subtitle: Text('${b.format} · ${Formatters.percent(b.progress)}'),
              trailing: Text(Formatters.duration(Duration(seconds: b.secondsRead)),
                  style: const TextStyle(color: AetherColors.cyan, fontWeight: FontWeight.w700)),
            ),
        if (top.every((ExportBookRow b) => b.secondsRead == 0))
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 8),
            child: Text('Aún no hay sesiones registradas. ¡Abre un libro para empezar!',
                style: TextStyle(color: AetherColors.textSecondary)),
          ),
      ],
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat(this.label, this.value, this.icon, {this.color = AetherColors.cyan});

  final String label;
  final String value;
  final IconData icon;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 160,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AetherColors.carbonRaised,
        borderRadius: BorderRadius.circular(AetherMetrics.radiusM),
        border: Border.all(color: AetherColors.stroke),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Icon(icon, size: 18, color: color),
          const SizedBox(height: 10),
          Text(value, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
          Text(label, style: const TextStyle(fontSize: 12, color: AetherColors.textSecondary)),
        ],
      ),
    );
  }
}

class _DailyBars extends StatelessWidget {
  const _DailyBars({required this.seconds});

  final List<int> seconds;

  @override
  Widget build(BuildContext context) {
    final int maxV = seconds.fold(0, math.max);
    final DateTime today = DateTime.now();
    const List<String> days = <String>['L', 'M', 'X', 'J', 'V', 'S', 'D'];
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: <Widget>[
        for (int i = 0; i < seconds.length; i++)
          Expanded(
            child: Tooltip(
              message: Formatters.duration(Duration(seconds: seconds[i])),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 3),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: <Widget>[
                    Flexible(
                      child: FractionallySizedBox(
                        heightFactor: maxV == 0 ? 0.03 : math.max(0.03, seconds[i] / maxV),
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(6),
                            gradient: LinearGradient(
                              begin: Alignment.bottomCenter,
                              end: Alignment.topCenter,
                              colors: i == seconds.length - 1
                                  ? const <Color>[AetherColors.petrol, AetherColors.cyan]
                                  : const <Color>[AetherColors.petrolDeep, AetherColors.petrol],
                            ),
                          ),
                          child: const SizedBox(width: double.infinity),
                        ),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      days[today.subtract(Duration(days: seconds.length - 1 - i)).weekday - 1],
                      style: const TextStyle(fontSize: 11, color: AetherColors.textMuted),
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }
}
