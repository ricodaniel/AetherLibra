import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:path/path.dart' as p;
import 'package:pdfrx/pdfrx.dart';

import '../../../core/di/app_environment.dart';
import '../../../core/errors/error_handler.dart';
import '../../../core/isolates/color_worker.dart';
import '../../../core/isolates/document_parser_worker.dart';
import '../domain/book_entity.dart';
import '../domain/library_repository.dart';
import 'book_title_service.dart';
import 'zip_container_loader.dart';

/// Genera portadas + color dominante + número de páginas en segundo plano, y
/// mantiene la caché de portadas en disco acotada (política LRU por mtime).
final class CoverService {
  CoverService(this._env, this._repo, this._loader, [this._titles]);

  final AppEnvironment _env;
  final LibraryRepository _repo;
  final ZipContainerLoader _loader;

  /// Mejora el título (metadatos PDF/EPUB/MD) tras analizar el documento.
  final BookTitleService? _titles;

  static const int coverWidth = 420;
  static const int maxCacheBytes = 160 * 1024 * 1024;

  final Set<String> _working = <String>{};
  Future<void> _queue = Future<void>.value();

  /// Encola la generación (serializada para no saturar CPU ni memoria).
  void schedule(BookEntity book) {
    if (_working.contains(book.id)) {
      return;
    }
    _working.add(book.id);
    _queue = _queue.then((_) => _generate(book)).whenComplete(() => _working.remove(book.id));
  }

  /// Marca el acceso a una portada (LRU).
  void touch(String? coverPath) {
    if (coverPath == null) {
      return;
    }
    try {
      File(coverPath).setLastModifiedSync(DateTime.now());
    } on Object {
      // Portada ausente: se regenerará bajo demanda.
    }
  }

  bool needsCover(BookEntity b) {
    if (b.totalPages == 0) {
      return true;
    }
    if (b.format == BookFormat.txt || b.format == BookFormat.md) {
      return false;
    }
    final String? cover = b.coverPath;
    return cover == null ? b.format != BookFormat.epub : !File(cover).existsSync();
  }

  Future<void> _generate(BookEntity book) async {
    try {
      switch (book.format) {
        case BookFormat.pdf:
          await _pdfCover(book);
        case BookFormat.cbz:
          await _comicCover(book);
        case BookFormat.epub:
        case BookFormat.txt:
        case BookFormat.md:
          await _textual(book);
      }
      final BookEntity? fresh = await _repo.getBook(book.id);
      if (fresh != null) {
        await _titles?.refine(fresh);
      }
    } on Object catch (e, st) {
      GlobalErrorHandler.instance.record(e, st);
    }
  }

  String _coverPath(BookEntity b, String ext) => p.join(_env.coversDir.path, '${b.fileHash}$ext');

  Future<void> _pdfCover(BookEntity book) async {
    final String path = await _loader.resolveReadablePath(book);
    final PdfDocument doc = await PdfDocument.openFile(path);
    try {
      final int pages = doc.pages.length;
      if (pages == 0) {
        return;
      }
      final PdfPage first = doc.pages.first;
      final double scale = coverWidth / first.width;
      final PdfImage? img = await first.render(
        fullWidth: coverWidth.toDouble(),
        fullHeight: first.height * scale,
        backgroundColor: 0xFFFFFFFF,
      );
      if (img == null) {
        return;
      }
      try {
        final ui.Image image = await img.createImage();
        final ByteData? png = await image.toByteData(format: ui.ImageByteFormat.png);
        final int accent = await ColorWorker.dominantColor(img.pixels, bgra: true);
        image.dispose();
        if (png == null) {
          return;
        }
        final String out = _coverPath(book, '.png');
        await File(out).writeAsBytes(png.buffer.asUint8List(), flush: true);
        await _repo.updateCover(book.id, coverPath: out, accentColor: accent);
        if (book.totalPages != pages) {
          await _repo.updateMetadata(book.id, totalPages: pages);
        }
      } finally {
        img.dispose();
      }
    } finally {
      await doc.dispose();
    }
  }

  Future<void> _comicCover(BookEntity book) async {
    final List<String> pages = await _loader.resolveComicPages(book);
    final String src = pages.first;
    final String out = _coverPath(book, p.extension(src));
    await File(src).copy(out);
    final int accent = await _accentFromFile(out);
    await _repo.updateCover(book.id, coverPath: out, accentColor: accent);
    if (book.totalPages != pages.length) {
      await _repo.updateMetadata(book.id, totalPages: pages.length);
    }
  }

  Future<void> _textual(BookEntity book) async {
    final String path = await _loader.resolveReadablePath(book);
    final ParsedDocument doc = await DocumentParserWorker.parse(
      path: path,
      format: book.format.id,
      cacheDir: _env.documentCacheDir(book.fileHash).path,
      fallbackTitle: book.title,
    );
    final bool betterTitle = doc.title.isNotEmpty && doc.title != book.title && book.format == BookFormat.epub;
    await _repo.updateMetadata(
      book.id,
      totalPages: doc.sections.length,
      title: betterTitle ? doc.title : null,
      author: doc.author.isNotEmpty && book.author.isEmpty ? doc.author : null,
    );
    final String? cover = doc.coverImagePath;
    if (cover != null && File(cover).existsSync()) {
      final String out = _coverPath(book, p.extension(cover));
      await File(cover).copy(out);
      final int accent = await _accentFromFile(out);
      await _repo.updateCover(book.id, coverPath: out, accentColor: accent);
    }
  }

  Future<int> _accentFromFile(String path) async {
    try {
      final Uint8List bytes = await File(path).readAsBytes();
      final ui.Codec codec = await ui.instantiateImageCodec(bytes, targetWidth: 32);
      final ui.FrameInfo frame = await codec.getNextFrame();
      final ByteData? raw = await frame.image.toByteData(format: ui.ImageByteFormat.rawRgba);
      frame.image.dispose();
      codec.dispose();
      if (raw == null) {
        return 0xFF005B63;
      }
      return await ColorWorker.dominantColor(raw.buffer.asUint8List());
    } on Object {
      return 0xFF005B63;
    }
  }

  /// Poda LRU de la caché de portadas (en isolate). Devuelve bytes liberados.
  Future<int> enforceCacheBudget({Set<String> keep = const <String>{}}) {
    final String dir = _env.coversDir.path;
    return Isolate.run<int>(() {
      final Directory d = Directory(dir);
      if (!d.existsSync()) {
        return 0;
      }
      final List<File> files = d.listSync().whereType<File>().toList()
        ..sort((File a, File b) => b.lastModifiedSync().compareTo(a.lastModifiedSync()));
      int total = 0;
      int freed = 0;
      for (final File f in files) {
        final int len = f.lengthSync();
        total += len;
        if (total > maxCacheBytes && !keep.contains(f.path)) {
          freed += len;
          f.deleteSync();
        }
      }
      return freed;
    }, debugName: 'cover-lru');
  }
}
