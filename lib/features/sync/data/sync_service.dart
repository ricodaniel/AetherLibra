import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:path/path.dart' as p;

import '../../../core/database/app_database.dart';
import '../../../core/di/app_environment.dart';
import '../../../core/errors/failures.dart';
import '../../../core/isolates/hash_worker.dart';
import '../../../core/utils/path_sanitizer.dart';
import '../../library/data/book_import_service.dart';
import '../../library/data/book_mapper.dart';
import '../../library/data/zip_container_loader.dart';
import '../../library/domain/book_entity.dart';
import '../../library/domain/library_repository.dart';
import '../../reader/data/sqlite_reader_repositories.dart';
import '../../reader/domain/reader_entities.dart';
import '../domain/conflict_resolver.dart';
import '../domain/sync_models.dart';

/// Lógica de sincronización independiente del transporte HTTP: construye
/// manifiestos, aplica deltas y registra archivos entrantes verificados.
final class SyncService {
  SyncService({
    required this._env,
    required this._library,
    required this._annotations,
    required this._importer,
    required this._loader,
  });

  final AppEnvironment _env;
  final LibraryRepository _library;
  final AnnotationRepository _annotations;
  final BookImportService _importer;
  final ZipContainerLoader _loader;

  /// Estado remoto pendiente de aplicar cuando llegue el archivo.
  final Map<String, SyncBookRecord> _pendingBooks = <String, SyncBookRecord>{};
  final Map<String, List<SyncAnnotationRecord>> _pendingAnnotations =
      <String, List<SyncAnnotationRecord>>{};

  String get deviceId => _env.deviceId;
  String get deviceName => _env.deviceName;
  String get platform => _env.platformName;

  Future<SyncManifest> buildManifest() async {
    final List<BookEntity> books = await _library.getBooks();
    final Map<String, String> hashById = <String, String>{for (final BookEntity b in books) b.id: b.fileHash};
    final List<AnnotationEntity> anns = await _annotations.getAll(includeDeleted: true);
    return SyncManifest(
      deviceId: _env.deviceId,
      deviceName: _env.deviceName,
      platform: _env.platformName,
      generatedAt: DateTime.now().millisecondsSinceEpoch,
      books: <SyncBookRecord>[for (final BookEntity b in books) toRecord(b)],
      annotations: <SyncAnnotationRecord>[
        for (final AnnotationEntity a in anns)
          if (hashById.containsKey(a.bookId))
            SyncAnnotationRecord(
              id: a.id,
              fileHash: hashById[a.bookId]!,
              kind: a.kind.id,
              pageNumber: a.pageNumber,
              selectedText: a.selectedText,
              noteContent: a.noteContent,
              colorHex: a.colorHex,
              isDeleted: a.isDeleted,
              createdAt: a.createdAt.millisecondsSinceEpoch,
              updatedAt: a.updatedAt.millisecondsSinceEpoch,
            ),
      ],
    );
  }

  static SyncBookRecord toRecord(BookEntity b) => SyncBookRecord(
        fileHash: b.fileHash,
        title: b.title,
        author: b.author,
        format: b.format.id,
        fileSize: b.fileSize,
        fileName: p.basename(b.archiveInternalPath ?? b.filePath),
        totalPages: b.totalPages,
        currentPage: b.currentPage,
        scrollOffsetY: b.scrollOffsetY,
        zoomLevel: b.zoomLevel,
        progressPercent: b.progressPercent,
        status: b.status.id,
        isFavorite: b.isFavorite,
        lastReadAt: b.lastReadAt?.millisecondsSinceEpoch,
        updatedAt: b.updatedAt.millisecondsSinceEpoch,
      );

  // ------------------------------------------------------------- En vivo

  /// Cambios sincronizables posteriores a la secuencia [sinceSeq] (contador
  /// SQLite del nodo; `-1` = todo). Devuelve el nuevo cursor y un manifiesto
  /// parcial. Consulta indexada: no recorre la biblioteca completa.
  Future<({int cursor, SyncManifest manifest})> changesSince(int sinceSeq) async {
    final AppDatabase db = _env.database;
    // El contador se lee ANTES de consultar: lo escrito después aparecerá en
    // la siguiente petición (SQLite serializa escrituras y lecturas).
    final List<Map<String, Object?>> counter = await db.query('SELECT value FROM sync_counter WHERE id = 1');
    int cursor = counter.isEmpty ? 0 : (counter.first['value'] as num).toInt();
    final List<Map<String, Object?>> bookRows =
        await db.query('SELECT * FROM books WHERE sync_seq > ? ORDER BY sync_seq', <Object?>[sinceSeq]);
    final List<Map<String, Object?>> annRows = await db.query(
      'SELECT a.*, b.file_hash AS book_hash FROM annotations a JOIN books b ON b.id = a.book_id '
      'WHERE a.sync_seq > ? ORDER BY a.sync_seq',
      <Object?>[sinceSeq],
    );
    for (final Map<String, Object?> r in <Map<String, Object?>>[...bookRows, ...annRows]) {
      cursor = math.max(cursor, ((r['sync_seq'] as num?) ?? 0).toInt());
    }
    return (
      cursor: cursor,
      manifest: SyncManifest(
        deviceId: _env.deviceId,
        deviceName: _env.deviceName,
        platform: _env.platformName,
        generatedAt: DateTime.now().millisecondsSinceEpoch,
        books: <SyncBookRecord>[for (final Map<String, Object?> r in bookRows) toRecord(BookMapper.fromRow(r))],
        annotations: <SyncAnnotationRecord>[
          for (final Map<String, Object?> r in annRows)
            _annotationRecord(SqliteAnnotationRepository.fromRow(r), r['book_hash'] as String),
        ],
      ),
    );
  }

  static SyncAnnotationRecord _annotationRecord(AnnotationEntity a, String fileHash) => SyncAnnotationRecord(
        id: a.id,
        fileHash: fileHash,
        kind: a.kind.id,
        pageNumber: a.pageNumber,
        selectedText: a.selectedText,
        noteContent: a.noteContent,
        colorHex: a.colorHex,
        isDeleted: a.isDeleted,
        createdAt: a.createdAt.millisecondsSinceEpoch,
        updatedAt: a.updatedAt.millisecondsSinceEpoch,
      );

  /// Espera (como máximo [max]) a que cambie el progreso, un favorito o una
  /// nota en la base de datos local. Base del long-poll en tiempo real.
  Future<void> waitForChange(Duration max) async {
    try {
      await _env.database.changes
          .firstWhere((Set<String> t) => t.contains(Tables.books) || t.contains(Tables.annotations))
          .timeout(max);
    } on TimeoutException {
      // Sin cambios en la ventana de espera.
    } on StateError {
      // Base de datos cerrada.
    }
  }

  /// Aplica un envío parcial en vivo. Devuelve los hashes de libros que este
  /// nodo aún no tiene (el emisor debe subirlos con una sincronización completa).
  Future<List<String>> applyPush(SyncManifest partial) async {
    final SyncDelta delta = await applyRemote(partial);
    return <String>[for (final SyncBookRecord r in delta.missingLocally) r.fileHash];
  }

  /// Aplica localmente lo que gana del manifiesto [remote].
  Future<SyncDelta> applyRemote(SyncManifest remote) async {
    final SyncManifest local = await buildManifest();
    final SyncDelta delta = ConflictResolver.diff(local: local, remote: remote);
    for (final SyncBookRecord r in delta.booksToApply) {
      await _applyBook(r);
    }
    for (final SyncBookRecord r in delta.missingLocally) {
      _pendingBooks[r.fileHash] = r;
    }
    await _applyAnnotations(delta.annotationsToApply);
    return delta;
  }

  /// Lado servidor de `POST /sync/reconcile`.
  Future<ReconcileResponse> reconcile(SyncManifest remote) async {
    final SyncDelta delta = await applyRemote(remote);
    final SyncManifest merged = await buildManifest();
    return ReconcileResponse(
      merged: merged,
      needsUpload: <String>[for (final SyncBookRecord r in delta.missingLocally) r.fileHash],
      available: delta.missingRemotely,
    );
  }

  Future<void> _applyBook(SyncBookRecord r) async {
    final BookEntity? local = await _library.getBookByHash(r.fileHash);
    if (local == null) {
      return;
    }
    await _library.upsertBook(local.copyWith(
      totalPages: r.totalPages > 0 ? r.totalPages : null,
      currentPage: r.currentPage,
      scrollOffsetY: r.scrollOffsetY,
      zoomLevel: r.zoomLevel,
      progressPercent: r.progressPercent,
      status: ReadingStatus.fromId(r.status),
      isFavorite: r.isFavorite,
      lastReadAt: r.lastReadAt == null ? null : DateTime.fromMillisecondsSinceEpoch(r.lastReadAt!),
      // Se adopta el reloj remoto para converger (no `now`).
      updatedAt: DateTime.fromMillisecondsSinceEpoch(r.updatedAt),
    ));
  }

  Future<void> _applyAnnotations(List<SyncAnnotationRecord> records) async {
    final Map<String, String?> idByHash = <String, String?>{};
    for (final SyncAnnotationRecord r in records) {
      final String? bookId = idByHash.containsKey(r.fileHash)
          ? idByHash[r.fileHash]
          : idByHash[r.fileHash] = (await _library.getBookByHash(r.fileHash))?.id;
      if (bookId == null) {
        _pendingAnnotations.putIfAbsent(r.fileHash, () => <SyncAnnotationRecord>[]).add(r);
        continue;
      }
      await _annotations.upsert(AnnotationEntity(
        id: r.id,
        bookId: bookId,
        pageNumber: r.pageNumber,
        kind: AnnotationKind.fromId(r.kind),
        selectedText: r.selectedText,
        noteContent: r.noteContent,
        colorHex: r.colorHex,
        isDeleted: r.isDeleted,
        createdAt: DateTime.fromMillisecondsSinceEpoch(r.createdAt),
        updatedAt: DateTime.fromMillisecondsSinceEpoch(r.updatedAt),
      ));
    }
  }

  /// Ruta del archivo a transmitir para [fileHash].
  Future<({String path, String fileName})> fileForHash(String fileHash) async {
    final BookEntity? b = await _library.getBookByHash(fileHash);
    if (b == null) {
      throw const SyncFailure('Libro no encontrado');
    }
    final String path = await _loader.resolveReadablePath(b);
    return (path: path, fileName: p.basename(b.archiveInternalPath ?? b.filePath));
  }

  Future<bool> hasBook(String fileHash) async => (await _library.getBookByHash(fileHash)) != null;

  /// Directorio temporal para transferencias entrantes.
  Future<String> incomingTempPath(String fileHash) async {
    final Directory dir = Directory(p.join(_env.libraryDir.path, '.incoming'));
    await dir.create(recursive: true);
    return PathSanitizer.safeJoin(dir.path, '$fileHash.part');
  }

  /// Verifica SHA-256, mueve a la biblioteca y registra el libro aplicando el
  /// estado remoto pendiente (progreso + anotaciones).
  Future<BookEntity> ingestVerifiedFile({
    required String tempPath,
    required String expectedHash,
    required String fileName,
    bool alreadyHashed = false,
  }) async {
    if (!alreadyHashed) {
      final String actual = await HashWorker.sha256OfFile(tempPath);
      if (actual != expectedHash) {
        await File(tempPath).delete();
        throw IntegrityFailure('Hash SHA-256 no coincide para $fileName');
      }
    }
    final String finalPath = PathSanitizer.uniquePath(_env.libraryDir.path, fileName);
    await File(tempPath).rename(finalPath);
    final SyncBookRecord? pending = _pendingBooks.remove(expectedHash);
    final BookEntity book =
        await _importer.registerVerifiedFile(finalPath, expectedHash, title: pending?.title);
    if (pending != null) {
      await _library.updateMetadata(book.id, author: pending.author.isEmpty ? null : pending.author);
      await _applyBook(pending);
    }
    final List<SyncAnnotationRecord>? anns = _pendingAnnotations.remove(expectedHash);
    if (anns != null) {
      await _applyAnnotations(anns);
    }
    return book;
  }
}
