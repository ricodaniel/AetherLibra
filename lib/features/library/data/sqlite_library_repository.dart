import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:uuid/uuid.dart';

import '../../../core/database/app_database.dart';
import '../domain/book_entity.dart';
import '../domain/collection_entity.dart';
import '../domain/library_repository.dart';
import 'book_mapper.dart';

final class SqliteLibraryRepository implements LibraryRepository {
  SqliteLibraryRepository(this._db);

  final AppDatabase _db;
  static const Uuid _uuid = Uuid();

  int _now() => DateTime.now().millisecondsSinceEpoch;

  @override
  Stream<List<BookEntity>> watchBooks() => _db.watch(<String>{Tables.books}, getBooks);

  @override
  Future<List<BookEntity>> getBooks() async {
    final List<Map<String, Object?>> rows = await _db.query(
        'SELECT * FROM books ORDER BY COALESCE(last_read_at, added_at) DESC');
    return rows.map(BookMapper.fromRow).toList(growable: false);
  }

  @override
  Future<BookEntity?> getBook(String id) async {
    final List<Map<String, Object?>> rows =
        await _db.query('SELECT * FROM books WHERE id = ?', <Object?>[id]);
    return rows.isEmpty ? null : BookMapper.fromRow(rows.first);
  }

  @override
  Future<BookEntity?> getBookByHash(String fileHash) async {
    final List<Map<String, Object?>> rows =
        await _db.query('SELECT * FROM books WHERE file_hash = ?', <Object?>[fileHash]);
    return rows.isEmpty ? null : BookMapper.fromRow(rows.first);
  }

  /// UPDATE-then-INSERT portable (UPSERT nativo exige SQLite ≥ 3.24, ausente
  /// en Android 7–10). Nunca usa REPLACE para no disparar borrados en cascada.
  @override
  Future<void> upsertBook(BookEntity book) {
    return _db.write(<String>{Tables.books}, (Transaction txn) async {
      final Map<String, Object?> row = BookMapper.toRow(book);
      final int updated = await txn.update(
        Tables.books,
        Map<String, Object?>.of(row)..remove('id'),
        where: 'id = ? OR file_hash = ?',
        whereArgs: <Object?>[book.id, book.fileHash],
      );
      if (updated == 0) {
        await txn.insert(Tables.books, row, conflictAlgorithm: ConflictAlgorithm.abort);
      }
    });
  }

  @override
  Future<void> deleteBook(String id) {
    return _db.write(<String>{Tables.books, Tables.annotations, Tables.bookCollections, Tables.readingLogs},
        (Transaction txn) async {
      await txn.delete(Tables.books, where: 'id = ?', whereArgs: <Object?>[id]);
    });
  }

  @override
  Future<void> setFavorite(String id, {required bool favorite}) {
    return _db.write(<String>{Tables.books}, (Transaction txn) async {
      await txn.update(
        Tables.books,
        <String, Object?>{'is_favorite': favorite ? 1 : 0, 'updated_at': _now()},
        where: 'id = ?',
        whereArgs: <Object?>[id],
      );
    });
  }

  @override
  Future<void> setStatus(String id, ReadingStatus status) {
    return _db.write(<String>{Tables.books}, (Transaction txn) async {
      final Map<String, Object?> values = <String, Object?>{'status': status.id, 'updated_at': _now()};
      if (status == ReadingStatus.finished) {
        values['progress_percent'] = 1.0;
      } else if (status == ReadingStatus.unread) {
        values
          ..['progress_percent'] = 0.0
          ..['current_page'] = 0
          ..['scroll_offset_y'] = 0.0;
      }
      await txn.update(Tables.books, values, where: 'id = ?', whereArgs: <Object?>[id]);
    });
  }

  @override
  Future<void> updateCover(String id, {required String coverPath, int? accentColor}) {
    return _db.write(<String>{Tables.books}, (Transaction txn) async {
      await txn.update(
        Tables.books,
        <String, Object?>{'cover_path': coverPath, 'accent_color': ?accentColor},
        where: 'id = ?',
        whereArgs: <Object?>[id],
      );
    });
  }

  @override
  Future<void> updateMetadata(String id, {String? title, String? author, int? totalPages}) {
    final Map<String, Object?> values = <String, Object?>{
      'title': ?title,
      'author': ?author,
      'total_pages': ?totalPages,
    };
    if (values.isEmpty) {
      return Future<void>.value();
    }
    return _db.write(<String>{Tables.books}, (Transaction txn) async {
      await txn.update(Tables.books, values, where: 'id = ?', whereArgs: <Object?>[id]);
    });
  }

  // ------------------------------------------------------------ Colecciones

  @override
  Stream<List<CollectionEntity>> watchCollections() =>
      _db.watch(<String>{Tables.collections, Tables.bookCollections}, _getCollections);

  Future<List<CollectionEntity>> _getCollections() async {
    final List<Map<String, Object?>> rows = await _db.query('''
      SELECT c.*, COUNT(bc.book_id) AS book_count
      FROM collections c LEFT JOIN book_collections bc ON bc.collection_id = c.id
      GROUP BY c.id ORDER BY c.name COLLATE NOCASE''');
    return <CollectionEntity>[
      for (final Map<String, Object?> r in rows)
        CollectionEntity(
          id: r['id'] as String,
          name: r['name'] as String,
          colorHex: r['color_hex'] as String,
          createdAt: DateTime.fromMillisecondsSinceEpoch((r['created_at'] as num).toInt()),
          bookCount: ((r['book_count'] as num?) ?? 0).toInt(),
        ),
    ];
  }

  @override
  Future<CollectionEntity> createCollection(String name, {String colorHex = '#26C6DA'}) async {
    final CollectionEntity c = CollectionEntity(
      id: _uuid.v4(),
      name: name.trim(),
      colorHex: colorHex,
      createdAt: DateTime.now(),
    );
    await _db.write(<String>{Tables.collections}, (Transaction txn) async {
      await txn.insert(Tables.collections, <String, Object?>{
        'id': c.id,
        'name': c.name,
        'color_hex': c.colorHex,
        'created_at': c.createdAt.millisecondsSinceEpoch,
        'updated_at': c.createdAt.millisecondsSinceEpoch,
      });
    });
    return c;
  }

  @override
  Future<void> deleteCollection(String id) {
    return _db.write(<String>{Tables.collections, Tables.bookCollections}, (Transaction txn) async {
      await txn.delete(Tables.collections, where: 'id = ?', whereArgs: <Object?>[id]);
    });
  }

  @override
  Future<void> addToCollection(String bookId, String collectionId) {
    return _db.write(<String>{Tables.bookCollections}, (Transaction txn) async {
      await txn.insert(
        Tables.bookCollections,
        <String, Object?>{'book_id': bookId, 'collection_id': collectionId, 'added_at': _now()},
        conflictAlgorithm: ConflictAlgorithm.ignore,
      );
    });
  }

  @override
  Future<void> removeFromCollection(String bookId, String collectionId) {
    return _db.write(<String>{Tables.bookCollections}, (Transaction txn) async {
      await txn.delete(
        Tables.bookCollections,
        where: 'book_id = ? AND collection_id = ?',
        whereArgs: <Object?>[bookId, collectionId],
      );
    });
  }

  @override
  Future<Set<String>> bookIdsInCollection(String collectionId) async {
    final List<Map<String, Object?>> rows = await _db.query(
        'SELECT book_id FROM book_collections WHERE collection_id = ?', <Object?>[collectionId]);
    return <String>{for (final Map<String, Object?> r in rows) r['book_id'] as String};
  }
}
