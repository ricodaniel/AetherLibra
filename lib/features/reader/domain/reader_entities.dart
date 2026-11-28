import 'package:meta/meta.dart';

/// Coordenadas exactas de continuidad ("Zero-Loss Resume").
@immutable
class ReadingPosition {
  const ReadingPosition({
    required this.page,
    required this.totalPages,
    this.scrollOffsetY = 0,
    this.zoomLevel = 1,
  });

  /// Página/sección base 0.
  final int page;
  final int totalPages;

  /// Desplazamiento vertical normalizado (0..1) dentro de la página.
  final double scrollOffsetY;
  final double zoomLevel;

  double get progress {
    if (totalPages <= 0) {
      return 0;
    }
    final double exact = (page + scrollOffsetY.clamp(0, 1)) / totalPages;
    return exact.clamp(0, 1);
  }

  bool get isAtEnd => totalPages > 0 && page >= totalPages - 1 && scrollOffsetY >= 0.95;

  @override
  bool operator ==(Object other) =>
      other is ReadingPosition &&
      other.page == page &&
      other.totalPages == totalPages &&
      (other.scrollOffsetY - scrollOffsetY).abs() < 0.0005 &&
      (other.zoomLevel - zoomLevel).abs() < 0.0005;

  @override
  int get hashCode => Object.hash(page, totalPages, (scrollOffsetY * 2000).round(),
      (zoomLevel * 2000).round());

  @override
  String toString() =>
      'ReadingPosition(page: $page/$totalPages, y: ${scrollOffsetY.toStringAsFixed(4)}, zoom: ${zoomLevel.toStringAsFixed(3)})';
}

enum AnnotationKind {
  highlight('highlight'),
  note('note'),
  bookmark('bookmark');

  const AnnotationKind(this.id);
  final String id;

  static AnnotationKind fromId(String id) => AnnotationKind.values.firstWhere(
        (AnnotationKind k) => k.id == id,
        orElse: () => AnnotationKind.highlight,
      );
}

/// Subrayado, nota contextual o marcador.
@immutable
class AnnotationEntity {
  const AnnotationEntity({
    required this.id,
    required this.bookId,
    required this.pageNumber,
    required this.kind,
    required this.createdAt,
    required this.updatedAt,
    this.selectedText = '',
    this.noteContent = '',
    this.colorHex = '#FFE066',
    this.isDeleted = false,
  });

  final String id;
  final String bookId;
  final int pageNumber;
  final AnnotationKind kind;
  final String selectedText;
  final String noteContent;
  final String colorHex;
  final DateTime createdAt;
  final DateTime updatedAt;

  /// Lápida para sincronización (borrado lógico).
  final bool isDeleted;

  AnnotationEntity copyWith({
    String? noteContent,
    String? colorHex,
    bool? isDeleted,
    DateTime? updatedAt,
  }) =>
      AnnotationEntity(
        id: id,
        bookId: bookId,
        pageNumber: pageNumber,
        kind: kind,
        selectedText: selectedText,
        noteContent: noteContent ?? this.noteContent,
        colorHex: colorHex ?? this.colorHex,
        createdAt: createdAt,
        updatedAt: updatedAt ?? this.updatedAt,
        isDeleted: isDeleted ?? this.isDeleted,
      );

  @override
  bool operator ==(Object other) =>
      other is AnnotationEntity && other.id == id && other.updatedAt == updatedAt;

  @override
  int get hashCode => Object.hash(id, updatedAt);
}

/// Registro de una sesión de lectura.
@immutable
class ReadingLogEntry {
  const ReadingLogEntry({
    required this.id,
    required this.bookId,
    required this.startedAt,
    required this.endedAt,
    required this.durationSeconds,
    required this.pagesRead,
    required this.startPage,
    required this.endPage,
  });

  final String id;
  final String bookId;
  final DateTime startedAt;
  final DateTime endedAt;
  final int durationSeconds;
  final int pagesRead;
  final int startPage;
  final int endPage;
}

abstract interface class AnnotationRepository {
  Stream<List<AnnotationEntity>> watchForBook(String bookId);
  Future<List<AnnotationEntity>> getForBook(String bookId, {bool includeDeleted});
  Future<List<AnnotationEntity>> getAll({bool includeDeleted});
  Future<void> upsert(AnnotationEntity annotation);
  Future<void> softDelete(String id);
}

abstract interface class ProgressRepository {
  /// Persiste la posición exacta de forma atómica.
  Future<void> savePosition(String bookId, ReadingPosition position);
  Future<void> addReadingLog(ReadingLogEntry entry);
  Future<List<ReadingLogEntry>> getLogs({String? bookId});

  /// Segundos medios por página observados (null si no hay historial).
  Future<double?> averageSecondsPerPage({String? bookId});
}
