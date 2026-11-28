import '../../library/domain/book_entity.dart';
import '../../library/domain/library_repository.dart';
import '../../reader/domain/reader_entities.dart';
import '../domain/analytics_models.dart';

/// Agrega métricas de lectura y prepara cargas de exportación.
final class AnalyticsService {
  AnalyticsService(this._library, this._progress, this._annotations);

  final LibraryRepository _library;
  final ProgressRepository _progress;
  final AnnotationRepository _annotations;

  Future<ExportPayload> buildPayload({String? bookId}) async {
    final List<BookEntity> allBooks = await _library.getBooks();
    final List<BookEntity> books =
        bookId == null ? allBooks : allBooks.where((BookEntity b) => b.id == bookId).toList();
    final Map<String, BookEntity> byId = <String, BookEntity>{for (final BookEntity b in allBooks) b.id: b};
    final List<ReadingLogEntry> logs = await _progress.getLogs(bookId: bookId);
    final List<AnnotationEntity> anns =
        bookId == null ? await _annotations.getAll() : await _annotations.getForBook(bookId);

    final Map<String, int> secondsByBook = <String, int>{};
    for (final ReadingLogEntry l in logs) {
      secondsByBook[l.bookId] = (secondsByBook[l.bookId] ?? 0) + l.durationSeconds;
    }

    final DateTime now = DateTime.now();
    final DateTime today = DateTime(now.year, now.month, now.day);
    final List<int> daily = List<int>.filled(14, 0);
    final Set<int> activeDays = <int>{};
    for (final ReadingLogEntry l in logs) {
      final DateTime d = DateTime(l.startedAt.year, l.startedAt.month, l.startedAt.day);
      final int ago = today.difference(d).inDays;
      activeDays.add(ago);
      if (ago >= 0 && ago < 14) {
        daily[13 - ago] += l.durationSeconds;
      }
    }
    int streak = 0;
    for (int ago = activeDays.contains(0) ? 0 : 1; activeDays.contains(ago); ago++) {
      streak++;
    }

    final ReadingMetrics metrics = ReadingMetrics(
      totalBooks: books.length,
      reading: books.where((BookEntity b) => b.status == ReadingStatus.reading).length,
      finished: books.where((BookEntity b) => b.status == ReadingStatus.finished).length,
      favorites: books.where((BookEntity b) => b.isFavorite).length,
      totalSeconds: logs.fold(0, (int s, ReadingLogEntry l) => s + l.durationSeconds),
      totalPagesRead: logs.fold(0, (int s, ReadingLogEntry l) => s + l.pagesRead),
      sessions: logs.length,
      annotations: anns.length,
      dailySeconds: daily,
      streakDays: streak,
      averageSecondsPerPage: await _progress.averageSecondsPerPage(bookId: bookId),
    );

    return ExportPayload(
      title: bookId == null ? 'Informe de lectura AetherLibra' : 'Informe · ${books.firstOrNull?.title ?? ''}',
      generatedAt: now,
      metrics: metrics,
      books: <ExportBookRow>[
        for (final BookEntity b in books)
          ExportBookRow(
            id: b.id,
            title: b.title,
            author: b.author,
            format: b.formatLabel,
            fileSize: b.fileSize,
            totalPages: b.totalPages,
            currentPage: b.currentPage + 1,
            progress: b.progressPercent,
            status: b.status.label,
            isFavorite: b.isFavorite,
            secondsRead: secondsByBook[b.id] ?? 0,
            addedAt: b.addedAt,
            lastReadAt: b.lastReadAt,
          ),
      ],
      sessions: <ExportSessionRow>[
        for (final ReadingLogEntry l in logs)
          ExportSessionRow(
            bookTitle: byId[l.bookId]?.title ?? '—',
            startedAt: l.startedAt,
            durationSeconds: l.durationSeconds,
            pagesRead: l.pagesRead,
            startPage: l.startPage + 1,
            endPage: l.endPage + 1,
          ),
      ],
      annotations: <ExportAnnotationRow>[
        for (final AnnotationEntity a in anns)
          ExportAnnotationRow(
            bookTitle: byId[a.bookId]?.title ?? '—',
            kind: switch (a.kind) {
              AnnotationKind.highlight => 'Subrayado',
              AnnotationKind.note => 'Nota',
              AnnotationKind.bookmark => 'Marcador',
            },
            page: a.pageNumber + 1,
            selectedText: a.selectedText,
            note: a.noteContent,
            colorHex: a.colorHex,
            createdAt: a.createdAt,
          ),
      ],
    );
  }
}
