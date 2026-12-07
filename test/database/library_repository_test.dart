import 'package:aether_libra/features/library/domain/book_entity.dart';
import 'package:aether_libra/features/library/domain/collection_entity.dart';
import 'package:aether_libra/features/reader/domain/reader_entities.dart';
import 'dart:io';

import 'package:aether_libra/core/database/app_database.dart';
import 'package:aether_libra/core/database/migrations.dart';
import 'package:aether_libra/features/library/data/sqlite_library_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../helpers/test_env.dart';

BookEntity _book(String id, String hash, {String title = 'Libro'}) => BookEntity(
      id: id,
      fileHash: hash.padRight(64, '0'),
      title: title,
      filePath: '/tmp/$id.pdf',
      format: BookFormat.pdf,
      fileSize: 2203008,
      addedAt: DateTime(2026),
      updatedAt: DateTime(2026),
    );

void main() {
  late TestNode node;

  setUp(() async => node = await TestNode.create('db'));
  tearDown(() => node.dispose());

  test('esquema v1: inserta, lee y deduplica por file_hash', () async {
    await node.library.upsertBook(_book('a', 'aa', title: 'Uno'));
    await node.library.upsertBook(_book('b', 'aa', title: 'Uno (duplicado)'));
    final List<BookEntity> all = await node.library.getBooks();
    expect(all, hasLength(1));
    expect(all.single.id, 'a', reason: 'el UPSERT por hash conserva el id original');
    expect(all.single.title, 'Uno (duplicado)');
  });

  test('savePosition persiste coordenadas exactas y estado', () async {
    await node.library.upsertBook(_book('a', 'bb'));
    await node.progress.savePosition(
      'a',
      const ReadingPosition(page: 41, totalPages: 180, scrollOffsetY: 0.3375, zoomLevel: 1.625),
    );
    final BookEntity b = (await node.library.getBook('a'))!;
    expect(b.currentPage, 41);
    expect(b.totalPages, 180);
    expect(b.scrollOffsetY, closeTo(0.3375, 1e-9));
    expect(b.zoomLevel, closeTo(1.625, 1e-9));
    expect(b.status, ReadingStatus.reading);
    expect(b.progressPercent, closeTo((41 + 0.3375) / 180, 1e-9));
    expect(b.lastReadAt, isNotNull);

    await node.progress.savePosition('a', const ReadingPosition(page: 179, totalPages: 180, scrollOffsetY: 1));
    expect((await node.library.getBook('a'))!.status, ReadingStatus.finished);

    // Un libro terminado no retrocede a "leyendo" al reabrirlo.
    await node.progress.savePosition('a', const ReadingPosition(page: 3, totalPages: 180));
    expect((await node.library.getBook('a'))!.status, ReadingStatus.finished);
  });

  test('claves foráneas: borrar un libro elimina notas y registros en cascada', () async {
    await node.library.upsertBook(_book('a', 'cc'));
    await node.annotations.upsert(AnnotationEntity(
      id: 'n1',
      bookId: 'a',
      pageNumber: 2,
      kind: AnnotationKind.highlight,
      selectedText: 'hola',
      createdAt: DateTime(2026),
      updatedAt: DateTime(2026),
    ));
    await node.progress.addReadingLog(ReadingLogEntry(
      id: 'l1',
      bookId: 'a',
      startedAt: DateTime(2026),
      endedAt: DateTime(2026),
      durationSeconds: 120,
      pagesRead: 4,
      startPage: 0,
      endPage: 4,
    ));
    expect(await node.progress.averageSecondsPerPage(), 30);
    await node.library.deleteBook('a');
    expect(await node.annotations.getAll(includeDeleted: true), isEmpty);
    expect(await node.progress.getLogs(), isEmpty);
  });

  test('borrado lógico de anotaciones (lápidas para sync)', () async {
    await node.library.upsertBook(_book('a', 'dd'));
    await node.annotations.upsert(AnnotationEntity(
      id: 'n1',
      bookId: 'a',
      pageNumber: 0,
      kind: AnnotationKind.note,
      noteContent: 'x',
      createdAt: DateTime(2026),
      updatedAt: DateTime(2026),
    ));
    await node.annotations.softDelete('n1');
    expect(await node.annotations.getForBook('a'), isEmpty);
    final List<AnnotationEntity> all = await node.annotations.getForBook('a', includeDeleted: true);
    expect(all.single.isDeleted, isTrue);
  });

  test('colecciones con conteo y membresía', () async {
    await node.library.upsertBook(_book('a', 'ee'));
    await node.library.upsertBook(_book('b', 'ff'));
    final CollectionEntity c = await node.library.createCollection('Ensayo');
    await node.library.addToCollection('a', c.id);
    await node.library.addToCollection('a', c.id); // idempotente
    await node.library.addToCollection('b', c.id);
    expect(await node.library.bookIdsInCollection(c.id), <String>{'a', 'b'});
    final List<CollectionEntity> cols = await node.library.watchCollections().first;
    expect(cols.single.bookCount, 2);
  });

  test('watchBooks emite tras cada escritura', () async {
    final Stream<List<BookEntity>> stream = node.library.watchBooks();
    final Future<List<List<BookEntity>>> firstTwo = stream.take(2).toList();
    await Future<void>.delayed(const Duration(milliseconds: 20));
    await node.library.upsertBook(_book('a', '11'));
    final List<List<BookEntity>> emissions = await firstTwo;
    expect(emissions.first, isEmpty);
    expect(emissions.last, hasLength(1));
  });

  test('migración v1 → v2 conserva datos y activa la secuencia de cambios', () async {
    final Directory dir = await Directory.systemTemp.createTemp('aether_mig_');
    final String path = p.join(dir.path, 'old.db');
    // Base de datos tal como la dejó la versión 1.0–1.1.
    final Database v1 = await databaseFactoryFfi.openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: 1,
        onCreate: (Database db, int v) => AppMigrations.migrate(db, from: 0, to: 1),
      ),
    );
    await v1.insert('books', <String, Object?>{
      'id': 'old',
      'file_hash': 'f' * 64,
      'title': 'Libro antiguo',
      'file_path': '/x.pdf',
      'format': 'pdf',
      'current_page': 7,
      'added_at': 1,
      'updated_at': 1,
    });
    await v1.close();

    final AppDatabase db = await AppDatabase.open(factory: databaseFactoryFfi, path: path);
    try {
      final SqliteLibraryRepository repo = SqliteLibraryRepository(db);
      final BookEntity old = (await repo.getBook('old'))!;
      expect(old.currentPage, 7, reason: 'los datos existentes se conservan');
      final List<Map<String, Object?>> before = await db.query('SELECT value FROM sync_counter');
      await repo.setFavorite('old', favorite: true);
      final List<Map<String, Object?>> row = await db.query('SELECT sync_seq FROM books WHERE id = ?', <Object?>['old']);
      expect((row.single['sync_seq'] as num).toInt(), greaterThan((before.single['value'] as num).toInt()));
    } finally {
      await db.close();
      await dir.delete(recursive: true);
    }
  });

  test('índice de clave primaria dañado: se repara al abrir y las escrituras por id vuelven a funcionar', () async {
    final Directory dir = await Directory.systemTemp.createTemp('aether_idx_');
    final String path = p.join(dir.path, 'roto.db');
    try {
      // 1) Base de datos normal con tres libros.
      final AppDatabase first = await AppDatabase.open(factory: databaseFactoryFfi, path: path);
      final SqliteLibraryRepository r1 = SqliteLibraryRepository(first);
      for (final String id in <String>['a', 'b', 'c']) {
        await r1.upsertBook(_book(id, id * 2, title: 'Título $id'));
      }
      // 2) Mismo daño que en el PC del usuario: el índice de `books.id` apunta
      //    a un árbol vacío ("row N missing from index sqlite_autoindex_books_1").
      await first.raw.execute('CREATE TABLE _vacia (k TEXT PRIMARY KEY)');
      Future<int> rootOf(String index) async => (await first.raw
              .rawQuery('SELECT rootpage FROM sqlite_master WHERE name = ?', <Object?>[index]))
          .single['rootpage']! as int;
      final int emptyRoot = await rootOf('sqlite_autoindex__vacia_1');
      final int booksRoot = await rootOf('sqlite_autoindex_books_1');
      // Se intercambian los árboles: ninguna página queda huérfana ni compartida,
      // solo los índices dejan de corresponder a sus tablas.
      await first.raw.execute('PRAGMA writable_schema = ON');
      await first.raw.rawUpdate(
          "UPDATE sqlite_master SET rootpage = ? WHERE name = 'sqlite_autoindex_books_1'", <Object?>[emptyRoot]);
      await first.raw.rawUpdate(
          "UPDATE sqlite_master SET rootpage = ? WHERE name = 'sqlite_autoindex__vacia_1'", <Object?>[booksRoot]);
      await first.raw.execute('PRAGMA writable_schema = OFF');
      await first.close();

      // Sin reparar, buscar por id no encuentra nada aunque la fila existe.
      final Database broken = await databaseFactoryFfi.openDatabase(path);
      expect(await broken.rawQuery("SELECT 1 FROM books WHERE id = 'a'"), isEmpty, reason: 'el daño está reproducido');
      expect(await broken.rawQuery('PRAGMA integrity_check'), isNot(<Map<String, Object?>>[<String, Object?>{'integrity_check': 'ok'}]));
      await broken.close();

      // 3) AppDatabase.open repara y todo vuelve a funcionar.
      final AppDatabase db = await AppDatabase.open(factory: databaseFactoryFfi, path: path);
      try {
        expect(await db.query('PRAGMA integrity_check'), <Map<String, Object?>>[<String, Object?>{'integrity_check': 'ok'}]);
        final SqliteLibraryRepository repo = SqliteLibraryRepository(db);
        await repo.updateMetadata('a', title: 'Las 48 leyes del poder');
        expect((await repo.getBook('a'))?.title, 'Las 48 leyes del poder');
        expect(await repo.getBooks(), hasLength(3), reason: 'no se pierden datos');
      } finally {
        await db.close();
      }
    } finally {
      await dir.delete(recursive: true);
    }
  });
}
