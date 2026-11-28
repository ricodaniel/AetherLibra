import 'package:aether_libra/features/library/domain/book_entity.dart';
import 'package:aether_libra/features/library/domain/collection_entity.dart';
import 'package:aether_libra/features/reader/domain/reader_entities.dart';
import 'package:flutter_test/flutter_test.dart';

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
}
