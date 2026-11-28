import '../../../core/constants/aether_metrics.dart';
import 'book_entity.dart';

/// Estimación de tiempo restante a partir del ritmo observado.
abstract final class ReadingEstimator {
  /// Ritmo por defecto según la granularidad de "página" del formato.
  static double defaultPace(BookFormat f) => switch (f) {
        BookFormat.pdf => AetherMetrics.defaultSecondsPerPage,
        BookFormat.cbz => 20,
        // Secciones reflowables (~6000 caracteres o un capítulo EPUB).
        BookFormat.epub || BookFormat.txt || BookFormat.md => 420,
      };

  static Duration remaining(BookEntity b, {double? bookPace}) {
    if (b.totalPages <= 0) {
      return Duration.zero;
    }
    final double pace = bookPace ?? defaultPace(b.format);
    final double pagesLeft = (b.totalPages - b.currentPage - b.scrollOffsetY).clamp(0, b.totalPages.toDouble());
    return Duration(seconds: (pagesLeft * pace).round());
  }
}
