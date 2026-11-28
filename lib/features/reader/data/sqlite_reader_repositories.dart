import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../../../core/database/app_database.dart';
import '../domain/reader_entities.dart';

final class SqliteAnnotationRepository implements AnnotationRepository {
  SqliteAnnotationRepository(this._db);

  final AppDatabase _db;

  static AnnotationEntity fromRow(Map<String, Object?> r) => AnnotationEntity(
        id: r['id'] as String,
        bookId: r['book_id'] as String,
        pageNumber: (r['page_number'] as num).toInt(),
        kind: AnnotationKind.fromId(r['kind'] as String),
        selectedText: (r['selected_text'] as String?) ?? '',
        noteContent: (r['note_content'] as String?) ?? '',
        colorHex: (r['color_hex'] as String?) ?? '#FFE066',
        isDeleted: ((r['is_deleted'] as num?) ?? 0).toInt() == 1,
        createdAt: DateTime.fromMillisecondsSinceEpoch((r['created_at'] as num).toInt()),
        updatedAt: DateTime.fromMillisecondsSinceEpoch((r['updated_at'] as num).toInt()),
      );

  static Map<String, Object?> toRow(AnnotationEntity a) => <String, Object?>{
        'id': a.id,
        'book_id': a.bookId,
        'kind': a.kind.id,
        'page_number': a.pageNumber,
        'selected_text': a.selectedText,
        'note_content': a.noteContent,
        'color_hex': a.colorHex,
        'is_deleted': a.isDeleted ? 1 : 0,
        'created_at': a.createdAt.millisecondsSinceEpoch,
        'updated_at': a.updatedAt.millisecondsSinceEpoch,
      };

  @override
  Stream<List<AnnotationEntity>> watchForBook(String bookId) =>
      _db.watch(<String>{Tables.annotations}, () => getForBook(bookId));

  @override
  Future<List<AnnotationEntity>> getForBook(String bookId, {bool includeDeleted = false}) async {
    final List<Map<String, Object?>> rows = await _db.query(
      'SELECT * FROM annotations WHERE book_id = ? ${includeDeleted ? '' : 'AND is_deleted = 0'} '
      'ORDER BY page_number, created_at',
      <Object?>[bookId],
    );
    return rows.map(fromRow).toList(growable: false);
  }

  @override
  Future<List<AnnotationEntity>> getAll({bool includeDeleted = false}) async {
    final List<Map<String, Object?>> rows = await _db.query(
      'SELECT * FROM annotations ${includeDeleted ? '' : 'WHERE is_deleted = 0'} '
      'ORDER BY book_id, page_number, created_at',
    );
    return rows.map(fromRow).toList(growable: false);
  }

  @override
  Future<void> upsert(AnnotationEntity a) {
    return _db.write(<String>{Tables.annotations}, (Transaction txn) async {
      final Map<String, Object?> row = toRow(a);
      final int n = await txn.update(Tables.annotations, Map<String, Object?>.of(row)..remove('id'),
          where: 'id = ?', whereArgs: <Object?>[a.id]);
      if (n == 0) {
        await txn.insert(Tables.annotations, row);
      }
    });
  }

  @override
  Future<void> softDelete(String id) {
    return _db.write(<String>{Tables.annotations}, (Transaction txn) async {
      await txn.update(
        Tables.annotations,
        <String, Object?>{'is_deleted': 1, 'updated_at': DateTime.now().millisecondsSinceEpoch},
        where: 'id = ?',
        whereArgs: <Object?>[id],
      );
    });
  }
}

final class SqliteProgressRepository implements ProgressRepository {
  SqliteProgressRepository(this._db);

  final AppDatabase _db;

  @override
  Future<void> savePosition(String bookId, ReadingPosition pos) {
    return _db.write(<String>{Tables.books}, (Transaction txn) async {
      final int now = DateTime.now().millisecondsSinceEpoch;
      final double progress = pos.isAtEnd ? 1.0 : pos.progress;
      // El estado sólo avanza: un libro terminado no vuelve a "leyendo" al
      // reabrirse, salvo que se reinicie explícitamente.
      await txn.rawUpdate('''
        UPDATE books SET
          current_page = ?, total_pages = ?, scroll_offset_y = ?, zoom_level = ?,
          progress_percent = ?,
          status = CASE WHEN ? = 1 THEN 'finished'
                        WHEN status = 'finished' THEN 'finished'
                        ELSE 'reading' END,
          last_read_at = ?, updated_at = ?
        WHERE id = ?''', <Object?>[
        pos.page,
        pos.totalPages,
        pos.scrollOffsetY,
        pos.zoomLevel,
        progress,
        if (pos.isAtEnd) 1 else 0,
        now,
        now,
        bookId,
      ]);
    });
  }

  @override
  Future<void> addReadingLog(ReadingLogEntry e) {
    return _db.write(<String>{Tables.readingLogs}, (Transaction txn) async {
      await txn.insert(Tables.readingLogs, <String, Object?>{
        'id': e.id,
        'book_id': e.bookId,
        'started_at': e.startedAt.millisecondsSinceEpoch,
        'ended_at': e.endedAt.millisecondsSinceEpoch,
        'duration_seconds': e.durationSeconds,
        'pages_read': e.pagesRead,
        'start_page': e.startPage,
        'end_page': e.endPage,
      });
    });
  }

  @override
  Future<List<ReadingLogEntry>> getLogs({String? bookId}) async {
    final List<Map<String, Object?>> rows = await _db.query(
      'SELECT * FROM reading_logs ${bookId == null ? '' : 'WHERE book_id = ?'} ORDER BY started_at DESC',
      bookId == null ? null : <Object?>[bookId],
    );
    return <ReadingLogEntry>[
      for (final Map<String, Object?> r in rows)
        ReadingLogEntry(
          id: r['id'] as String,
          bookId: r['book_id'] as String,
          startedAt: DateTime.fromMillisecondsSinceEpoch((r['started_at'] as num).toInt()),
          endedAt: DateTime.fromMillisecondsSinceEpoch((r['ended_at'] as num).toInt()),
          durationSeconds: (r['duration_seconds'] as num).toInt(),
          pagesRead: (r['pages_read'] as num).toInt(),
          startPage: ((r['start_page'] as num?) ?? 0).toInt(),
          endPage: ((r['end_page'] as num?) ?? 0).toInt(),
        ),
    ];
  }

  @override
  Future<double?> averageSecondsPerPage({String? bookId}) async {
    final List<Map<String, Object?>> rows = await _db.query(
      'SELECT SUM(duration_seconds) AS s, SUM(pages_read) AS p FROM reading_logs '
      'WHERE pages_read > 0 ${bookId == null ? '' : 'AND book_id = ?'}',
      bookId == null ? null : <Object?>[bookId],
    );
    final num? s = rows.first['s'] as num?;
    final num? pages = rows.first['p'] as num?;
    if (s == null || pages == null || pages <= 0) {
      return null;
    }
    return (s / pages).clamp(5, 900).toDouble();
  }
}
