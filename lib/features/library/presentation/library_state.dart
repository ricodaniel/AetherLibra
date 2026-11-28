import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';

import '../../../core/di/providers.dart';
import '../domain/book_entity.dart';
import '../domain/library_repository.dart';

/// Secciones del Floating Command Dock.
enum CanvasSection { nowReading, library, sync, importSearch }

final class CanvasSectionNotifier extends Notifier<CanvasSection> {
  @override
  CanvasSection build() => CanvasSection.nowReading;

  void select(CanvasSection s) => state = s;
}

final NotifierProvider<CanvasSectionNotifier, CanvasSection> canvasSectionProvider =
    NotifierProvider<CanvasSectionNotifier, CanvasSection>(CanvasSectionNotifier.new);

/// Libro mostrado en el panel de vista previa (Split-View).
final class SelectedBookNotifier extends Notifier<String?> {
  @override
  String? build() => null;

  void select(String? id) => state = id;
}

final NotifierProvider<SelectedBookNotifier, String?> selectedBookIdProvider =
    NotifierProvider<SelectedBookNotifier, String?>(SelectedBookNotifier.new);

final class LibraryQuery {
  const LibraryQuery({
    this.text = '',
    this.filter = LibraryFilter.all,
    this.sort = LibrarySort.recent,
    this.collectionId,
  });

  final String text;
  final LibraryFilter filter;
  final LibrarySort sort;
  final String? collectionId;

  LibraryQuery copyWith({String? text, LibraryFilter? filter, LibrarySort? sort, String? collectionId, bool clearCollection = false}) =>
      LibraryQuery(
        text: text ?? this.text,
        filter: filter ?? this.filter,
        sort: sort ?? this.sort,
        collectionId: clearCollection ? null : (collectionId ?? this.collectionId),
      );
}

final class LibraryQueryNotifier extends Notifier<LibraryQuery> {
  @override
  LibraryQuery build() => const LibraryQuery();

  void setText(String t) => state = state.copyWith(text: t);
  void setFilter(LibraryFilter f) => state = state.copyWith(filter: f);
  void setSort(LibrarySort s) => state = state.copyWith(sort: s);
  void setCollection(String? id) => state = state.copyWith(collectionId: id, clearCollection: id == null);
}

final NotifierProvider<LibraryQueryNotifier, LibraryQuery> libraryQueryProvider =
    NotifierProvider<LibraryQueryNotifier, LibraryQuery>(LibraryQueryNotifier.new);

final FutureProviderFamily<Set<String>, String> collectionMembersProvider =
    FutureProvider.family<Set<String>, String>((Ref ref, String id) {
  ref.watch(collectionsProvider);
  return ref.watch(libraryRepositoryProvider).bookIdsInCollection(id);
});

/// Lista filtrada/ordenada para la Biblioteca Total.
final Provider<AsyncValue<List<BookEntity>>> filteredBooksProvider =
    Provider<AsyncValue<List<BookEntity>>>((Ref ref) {
  final AsyncValue<List<BookEntity>> books = ref.watch(booksProvider);
  final LibraryQuery q = ref.watch(libraryQueryProvider);
  final Set<String>? members =
      q.collectionId == null ? null : ref.watch(collectionMembersProvider(q.collectionId!)).value;
  return books.whenData((List<BookEntity> all) {
    final String needle = q.text.trim().toLowerCase();
    final List<BookEntity> out = all.where((BookEntity b) {
      if (members != null && !members.contains(b.id)) {
        return false;
      }
      final bool passFilter = switch (q.filter) {
        LibraryFilter.all => true,
        LibraryFilter.reading => b.status == ReadingStatus.reading,
        LibraryFilter.finished => b.status == ReadingStatus.finished,
        LibraryFilter.favorites => b.isFavorite,
        LibraryFilter.unread => b.status == ReadingStatus.unread,
      };
      if (!passFilter) {
        return false;
      }
      return needle.isEmpty ||
          b.title.toLowerCase().contains(needle) ||
          b.author.toLowerCase().contains(needle) ||
          b.formatLabel.toLowerCase().contains(needle);
    }).toList();
    int byDate(DateTime? a, DateTime? b) => (b ?? DateTime(0)).compareTo(a ?? DateTime(0));
    switch (q.sort) {
      case LibrarySort.recent:
        out.sort((BookEntity a, BookEntity b) => byDate(a.lastReadAt ?? a.addedAt, b.lastReadAt ?? b.addedAt));
      case LibrarySort.title:
        out.sort((BookEntity a, BookEntity b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));
      case LibrarySort.author:
        out.sort((BookEntity a, BookEntity b) => a.author.toLowerCase().compareTo(b.author.toLowerCase()));
      case LibrarySort.progress:
        out.sort((BookEntity a, BookEntity b) => b.progressPercent.compareTo(a.progressPercent));
      case LibrarySort.size:
        out.sort((BookEntity a, BookEntity b) => b.fileSize.compareTo(a.fileSize));
      case LibrarySort.added:
        out.sort((BookEntity a, BookEntity b) => byDate(a.addedAt, b.addedAt));
    }
    return out;
  });
});

/// Lecturas activas para el Escenario 3D (en curso primero, luego recientes).
final Provider<List<BookEntity>> activeReadsProvider = Provider<List<BookEntity>>((Ref ref) {
  final List<BookEntity> all = ref.watch(booksProvider).value ?? const <BookEntity>[];
  final List<BookEntity> reading = all
      .where((BookEntity b) => b.status == ReadingStatus.reading || (b.lastReadAt != null && b.status != ReadingStatus.finished))
      .toList()
    ..sort((BookEntity a, BookEntity b) => (b.lastReadAt ?? b.addedAt).compareTo(a.lastReadAt ?? a.addedAt));
  if (reading.length >= 3) {
    return reading.take(12).toList();
  }
  final List<BookEntity> fill = all
      .where((BookEntity b) => !reading.contains(b) && b.status == ReadingStatus.unread)
      .take(6 - reading.length)
      .toList();
  final List<BookEntity> out = <BookEntity>[...reading, ...fill];
  return out.isEmpty ? all.take(6).toList() : out;
});

/// Estado de la importación en curso (para la barra de progreso global).
final class ImportProgressState {
  const ImportProgressState({this.active = false, this.done = 0, this.total = 0, this.current = '', this.lastSummary});

  final bool active;
  final int done;
  final int total;
  final String current;
  final String? lastSummary;
}

final class ImportProgressNotifier extends Notifier<ImportProgressState> {
  @override
  ImportProgressState build() => const ImportProgressState();

  void update(int done, int total, String current) =>
      state = ImportProgressState(active: done < total, done: done, total: total, current: current, lastSummary: state.lastSummary);

  void finish(String summary) => state = ImportProgressState(lastSummary: summary);
}

final NotifierProvider<ImportProgressNotifier, ImportProgressState> importProgressProvider =
    NotifierProvider<ImportProgressNotifier, ImportProgressState>(ImportProgressNotifier.new);
