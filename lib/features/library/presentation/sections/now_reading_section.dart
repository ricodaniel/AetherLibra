import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/constants/aether_colors.dart';
import '../../../../core/constants/aether_metrics.dart';
import '../../../../core/di/providers.dart';
import '../../../analytics_export/presentation/reading_analytics_modal.dart';
import '../../domain/book_entity.dart';
import '../library_actions.dart';
import '../library_state.dart';
import '../widgets/ambient_cover_aura.dart';
import '../widgets/book_cover.dart';
import '../widgets/reading_stage_3d.dart';

/// Sección "Leyendo Ahora": atmósfera adaptativa + escenario 3D + recientes.
class NowReadingSection extends ConsumerStatefulWidget {
  const NowReadingSection({required this.wide, super.key});

  final bool wide;

  @override
  ConsumerState<NowReadingSection> createState() => _NowReadingSectionState();
}

class _NowReadingSectionState extends ConsumerState<NowReadingSection> {
  String? _focusedId;

  @override
  Widget build(BuildContext context) {
    final List<BookEntity> active = ref.watch(activeReadsProvider);
    final List<BookEntity> all = ref.watch(booksProvider).value ?? const <BookEntity>[];
    if (ref.watch(booksProvider).isLoading && all.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    if (all.isEmpty) {
      return const _EmptyLibrary();
    }
    final BookEntity focused = active.firstWhere((BookEntity b) => b.id == _focusedId, orElse: () => active.first);
    final Color? accent = focused.accentColor != null ? Color(focused.accentColor!) : null;
    final List<BookEntity> recent = List<BookEntity>.of(all)
      ..sort((BookEntity a, BookEntity b) => b.addedAt.compareTo(a.addedAt));
    final int hour = DateTime.now().hour;
    final String greeting = hour < 6 ? 'Buenas noches' : hour < 13 ? 'Buenos días' : hour < 20 ? 'Buenas tardes' : 'Buenas noches';
    final TextTheme t = Theme.of(context).textTheme;

    return CustomScrollView(
      slivers: <Widget>[
        SliverToBoxAdapter(
          child: AmbientCoverAura(
            accent: accent,
            child: SafeArea(
              bottom: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(AetherMetrics.gutter, 18, AetherMetrics.gutter, 28),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              Text(greeting.toUpperCase(),
                                  style: const TextStyle(fontSize: 11, letterSpacing: 2, color: AetherColors.textSecondary, fontWeight: FontWeight.w700)),
                              const SizedBox(height: 4),
                              Text('Leyendo ahora', style: t.headlineMedium),
                            ],
                          ),
                        ),
                        IconButton.filledTonal(
                          tooltip: 'Analíticas y exportación',
                          onPressed: () => ReadingAnalyticsModal.show(context),
                          icon: const Icon(Icons.insights_rounded),
                        ),
                      ],
                    ),
                    const SizedBox(height: 26),
                    ReadingStage3D(
                      books: active,
                      compact: !widget.wide,
                      onFocusChanged: (BookEntity b) {
                        setState(() => _focusedId = b.id);
                        if (widget.wide) {
                          ref.read(selectedBookIdProvider.notifier).select(b.id);
                        }
                      },
                      onOpen: (BookEntity b) => LibraryActions.openBook(context, ref, b),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(AetherMetrics.gutter, 8, AetherMetrics.gutter, 12),
            child: Row(
              children: <Widget>[
                Text('Añadidos recientemente', style: t.titleMedium),
                const Spacer(),
                TextButton(
                  onPressed: () => ref.read(canvasSectionProvider.notifier).select(CanvasSection.library),
                  child: const Text('Ver biblioteca'),
                ),
              ],
            ),
          ),
        ),
        SliverToBoxAdapter(
          child: SizedBox(
            height: 196,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: AetherMetrics.gutter),
              itemCount: recent.length.clamp(0, 20),
              separatorBuilder: (BuildContext context, int index) => const SizedBox(width: 14),
              itemBuilder: (BuildContext context, int i) {
                final BookEntity b = recent[i];
                return GestureDetector(
                  onTap: () => widget.wide
                      ? ref.read(selectedBookIdProvider.notifier).select(b.id)
                      : LibraryActions.openBook(context, ref, b),
                  onDoubleTap: () => LibraryActions.openBook(context, ref, b),
                  child: MouseRegion(
                    cursor: SystemMouseCursors.click,
                    child: SizedBox(
                      width: 104,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          BookCover(book: b, width: 104, radius: 10),
                          const SizedBox(height: 6),
                          Text(b.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ),
        const SliverToBoxAdapter(child: SizedBox(height: AetherMetrics.dockHeight + 48)),
      ],
    );
  }
}

class _EmptyLibrary extends ConsumerWidget {
  const _EmptyLibrary();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return AmbientCoverAura(
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(32),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: Column(
              children: <Widget>[
                Container(
                  width: 96,
                  height: 96,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: const RadialGradient(colors: <Color>[AetherColors.cyan, AetherColors.petrol]),
                    boxShadow: <BoxShadow>[BoxShadow(color: AetherColors.cyan.withValues(alpha: 0.4), blurRadius: 40)],
                  ),
                  child: const Icon(Icons.auto_stories_rounded, size: 46, color: AetherColors.carbon),
                ),
                const SizedBox(height: 26),
                Text('Tu biblioteca está lista', style: Theme.of(context).textTheme.headlineSmall, textAlign: TextAlign.center),
                const SizedBox(height: 10),
                Text(
                  Platform.isWindows
                      ? 'Arrastra aquí PDF, EPUB, TXT, MD, CBZ o ZIP, o impórtalos desde una carpeta. Todo se queda en tu equipo.'
                      : 'Importa PDF, EPUB, TXT, MD, CBZ o ZIP desde tu dispositivo, o recíbelos desde tu PC con AetherSync.',
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: AetherColors.textSecondary, height: 1.5),
                ),
                const SizedBox(height: 26),
                Wrap(
                  alignment: WrapAlignment.center,
                  spacing: 12,
                  runSpacing: 12,
                  children: <Widget>[
                    FilledButton.icon(
                      onPressed: () => LibraryActions.importFiles(context, ref),
                      icon: const Icon(Icons.file_open_rounded),
                      label: const Text('Importar archivos'),
                    ),
                    if (Platform.isWindows)
                      OutlinedButton.icon(
                        onPressed: () => LibraryActions.importFolder(context, ref),
                        icon: const Icon(Icons.create_new_folder_outlined),
                        label: const Text('Importar carpeta'),
                      ),
                    OutlinedButton.icon(
                      onPressed: () => ref.read(canvasSectionProvider.notifier).select(CanvasSection.sync),
                      icon: const Icon(Icons.sync_alt_rounded),
                      label: const Text('AetherSync'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
