import '../domain/book_entity.dart';

/// Traducción fila SQLite ⇄ entidad de dominio.
abstract final class BookMapper {
  static BookEntity fromRow(Map<String, Object?> r) {
    DateTime? ts(Object? v) =>
        v == null ? null : DateTime.fromMillisecondsSinceEpoch((v as num).toInt());
    return BookEntity(
      id: r['id'] as String,
      fileHash: r['file_hash'] as String,
      title: r['title'] as String,
      author: (r['author'] as String?) ?? '',
      filePath: r['file_path'] as String,
      archiveInternalPath: r['archive_internal_path'] as String?,
      format: BookFormat.fromId(r['format'] as String),
      fileSize: ((r['file_size'] as num?) ?? 0).toInt(),
      coverPath: r['cover_path'] as String?,
      accentColor: (r['accent_color'] as num?)?.toInt(),
      totalPages: ((r['total_pages'] as num?) ?? 0).toInt(),
      currentPage: ((r['current_page'] as num?) ?? 0).toInt(),
      scrollOffsetY: ((r['scroll_offset_y'] as num?) ?? 0).toDouble(),
      zoomLevel: ((r['zoom_level'] as num?) ?? 1).toDouble(),
      progressPercent: ((r['progress_percent'] as num?) ?? 0).toDouble(),
      status: ReadingStatus.fromId((r['status'] as String?) ?? 'unread'),
      isFavorite: ((r['is_favorite'] as num?) ?? 0).toInt() == 1,
      lastReadAt: ts(r['last_read_at']),
      addedAt: ts(r['added_at']) ?? DateTime.fromMillisecondsSinceEpoch(0),
      updatedAt: ts(r['updated_at']) ?? DateTime.fromMillisecondsSinceEpoch(0),
    );
  }

  static Map<String, Object?> toRow(BookEntity b) => <String, Object?>{
        'id': b.id,
        'file_hash': b.fileHash,
        'title': b.title,
        'author': b.author,
        'file_path': b.filePath,
        'archive_internal_path': b.archiveInternalPath,
        'format': b.format.id,
        'file_size': b.fileSize,
        'cover_path': b.coverPath,
        'accent_color': b.accentColor,
        'total_pages': b.totalPages,
        'current_page': b.currentPage,
        'scroll_offset_y': b.scrollOffsetY,
        'zoom_level': b.zoomLevel,
        'progress_percent': b.progressPercent,
        'status': b.status.id,
        'is_favorite': b.isFavorite ? 1 : 0,
        'last_read_at': b.lastReadAt?.millisecondsSinceEpoch,
        'added_at': b.addedAt.millisecondsSinceEpoch,
        'updated_at': b.updatedAt.millisecondsSinceEpoch,
      };
}
