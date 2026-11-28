import 'package:meta/meta.dart';

/// Fila de libro preparada para exportación (tipos primitivos → apta para
/// enviarse a un isolate).
@immutable
class ExportBookRow {
  const ExportBookRow({
    required this.id,
    required this.title,
    required this.author,
    required this.format,
    required this.fileSize,
    required this.totalPages,
    required this.currentPage,
    required this.progress,
    required this.status,
    required this.isFavorite,
    required this.secondsRead,
    required this.addedAt,
    this.lastReadAt,
  });

  final String id;
  final String title;
  final String author;
  final String format;
  final int fileSize;
  final int totalPages;
  final int currentPage;
  final double progress;
  final String status;
  final bool isFavorite;
  final int secondsRead;
  final DateTime addedAt;
  final DateTime? lastReadAt;
}

@immutable
class ExportSessionRow {
  const ExportSessionRow({
    required this.bookTitle,
    required this.startedAt,
    required this.durationSeconds,
    required this.pagesRead,
    required this.startPage,
    required this.endPage,
  });

  final String bookTitle;
  final DateTime startedAt;
  final int durationSeconds;
  final int pagesRead;
  final int startPage;
  final int endPage;
}

@immutable
class ExportAnnotationRow {
  const ExportAnnotationRow({
    required this.bookTitle,
    required this.kind,
    required this.page,
    required this.selectedText,
    required this.note,
    required this.colorHex,
    required this.createdAt,
  });

  final String bookTitle;
  final String kind;
  final int page;
  final String selectedText;
  final String note;
  final String colorHex;
  final DateTime createdAt;
}

/// Métricas agregadas de lectura.
@immutable
class ReadingMetrics {
  const ReadingMetrics({
    required this.totalBooks,
    required this.reading,
    required this.finished,
    required this.favorites,
    required this.totalSeconds,
    required this.totalPagesRead,
    required this.sessions,
    required this.annotations,
    required this.dailySeconds,
    required this.streakDays,
    this.averageSecondsPerPage,
  });

  final int totalBooks;
  final int reading;
  final int finished;
  final int favorites;
  final int totalSeconds;
  final int totalPagesRead;
  final int sessions;
  final int annotations;

  /// Últimos 14 días, del más antiguo al más reciente.
  final List<int> dailySeconds;
  final int streakDays;
  final double? averageSecondsPerPage;
}

/// Carga completa a exportar.
@immutable
class ExportPayload {
  const ExportPayload({
    required this.title,
    required this.generatedAt,
    required this.metrics,
    required this.books,
    required this.sessions,
    required this.annotations,
  });

  final String title;
  final DateTime generatedAt;
  final ReadingMetrics metrics;
  final List<ExportBookRow> books;
  final List<ExportSessionRow> sessions;
  final List<ExportAnnotationRow> annotations;
}
