import 'package:path/path.dart' as p;

import '../../../core/database/settings_store.dart';
import '../../../core/di/app_environment.dart';
import '../../../core/errors/error_handler.dart';
import '../../../core/isolates/document_parser_worker.dart';
import '../domain/book_entity.dart';
import '../domain/library_repository.dart';
import '../domain/title_cleaner.dart';
import 'pdf_metadata_reader.dart';
import 'zip_container_loader.dart';

/// Mejora títulos y autores derivados del nombre del archivo.
///
/// Sólo actúa sobre títulos "automáticos" (los que asigna la importación),
/// nunca sobre uno editado por el usuario.
final class BookTitleService {
  BookTitleService(this._env, this._repo, this._loader);

  final AppEnvironment _env;
  final LibraryRepository _repo;
  final ZipContainerLoader _loader;

  /// v4: sólo el nombre del libro (sin autor, códigos ni "Capítulo 1") y el
  /// autor sin edición ni ISBN aunque el título ya estuviera limpio. La v2 se
  /// marcaba como hecha aunque un índice dañado impedía guardar; con la
  /// reparación al abrir la base de datos se vuelve a ejecutar una vez.
  static const String _doneKey = 'titles_refined_v4';

  String _fileName(BookEntity b) => p.basename(b.archiveInternalPath ?? b.filePath);

  /// ¿El título actual lo puso la app automáticamente (importación o una
  /// versión anterior de esta limpieza)? Nunca se toca uno editado a mano.
  bool isAutomatic(BookEntity b) {
    final String name = _fileName(b);
    // Al recibir un duplicado se guarda como "Libro (2).pdf", pero el título
    // se generó del nombre original.
    final String original = name.replaceFirst(RegExp(r'\s*\(\d+\)(?=\.[^.]+$)'), '');
    return b.title == TitleCleaner.legacyTitle(name) ||
        b.title == TitleCleaner.legacyTitle(original) ||
        b.title == TitleCleaner.previousFromFileName(name) ||
        b.title == TitleCleaner.fromFileName(name) ||
        b.title == TitleCleaner.fromFileName(name, knownAuthor: b.author.isEmpty ? null : b.author) ||
        TitleCleaner.isSectionTitle(b.title);
  }

  /// Autor guardado con restos de los metadatos ("-21a ed.- ISBN …"): devuelve
  /// la versión limpia, o null si no hay nada que limpiar.
  static String? cleanedStoredAuthor(String stored) {
    if (stored.isEmpty) {
      return null;
    }
    final String? clean = TitleCleaner.authorFromMetadata(stored);
    return clean == null || clean.isEmpty || clean == stored ? null : clean;
  }

  /// Busca el nombre limpio de [b] y lo guarda si procede.
  Future<void> refine(BookEntity b) async {
    if (!isAutomatic(b)) {
      // El título ya es bueno (o lo editó el usuario), pero el autor puede
      // venir sucio de los metadatos de una versión anterior.
      final String? clean = cleanedStoredAuthor(b.author);
      if (clean != null) {
        await _repo.updateMetadata(b.id, author: clean);
      }
      return;
    }
    final String name = _fileName(b);
    String? metaTitle;
    String? author;
    try {
      switch (b.format) {
        case BookFormat.pdf:
          final PdfInfo info = await PdfMetadataReader.read(await _loader.resolveReadablePath(b));
          author = TitleCleaner.authorFromMetadata(info.author);
          metaTitle = info.title;
        case BookFormat.epub:
        case BookFormat.md:
          final ParsedDocument doc = await DocumentParserWorker.parse(
            path: await _loader.resolveReadablePath(b),
            format: b.format.id,
            cacheDir: _env.documentCacheDir(b.fileHash).path,
            fallbackTitle: '',
          );
          author = TitleCleaner.authorFromMetadata(doc.author);
          metaTitle = doc.title;
        case BookFormat.txt:
        case BookFormat.cbz:
          break;
      }
    } on Object catch (e, st) {
      GlobalErrorHandler.instance.record(e, st);
    }
    author ??= TitleCleaner.authorFromFileName(name);
    if (author == null && b.author.isNotEmpty) {
      author = b.author;
    }
    final String title = TitleCleaner.fromMetadata(metaTitle, fileName: name, author: author) ??
        TitleCleaner.fromFileName(name, knownAuthor: author);
    final bool newTitle = title != b.title;
    final String? newAuthor = b.author.isEmpty ? author : cleanedStoredAuthor(b.author);
    if (newTitle || newAuthor != null) {
      await _repo.updateMetadata(b.id, title: newTitle ? title : null, author: newAuthor);
    }
  }

  /// Pasada única sobre la biblioteca existente (libros importados con
  /// versiones anteriores). Se ejecuta en segundo plano, de uno en uno.
  Future<void> refreshLibraryOnce(SettingsStore settings) async {
    if (await settings.get(_doneKey) == '1') {
      return;
    }
    for (final BookEntity b in await _repo.getBooks()) {
      await refine(b);
    }
    await settings.set(_doneKey, '1');
  }
}
