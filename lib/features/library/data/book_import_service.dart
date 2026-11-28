import 'dart:async';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:uuid/uuid.dart';

import '../../../core/di/app_environment.dart';
import '../../../core/errors/error_handler.dart';
import '../../../core/errors/failures.dart';
import '../../../core/isolates/archive_worker.dart';
import '../../../core/isolates/hash_worker.dart';
import '../../../core/utils/path_sanitizer.dart';
import '../domain/book_entity.dart';
import '../domain/library_repository.dart';
import 'cover_service.dart';

/// Resultado agregado de una importación.
final class ImportReport {
  ImportReport();

  final List<BookEntity> added = <BookEntity>[];
  final List<String> duplicates = <String>[];
  final List<String> failed = <String>[];

  int get total => added.length + duplicates.length + failed.length;

  String get summary {
    final List<String> parts = <String>[
      if (added.isNotEmpty) '${added.length} importado${added.length == 1 ? '' : 's'}',
      if (duplicates.isNotEmpty) '${duplicates.length} ya existía${duplicates.length == 1 ? '' : 'n'}',
      if (failed.isNotEmpty) '${failed.length} con error',
    ];
    return parts.isEmpty ? 'Sin archivos compatibles' : parts.join(' · ');
  }
}

/// Importa archivos sueltos, carpetas y contenedores ZIP/CBZ deduplicando por
/// SHA-256 (calculado en isolate).
final class BookImportService {
  BookImportService(this._env, this._repo, this._covers);

  final AppEnvironment _env;
  final LibraryRepository _repo;
  final CoverService _covers;
  static const Uuid _uuid = Uuid();

  static const Set<String> supportedExtensions = <String>{
    '.pdf', '.epub', '.txt', '.md', '.markdown', '.cbz', '.zip', //
  };

  static bool isSupported(String path) => supportedExtensions.contains(p.extension(path).toLowerCase());

  Future<ImportReport> importPaths(
    List<String> paths, {
    void Function(int done, int total, String current)? onProgress,
  }) async {
    final List<String> files = <String>[];
    for (final String path in paths) {
      if (FileSystemEntity.isDirectorySync(path)) {
        await for (final FileSystemEntity e in Directory(path).list(recursive: true, followLinks: false)) {
          if (e is File && isSupported(e.path)) {
            files.add(e.path);
          }
        }
      } else if (isSupported(path)) {
        files.add(path);
      }
    }
    final ImportReport report = ImportReport();
    for (int i = 0; i < files.length; i++) {
      onProgress?.call(i, files.length, p.basename(files[i]));
      try {
        await _importOne(files[i], report);
      } on Object catch (e, st) {
        GlobalErrorHandler.instance.record(e, st);
        report.failed.add(p.basename(files[i]));
      }
    }
    onProgress?.call(files.length, files.length, '');
    return report;
  }

  /// Registra un archivo ya ubicado en la biblioteca (p. ej. recibido por
  /// AetherSync) con hash verificado.
  Future<BookEntity> registerVerifiedFile(String path, String fileHash, {String? title}) async {
    final BookEntity? existing = await _repo.getBookByHash(fileHash);
    if (existing != null) {
      return existing;
    }
    final BookFormat format = BookFormat.fromExtension(p.extension(path)) ?? BookFormat.pdf;
    final BookEntity book = _newBook(
      path: path,
      hash: fileHash,
      format: format,
      size: await File(path).length(),
      title: title ?? _titleFromName(path),
    );
    await _repo.upsertBook(book);
    _covers.schedule(book);
    return book;
  }

  Future<void> _importOne(String sourcePath, ImportReport report) async {
    final String ext = p.extension(sourcePath).toLowerCase();
    if (ext == '.zip') {
      await _importZip(sourcePath, report);
      return;
    }
    final BookFormat? format = BookFormat.fromExtension(ext);
    if (format == null) {
      throw UnsupportedFormatFailure('Formato no soportado: $ext');
    }
    final String hash = await HashWorker.sha256OfFile(sourcePath);
    final BookEntity? existing = await _repo.getBookByHash(hash);
    if (existing != null) {
      await _healPath(existing, sourcePath);
      report.duplicates.add(existing.title);
      return;
    }
    final String path = await _placeInLibrary(sourcePath);
    final BookEntity book = _newBook(
      path: path,
      hash: hash,
      format: format,
      size: await File(path).length(),
      title: _titleFromName(sourcePath),
    );
    await _repo.upsertBook(book);
    report.added.add(book);
    _covers.schedule(book);
  }

  Future<void> _importZip(String sourcePath, ImportReport report) async {
    final List<ArchiveEntryInfo> entries = await ArchiveWorker.listEntries(sourcePath);
    final List<ArchiveEntryInfo> docs = entries
        .where((ArchiveEntryInfo e) => ArchiveWorker.documentExtensions.contains(e.extension))
        .toList();
    final bool isComic = docs.isEmpty &&
        entries.any((ArchiveEntryInfo e) => ArchiveWorker.imageExtensions.contains(e.extension));
    if (isComic) {
      final String hash = await HashWorker.sha256OfFile(sourcePath);
      final BookEntity? existing = await _repo.getBookByHash(hash);
      if (existing != null) {
        report.duplicates.add(existing.title);
        return;
      }
      final String path = await _placeInLibrary(sourcePath);
      final BookEntity book = _newBook(
        path: path,
        hash: hash,
        format: BookFormat.cbz,
        size: await File(path).length(),
        title: _titleFromName(sourcePath),
      );
      await _repo.upsertBook(book);
      report.added.add(book);
      _covers.schedule(book);
      return;
    }
    if (docs.isEmpty) {
      throw const UnsupportedFormatFailure('El ZIP no contiene documentos compatibles');
    }
    final String container = await _placeInLibrary(sourcePath);
    for (final ArchiveEntryInfo entry in docs) {
      final BookFormat format = BookFormat.fromExtension(entry.extension)!;
      // Se extrae a un temporal para calcular el hash del documento interno.
      final String tmp = p.join(_env.cacheDir.path, 'import', '${_uuid.v4()}${entry.extension}');
      await ArchiveWorker.extractEntry(container, entry.name, tmp);
      try {
        final String hash = await HashWorker.sha256OfFile(tmp);
        final BookEntity? existing = await _repo.getBookByHash(hash);
        if (existing != null) {
          report.duplicates.add(existing.title);
          continue;
        }
        // Se conserva la extracción como caché para la primera apertura.
        final String cached = p.join(_env.extractionDir(hash).path, 'document${entry.extension}');
        await Directory(p.dirname(cached)).create(recursive: true);
        await File(tmp).rename(cached);
        final BookEntity book = BookEntity(
          id: _uuid.v4(),
          fileHash: hash,
          title: _titleFromName(entry.name),
          filePath: container,
          archiveInternalPath: entry.name,
          format: format,
          fileSize: entry.size,
          addedAt: DateTime.now(),
          updatedAt: DateTime.now(),
        );
        await _repo.upsertBook(book);
        report.added.add(book);
        _covers.schedule(book);
      } finally {
        if (File(tmp).existsSync()) {
          await File(tmp).delete();
        }
      }
    }
  }

  /// En Android el selector entrega copias efímeras: se copian a la
  /// biblioteca privada. En Windows se referencia el archivo original.
  Future<String> _placeInLibrary(String sourcePath) async {
    if (!Platform.isAndroid) {
      return sourcePath;
    }
    if (p.isWithin(_env.libraryDir.path, sourcePath)) {
      return sourcePath;
    }
    final String target = PathSanitizer.uniquePath(_env.libraryDir.path, p.basename(sourcePath));
    await File(sourcePath).copy(target);
    return target;
  }

  /// Si el archivo original se movió, se repara la ruta con la nueva ubicación.
  Future<void> _healPath(BookEntity existing, String newPath) async {
    if (existing.archiveInternalPath == null && !File(existing.filePath).existsSync()) {
      final String placed = await _placeInLibrary(newPath);
      await _repo.upsertBook(existing.copyWith(filePath: placed, updatedAt: DateTime.now()));
    }
  }

  BookEntity _newBook({
    required String path,
    required String hash,
    required BookFormat format,
    required int size,
    required String title,
  }) {
    final DateTime now = DateTime.now();
    return BookEntity(
      id: _uuid.v4(),
      fileHash: hash,
      title: title,
      filePath: path,
      format: format,
      fileSize: size,
      addedAt: now,
      updatedAt: now,
    );
  }

  static String _titleFromName(String path) {
    final String stem = p.basenameWithoutExtension(path.replaceAll('\\', '/'));
    final String spaced = stem.replaceAll(RegExp(r'[_]+'), ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
    return spaced.isEmpty ? 'Sin título' : spaced;
  }
}
