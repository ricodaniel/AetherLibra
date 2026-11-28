import 'package:meta/meta.dart';

/// Formatos de documento soportados por el pipeline unificado.
enum BookFormat {
  pdf('pdf', 'PDF'),
  epub('epub', 'EPUB'),
  txt('txt', 'TXT'),
  md('md', 'MD'),
  cbz('cbz', 'CBZ');

  const BookFormat(this.id, this.label);

  final String id;
  final String label;

  bool get isPaged => this == BookFormat.pdf || this == BookFormat.cbz;
  bool get isTextual => !isPaged;

  static BookFormat fromId(String id) => BookFormat.values.firstWhere(
        (BookFormat f) => f.id == id,
        orElse: () => BookFormat.pdf,
      );

  /// Detecta el formato por extensión. `null` si no es soportado.
  static BookFormat? fromExtension(String ext) {
    switch (ext.toLowerCase().replaceFirst('.', '')) {
      case 'pdf':
        return BookFormat.pdf;
      case 'epub':
        return BookFormat.epub;
      case 'txt':
      case 'text':
        return BookFormat.txt;
      case 'md':
      case 'markdown':
        return BookFormat.md;
      case 'cbz':
        return BookFormat.cbz;
      default:
        return null;
    }
  }
}

enum ReadingStatus {
  unread('unread', 'Sin empezar'),
  reading('reading', 'Leyendo'),
  finished('finished', 'Terminado');

  const ReadingStatus(this.id, this.label);

  final String id;
  final String label;

  static ReadingStatus fromId(String id) => ReadingStatus.values.firstWhere(
        (ReadingStatus s) => s.id == id,
        orElse: () => ReadingStatus.unread,
      );
}

@immutable
class BookEntity {
  const BookEntity({
    required this.id,
    required this.fileHash,
    required this.title,
    required this.filePath,
    required this.format,
    required this.fileSize,
    required this.updatedAt,
    required this.addedAt,
    this.author = '',
    this.archiveInternalPath,
    this.coverPath,
    this.accentColor,
    this.totalPages = 0,
    this.currentPage = 0,
    this.scrollOffsetY = 0,
    this.zoomLevel = 1,
    this.progressPercent = 0,
    this.status = ReadingStatus.unread,
    this.isFavorite = false,
    this.lastReadAt,
  });

  final String id;
  final String fileHash;
  final String title;
  final String author;
  final String filePath;

  /// Ruta del documento dentro de un contenedor `.zip` (null si es directo).
  final String? archiveInternalPath;
  final BookFormat format;
  final int fileSize;
  final String? coverPath;

  /// Color dominante de la portada (ARGB) para el "Ambient Cover Aura".
  final int? accentColor;
  final int totalPages;

  /// Índice de página/sección base 0.
  final int currentPage;

  /// Desplazamiento vertical normalizado dentro de la página (0..1).
  final double scrollOffsetY;
  final double zoomLevel;

  /// Progreso 0..1.
  final double progressPercent;
  final ReadingStatus status;
  final bool isFavorite;
  final DateTime? lastReadAt;
  final DateTime updatedAt;
  final DateTime addedAt;

  bool get isInArchive => archiveInternalPath != null;

  /// Etiqueta de formato: `PDF`, `PDF en ZIP`, `EPUB`...
  String get formatLabel => isInArchive && format != BookFormat.cbz
      ? '${format.label} en ZIP'
      : format.label;

  int get remainingPages =>
      totalPages <= 0 ? 0 : (totalPages - currentPage - 1).clamp(0, totalPages);

  BookEntity copyWith({
    String? title,
    String? author,
    String? filePath,
    String? coverPath,
    int? accentColor,
    int? totalPages,
    int? currentPage,
    double? scrollOffsetY,
    double? zoomLevel,
    double? progressPercent,
    ReadingStatus? status,
    bool? isFavorite,
    DateTime? lastReadAt,
    DateTime? updatedAt,
    int? fileSize,
  }) {
    return BookEntity(
      id: id,
      fileHash: fileHash,
      title: title ?? this.title,
      author: author ?? this.author,
      filePath: filePath ?? this.filePath,
      archiveInternalPath: archiveInternalPath,
      format: format,
      fileSize: fileSize ?? this.fileSize,
      coverPath: coverPath ?? this.coverPath,
      accentColor: accentColor ?? this.accentColor,
      totalPages: totalPages ?? this.totalPages,
      currentPage: currentPage ?? this.currentPage,
      scrollOffsetY: scrollOffsetY ?? this.scrollOffsetY,
      zoomLevel: zoomLevel ?? this.zoomLevel,
      progressPercent: progressPercent ?? this.progressPercent,
      status: status ?? this.status,
      isFavorite: isFavorite ?? this.isFavorite,
      lastReadAt: lastReadAt ?? this.lastReadAt,
      updatedAt: updatedAt ?? this.updatedAt,
      addedAt: addedAt,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is BookEntity &&
      other.id == id &&
      other.updatedAt == updatedAt &&
      other.currentPage == currentPage &&
      other.isFavorite == isFavorite &&
      other.status == status &&
      other.coverPath == coverPath &&
      other.totalPages == totalPages &&
      other.title == title;

  @override
  int get hashCode => Object.hash(
      id, updatedAt, currentPage, isFavorite, status, coverPath, totalPages, title);
}
