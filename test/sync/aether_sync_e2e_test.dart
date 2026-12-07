import 'dart:convert';
import 'dart:io';

import 'package:aether_libra/core/constants/network_constants.dart';
import 'package:aether_libra/core/isolates/hash_worker.dart';
import 'package:aether_libra/features/library/data/book_import_service.dart';
import 'package:aether_libra/features/library/domain/book_entity.dart';
import 'package:aether_libra/features/reader/domain/reader_entities.dart';
import 'package:aether_libra/features/sync/data/aether_http_server.dart';
import 'package:aether_libra/features/sync/data/aether_sync_client.dart';
import 'package:aether_libra/features/sync/data/live_sync_engine.dart';
import 'package:aether_libra/features/sync/data/qr_pairing_service.dart';
import 'package:aether_libra/features/sync/domain/sync_models.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/test_env.dart';

void main() {
  late TestNode pc;
  late TestNode phone;
  late AetherHttpServer server;
  late int port;
  const String token = 'K7Q2M9XA';

  setUp(() async {
    pc = await TestNode.create('pc');
    phone = await TestNode.create('phone');
    // Puerto efímero para no colisionar con una instancia real en 8765.
    final ServerSocket probe = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    port = probe.port;
    await probe.close();
    server = AetherHttpServer(service: pc.sync, token: token, port: port);
    await server.start();
  });

  tearDown(() async {
    await server.dispose();
    await pc.dispose();
    await phone.dispose();
  });

  Future<HttpClientResponse> raw(String method, String path, {String? tok, List<int>? body, Map<String, String>? headers}) async {
    final HttpClient c = HttpClient();
    final HttpClientRequest req = await c.openUrl(method, Uri.parse('http://127.0.0.1:$port${NetworkConstants.apiPrefix}$path'));
    if (tok != null) {
      req.headers.set(NetworkConstants.tokenHeader, tok);
    }
    headers?.forEach(req.headers.set);
    if (body != null) {
      req.contentLength = body.length;
      req.add(body);
    }
    final HttpClientResponse res = await req.close();
    c.close();
    return res;
  }

  test('health es público y no expone datos sensibles', () async {
    final HttpClientResponse res = await raw('GET', '/health');
    expect(res.statusCode, 200);
    final Map<String, Object?> j = jsonDecode(await utf8.decodeStream(res)) as Map<String, Object?>;
    expect(j['device_name'], 'Nodo pc');
    expect(j['protocol'], NetworkConstants.protocolVersion);
    expect(j.containsKey('books'), isFalse);
  });

  test('sin token o con token incorrecto → 401', () async {
    expect((await raw('GET', '/manifest')).statusCode, 401);
    expect((await raw('GET', '/manifest', tok: 'AAAAAAAA')).statusCode, 401);
    expect((await raw('GET', '/manifest', tok: 'k7q2-m9xa')).statusCode, 200, reason: 'el código se normaliza');
  });

  test('Path Traversal y hashes inválidos se rechazan', () async {
    expect((await raw('GET', '/books/..%2F..%2Fwindows%2Fwin.ini/stream', tok: token)).statusCode, anyOf(403, 404));
    expect((await raw('GET', '/books/abc/stream', tok: token)).statusCode, 403);
    final HttpClientResponse up = await raw('POST', '/books/upload', tok: token, body: utf8.encode('x'), headers: <String, String>{
      NetworkConstants.fileHashHeader: '../../etc/passwd',
      NetworkConstants.fileNameHeader: '..\\..\\evil.exe',
    });
    expect(up.statusCode, 403);
  });

  test('subida con hash que no coincide → 422 y no se registra', () async {
    final List<int> data = utf8.encode('contenido real');
    final HttpClientResponse res = await raw('POST', '/books/upload', tok: token, body: data, headers: <String, String>{
      NetworkConstants.fileHashHeader: 'a' * 64,
      NetworkConstants.fileNameHeader: Uri.encodeComponent('../../malo.txt'),
    });
    expect(res.statusCode, 422);
    expect(await pc.library.getBooks(), isEmpty);
  });

  test('sincronización bidireccional completa: progreso, notas y archivos', () async {
    // PC: libro A con progreso avanzado. Móvil: libro B con una nota.
    final String aPath = await pc.writeExternal('Libro A.txt', 'Capítulo uno.\n\n${'Texto del libro A. ' * 400}');
    final String bPath = await phone.writeExternal('Libro B.md', '# Libro B\n\nPárrafo de B.\n\n## Parte 2\n\nMás texto.');
    final ImportReport ra = await pc.importer.importPaths(<String>[aPath]);
    final ImportReport rb = await phone.importer.importPaths(<String>[bPath]);
    expect(ra.added, hasLength(1));
    expect(rb.added, hasLength(1));
    final BookEntity bookA = ra.added.single;
    final BookEntity bookB = rb.added.single;

    await pc.progress.savePosition(bookA.id, const ReadingPosition(page: 2, totalPages: 3, scrollOffsetY: 0.5, zoomLevel: 1.2));
    final DateTime t = DateTime.now();
    await phone.annotations.upsert(AnnotationEntity(
      id: 'nota-1',
      bookId: bookB.id,
      pageNumber: 1,
      kind: AnnotationKind.note,
      selectedText: 'Más texto.',
      noteContent: 'Idea clave',
      createdAt: t,
      updatedAt: t,
    ));

    final SyncResult result = await AetherSyncClient(phone.sync).synchronize(
      PairingInfo(host: '127.0.0.1', port: port, token: token),
    );
    expect(result.errors, isEmpty);
    expect(result.downloaded, 1);
    expect(result.uploaded, 1);

    // El móvil recibe A con hash verificado y el progreso exacto del PC.
    final BookEntity? aOnPhone = await phone.library.getBookByHash(bookA.fileHash);
    expect(aOnPhone, isNotNull);
    expect(await HashWorker.sha256OfFile(aOnPhone!.filePath), bookA.fileHash);
    expect(aOnPhone.currentPage, 2);
    expect(aOnPhone.scrollOffsetY, closeTo(0.5, 1e-9));
    expect(aOnPhone.zoomLevel, closeTo(1.2, 1e-9));

    // El PC recibe B y su nota.
    final BookEntity? bOnPc = await pc.library.getBookByHash(bookB.fileHash);
    expect(bOnPc, isNotNull);
    final List<AnnotationEntity> notes = await pc.annotations.getForBook(bOnPc!.id);
    expect(notes.single.noteContent, 'Idea clave');

    // Segunda pasada: idempotente.
    final SyncResult again = await AetherSyncClient(phone.sync).synchronize(
      PairingInfo(host: '127.0.0.1', port: port, token: token),
    );
    expect(again.downloaded + again.uploaded + again.booksUpdated, 0);
  });

  test('QR: ida y vuelta del payload y rechazo de hosts públicos', () {
    const PairingInfo info = PairingInfo(host: '192.168.1.20', port: 8765, token: token, name: 'PC Estudio');
    final PairingInfo? back = PairingInfo.tryParse(info.toPayload());
    expect(back?.host, '192.168.1.20');
    expect(back?.token, token);
    expect(back?.name, 'PC Estudio');
    expect(PairingInfo.tryParse('aether://pair?h=8.8.8.8&p=8765&t=X'), isNull);
    expect(PairingInfo.tryParse('https://evil.com'), isNull);
    expect(QrPairingService.normalizeToken('k7q2-m9xa'), token);
  });

  group('Tiempo real', () {
    Future<(BookEntity, BookEntity)> pairWithSharedBook() async {
      final String path = await pc.writeExternal('Compartido.txt', 'Texto compartido. ' * 300);
      final BookEntity onPc = (await pc.importer.importPaths(<String>[path])).added.single;
      await AetherSyncClient(phone.sync).synchronize(PairingInfo(host: '127.0.0.1', port: port, token: token));
      final BookEntity onPhone = (await phone.library.getBookByHash(onPc.fileHash))!;
      return (onPc, onPhone);
    }

    Future<T> eventually<T>(Future<T> Function() probe, bool Function(T) ok, {int ms = 8000}) async {
      final Stopwatch sw = Stopwatch()..start();
      T v = await probe();
      while (!ok(v) && sw.elapsedMilliseconds < ms) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
        v = await probe();
      }
      return v;
    }

    test('el long-poll responde en cuanto el PC cambia (sin esperar el timeout)', () async {
      final (BookEntity onPc, BookEntity _) = await pairWithSharedBook();
      final AetherSyncClient client = AetherSyncClient(phone.sync);
      final PairingInfo info = PairingInfo(host: '127.0.0.1', port: port, token: token);
      final int since = (await client.pullChanges(info, since: -1, waitSeconds: 0)).cursor;
      final Stopwatch sw = Stopwatch()..start();
      final Future<({int cursor, SyncManifest manifest})> pending =
          client.pullChanges(info, since: since, waitSeconds: 20);
      await Future<void>.delayed(const Duration(milliseconds: 400));
      await pc.progress.savePosition(onPc.id, const ReadingPosition(page: 1, totalPages: 3, scrollOffsetY: 0.25));
      final ({int cursor, SyncManifest manifest}) r = await pending;
      expect(sw.elapsed.inSeconds, lessThan(5), reason: 'debe despertar con el cambio, no a los 20 s');
      expect(r.cursor, greaterThan(since));
      expect(r.manifest.books, hasLength(1), reason: 'sólo lo que cambió, no la biblioteca entera');
      expect(r.manifest.books.map((SyncBookRecord b) => b.fileHash), contains(onPc.fileHash));
    });

    test('sin cambios nuevos, el long-poll espera (no hay bucle de reenvíos)', () async {
      await pairWithSharedBook();
      final AetherSyncClient client = AetherSyncClient(phone.sync);
      final PairingInfo info = PairingInfo(host: '127.0.0.1', port: port, token: token);
      final int cursor = (await client.pullChanges(info, since: -1, waitSeconds: 0)).cursor;
      final Stopwatch sw = Stopwatch()..start();
      final ({int cursor, SyncManifest manifest}) r = await client.pullChanges(info, since: cursor, waitSeconds: 2);
      expect(sw.elapsedMilliseconds, greaterThanOrEqualTo(1900), reason: 'debe esperar, no responder en bucle');
      expect(r.manifest.books, isEmpty);
      expect(r.manifest.annotations, isEmpty);
    });

    test('LiveSyncEngine propaga progreso en ambos sentidos automáticamente', () async {
      final (BookEntity onPc, BookEntity onPhone) = await pairWithSharedBook();
      final LiveSyncEngine engine = LiveSyncEngine(
        service: phone.sync,
        client: AetherSyncClient(phone.sync),
        settings: phone.env.settings,
        dbChanges: phone.env.database.changes,
        pushDebounce: const Duration(milliseconds: 150),
        waitSeconds: 5,
      );
      await engine.start(PairingInfo(host: '127.0.0.1', port: port, token: token, name: 'PC'));
      try {
        // Celular → PC
        await Future<void>.delayed(const Duration(milliseconds: 50));
        await phone.progress.savePosition(onPhone.id, const ReadingPosition(page: 2, totalPages: 3, scrollOffsetY: 0.4));
        final BookEntity pcView = await eventually(
          () async => (await pc.library.getBookByHash(onPc.fileHash))!,
          (BookEntity b) => b.currentPage == 2,
        );
        expect(pcView.currentPage, 2);
        expect(pcView.scrollOffsetY, closeTo(0.4, 1e-9));

        // PC → celular
        await Future<void>.delayed(const Duration(milliseconds: 20));
        await pc.progress.savePosition(onPc.id, const ReadingPosition(page: 0, totalPages: 3, scrollOffsetY: 0.9));
        final BookEntity phoneView = await eventually(
          () async => (await phone.library.getBookByHash(onPc.fileHash))!,
          (BookEntity b) => b.currentPage == 0 && b.scrollOffsetY > 0.8,
        );
        expect(phoneView.scrollOffsetY, closeTo(0.9, 1e-9));
        expect(engine.current.status, LiveStatus.live);

        // Sin ecos: lo recibido del PC no vuelve al PC como un cambio nuevo.
        final int pcSeq = (await pc.sync.changesSince(-1)).cursor;
        await Future<void>.delayed(const Duration(milliseconds: 1500));
        expect((await pc.sync.changesSince(pcSeq)).manifest.books, isEmpty);
      } finally {
        await engine.dispose();
      }
    });

    test('LiveSyncEngine sincroniza subrayados (página y color) y sus borrados en ambos sentidos', () async {
      final (BookEntity onPc, BookEntity onPhone) = await pairWithSharedBook();
      final LiveSyncEngine engine = LiveSyncEngine(
        service: phone.sync,
        client: AetherSyncClient(phone.sync),
        settings: phone.env.settings,
        dbChanges: phone.env.database.changes,
        pushDebounce: const Duration(milliseconds: 150),
        waitSeconds: 5,
      );
      await engine.start(PairingInfo(host: '127.0.0.1', port: port, token: token, name: 'PC'));
      try {
        // Subrayado hecho en el celular → aparece en el PC.
        await Future<void>.delayed(const Duration(milliseconds: 50));
        final DateTime t1 = DateTime.now();
        await phone.annotations.upsert(AnnotationEntity(
          id: 'hl-phone',
          bookId: onPhone.id,
          pageNumber: 1,
          kind: AnnotationKind.highlight,
          selectedText: 'Texto compartido.',
          colorHex: '#5BE3B0',
          createdAt: t1,
          updatedAt: t1,
        ));
        final List<AnnotationEntity> onPcAnns = await eventually(
          () => pc.annotations.getForBook(onPc.id),
          (List<AnnotationEntity> l) => l.any((AnnotationEntity a) => a.id == 'hl-phone'),
        );
        final AnnotationEntity got = onPcAnns.singleWhere((AnnotationEntity a) => a.id == 'hl-phone');
        expect(got.pageNumber, 1);
        expect(got.colorHex, '#5BE3B0');
        expect(got.kind, AnnotationKind.highlight);
        expect(got.selectedText, 'Texto compartido.');

        // Subrayado hecho en el PC → aparece en el celular.
        final DateTime t2 = DateTime.now();
        await pc.annotations.upsert(AnnotationEntity(
          id: 'hl-pc',
          bookId: onPc.id,
          pageNumber: 2,
          kind: AnnotationKind.highlight,
          selectedText: 'compartido',
          colorHex: '#FF8FA3',
          createdAt: t2,
          updatedAt: t2,
        ));
        final List<AnnotationEntity> onPhoneAnns = await eventually(
          () => phone.annotations.getForBook(onPhone.id),
          (List<AnnotationEntity> l) => l.any((AnnotationEntity a) => a.id == 'hl-pc'),
        );
        expect(onPhoneAnns.singleWhere((AnnotationEntity a) => a.id == 'hl-pc').pageNumber, 2);

        // Borrar en el celular también lo borra en el PC (no "resucita").
        await Future<void>.delayed(const Duration(milliseconds: 20));
        await phone.annotations.softDelete('hl-pc');
        final List<AnnotationEntity> afterDelete = await eventually(
          () => pc.annotations.getForBook(onPc.id),
          (List<AnnotationEntity> l) => l.every((AnnotationEntity a) => a.id != 'hl-pc'),
        );
        expect(afterDelete.map((AnnotationEntity a) => a.id), isNot(contains('hl-pc')));
        expect(afterDelete.map((AnnotationEntity a) => a.id), contains('hl-phone'));
      } finally {
        await engine.dispose();
      }
    });
  });
}
