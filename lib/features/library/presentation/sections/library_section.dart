import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/constants/aether_colors.dart';
import '../../../../core/constants/aether_metrics.dart';
import '../../../../core/di/providers.dart';
import '../../../../shared/widgets/action_chip_row.dart';
import '../../../analytics_export/presentation/reading_analytics_modal.dart';
import '../../domain/book_entity.dart';
import '../../domain/collection_entity.dart';
import '../../domain/library_repository.dart';
import '../library_actions.dart';
import '../library_state.dart';
import '../widgets/book_preview_panel.dart';
import '../widgets/smart_glass_tile.dart';

/// Biblioteca Total: búsqueda, filtros por estado, colecciones y orden.
class LibrarySection extends ConsumerWidget {
  const LibrarySection({required this.wide, super.key, this.searchFocus});

  final bool wide;
  final FocusNode? searchFocus;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AsyncValue<List<BookEntity>> filtered = ref.watch(filteredBooksProvider);
    final List<BookEntity> all = ref.watch(booksProvider).value ?? const <BookEntity>[];
    final List<CollectionEntity> collections = ref.watch(collectionsProvider).value ?? const <CollectionEntity>[];
    final LibraryQuery q = ref.watch(libraryQueryProvider);
    final String? selectedId = ref.watch(selectedBookIdProvider);
    final TextTheme t = Theme.of(context).textTheme;

    int count(bool Function(BookEntity) f) => all.where(f).length;

    return CustomScrollView(
      slivers: <Widget>[
        SliverToBoxAdapter(
          child: SafeArea(
            bottom: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(AetherMetrics.gutter, 20, AetherMetrics.gutter, 14),
              child: Row(
                children: <Widget>[
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text('Biblioteca total', style: t.headlineMedium),
                        Text('${all.length} documento${all.length == 1 ? '' : 's'}', style: t.bodySmall),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Analíticas',
                    onPressed: () => ReadingAnalyticsModal.show(context),
                    icon: const Icon(Icons.insights_rounded),
                  ),
                  IconButton.filled(
                    tooltip: 'Importar (Ctrl+O)',
                    onPressed: () => LibraryActions.importFiles(context, ref),
                    icon: const Icon(Icons.add_rounded),
                  ),
                ],
              ),
            ),
          ),
        ),
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: AetherMetrics.gutter),
            child: TextField(
              focusNode: searchFocus,
              onChanged: ref.read(libraryQueryProvider.notifier).setText,
              decoration: InputDecoration(
                hintText: 'Buscar por título, autor o formato…',
                prefixIcon: const Icon(Icons.search_rounded),
                suffixIcon: PopupMenuButton<LibrarySort>(
                  tooltip: 'Ordenar',
                  icon: const Icon(Icons.sort_rounded),
                  initialValue: q.sort,
                  onSelected: ref.read(libraryQueryProvider.notifier).setSort,
                  itemBuilder: (BuildContext context) => const <PopupMenuEntry<LibrarySort>>[
                    PopupMenuItem<LibrarySort>(value: LibrarySort.recent, child: Text('Lectura reciente')),
                    PopupMenuItem<LibrarySort>(value: LibrarySort.added, child: Text('Añadidos recientemente')),
                    PopupMenuItem<LibrarySort>(value: LibrarySort.title, child: Text('Título (A–Z)')),
                    PopupMenuItem<LibrarySort>(value: LibrarySort.author, child: Text('Autor (A–Z)')),
                    PopupMenuItem<LibrarySort>(value: LibrarySort.progress, child: Text('Progreso')),
                    PopupMenuItem<LibrarySort>(value: LibrarySort.size, child: Text('Tamaño')),
                  ],
                ),
              ),
            ),
          ),
        ),
        const SliverToBoxAdapter(child: SizedBox(height: 14)),
        SliverToBoxAdapter(
          child: ActionChipRow<LibraryFilter>(
            selected: q.filter,
            onSelected: ref.read(libraryQueryProvider.notifier).setFilter,
            items: <ActionChipItem<LibraryFilter>>[
              ActionChipItem<LibraryFilter>(value: LibraryFilter.all, label: 'Todos', icon: Icons.apps_rounded, count: all.length),
              ActionChipItem<LibraryFilter>(
                value: LibraryFilter.reading,
                label: 'Leyendo',
                icon: Icons.auto_stories_rounded,
                count: count((BookEntity b) => b.status == ReadingStatus.reading),
              ),
              ActionChipItem<LibraryFilter>(
                value: LibraryFilter.finished,
                label: 'Terminados',
                icon: Icons.task_alt_rounded,
                color: AetherColors.emerald,
                count: count((BookEntity b) => b.status == ReadingStatus.finished),
              ),
              ActionChipItem<LibraryFilter>(
                value: LibraryFilter.favorites,
                label: 'Favoritos',
                icon: Icons.star_rounded,
                color: AetherColors.amber,
                count: count((BookEntity b) => b.isFavorite),
              ),
              ActionChipItem<LibraryFilter>(
                value: LibraryFilter.unread,
                label: 'Sin empezar',
                icon: Icons.fiber_new_outlined,
                count: count((BookEntity b) => b.status == ReadingStatus.unread),
              ),
            ],
          ),
        ),
        if (collections.isNotEmpty) ...<Widget>[
          const SliverToBoxAdapter(child: SizedBox(height: 10)),
          SliverToBoxAdapter(
            child: ActionChipRow<String?>(
              selected: q.collectionId,
              onSelected: ref.read(libraryQueryProvider.notifier).setCollection,
              items: <ActionChipItem<String?>>[
                const ActionChipItem<String?>(value: null, label: 'Todas las colecciones', icon: Icons.folder_open_rounded),
                for (final CollectionEntity c in collections)
                  ActionChipItem<String?>(value: c.id, label: c.name, icon: Icons.folder_special_rounded, count: c.bookCount),
              ],
            ),
          ),
        ],
        const SliverToBoxAdapter(child: SizedBox(height: 16)),
        ...filtered.when(
          loading: () => <Widget>[const SliverFillRemaining(child: Center(child: CircularProgressIndicator()))],
          error: (Object e, StackTrace _) => <Widget>[SliverFillRemaining(child: Center(child: Text('Error: $e')))],
          data: (List<BookEntity> books) => books.isEmpty
              ? <Widget>[
                  const SliverFillRemaining(
                    hasScrollBody: false,
                    child: Center(
                      child: Padding(
                        padding: EdgeInsets.all(32),
                        child: Text('No hay documentos que coincidan.', style: TextStyle(color: AetherColors.textSecondary)),
                      ),
                    ),
                  ),
                ]
              : <Widget>[
                  SliverPadding(
                    padding: const EdgeInsets.symmetric(horizontal: AetherMetrics.gutter),
                    sliver: SliverGrid.builder(
                      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                        maxCrossAxisExtent: 470,
                        mainAxisExtent: 134,
                        crossAxisSpacing: AetherMetrics.gap,
                        mainAxisSpacing: AetherMetrics.gap,
                      ),
                      itemCount: books.length,
                      itemBuilder: (BuildContext context, int i) {
                        final BookEntity b = books[i];
                        return SmartGlassTile(
                          key: ValueKey<String>(b.id),
                          book: b,
                          selected: wide && b.id == selectedId,
                          onTap: () => wide
                              ? ref.read(selectedBookIdProvider.notifier).select(b.id)
                              : LibraryActions.openBook(context, ref, b),
                          onDoubleTap: wide ? () => LibraryActions.openBook(context, ref, b) : null,
                          onLongPress: () => wide
                              ? LibraryActions.openBook(context, ref, b)
                              : BookPreviewPanel.showAsSheet(context, b.id),
                        );
                      },
                    ),
                  ),
                ],
        ),
        const SliverToBoxAdapter(child: SizedBox(height: AetherMetrics.dockHeight + 48)),
      ],
    );
  }
}
