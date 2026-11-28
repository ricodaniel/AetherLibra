import 'dart:io';

import 'package:path/path.dart' as p;

import '../../../core/di/app_environment.dart';
import '../../../core/errors/failures.dart';
import '../../../core/isolates/archive_worker.dart';
import '../domain/book_entity.dart';

/// Resuelve la ruta legible de un libro: directa, extraída de un ZIP o, para
/// CBZ, la lista de páginas extraídas a la caché.
final class ZipContainerLoader {
  ZipContainerLoader(this._env);

  final AppEnvironment _env;
  final Map<String, Future<String>> _inflight = <String, Future<String>>{};

  /// Ruta de un archivo legible por los motores (PDF/EPUB/TXT/MD).
  Future<String> resolveReadablePath(BookEntity book) async {
    final String? inner = book.archiveInternalPath;
    if (inner == null || book.format == BookFormat.cbz) {
      if (!File(book.filePath).existsSync()) {
        throw DocumentFailure('El archivo ya no existe: ${book.filePath}');
      }
      return book.filePath;
    }
    final String ext = p.extension(inner).toLowerCase();
    final String target = p.join(_env.extractionDir(book.fileHash).path, 'document$ext');
    if (File(target).existsSync()) {
      return target;
    }
    return _inflight.putIfAbsent(book.fileHash, () async {
      try {
        if (!File(book.filePath).existsSync()) {
          throw DocumentFailure('El contenedor ya no existe: ${book.filePath}');
        }
        return await ArchiveWorker.extractEntry(book.filePath, inner, target);
      } finally {
        _inflight.remove(book.fileHash)?.ignore();
      }
    });
  }

  /// Páginas de un cómic CBZ, extraídas una única vez.
  Future<List<String>> resolveComicPages(BookEntity book) async {
    if (!File(book.filePath).existsSync()) {
      throw DocumentFailure('El archivo ya no existe: ${book.filePath}');
    }
    final String dir = p.join(_env.extractionDir(book.fileHash).path, 'pages');
    final List<String> pages = await ArchiveWorker.extractComicPages(book.filePath, dir);
    if (pages.isEmpty) {
      throw const DocumentFailure('El contenedor no tiene imágenes legibles');
    }
    return pages;
  }

  /// Libera la caché de extracción de un libro.
  Future<void> evict(String fileHash) async {
    final Directory d = _env.extractionDir(fileHash);
    if (d.existsSync()) {
      await d.delete(recursive: true);
    }
  }
}
