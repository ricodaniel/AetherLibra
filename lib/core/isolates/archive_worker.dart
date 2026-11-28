import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:archive/archive_io.dart';
import 'package:path/path.dart' as p;

import '../utils/path_sanitizer.dart';

/// Metadatos de una entrada de un contenedor ZIP/CBZ.
final class ArchiveEntryInfo {
  const ArchiveEntryInfo(this.name, this.size);

  final String name;
  final int size;

  String get extension => p.extension(name).toLowerCase();
}

/// Descompresión de contenedores `.zip` / `.cbz` en isolates dedicados.
abstract final class ArchiveWorker {
  static const Set<String> imageExtensions = <String>{
    '.jpg', '.jpeg', '.png', '.webp', '.gif', '.bmp', //
  };

  static const Set<String> documentExtensions = <String>{
    '.pdf', '.epub', '.txt', '.md', '.markdown', //
  };

  /// Lista las entradas (sólo archivos, sin rutas hostiles ni metadatos macOS).
  static Future<List<ArchiveEntryInfo>> listEntries(String zipPath) {
    return Isolate.run<List<ArchiveEntryInfo>>(() {
      final InputFileStream input = InputFileStream(zipPath);
      try {
        final Archive archive = ZipDecoder().decodeStream(input);
        return <ArchiveEntryInfo>[
          for (final ArchiveFile f in archive.files)
            if (f.isFile &&
                PathSanitizer.isSafeArchiveEntry(f.name) &&
                !f.name.startsWith('__MACOSX/') &&
                !p.basename(f.name).startsWith('.'))
              ArchiveEntryInfo(f.name, f.size),
        ];
      } finally {
        input.closeSync();
      }
    }, debugName: 'zip-list');
  }

  /// Extrae una entrada concreta a [destPath] (escritura por streaming).
  static Future<String> extractEntry(String zipPath, String entryName, String destPath) {
    return Isolate.run<String>(() {
      if (!PathSanitizer.isSafeArchiveEntry(entryName)) {
        throw ArgumentError('Entrada de archivo no segura: $entryName');
      }
      final InputFileStream input = InputFileStream(zipPath);
      try {
        final Archive archive = ZipDecoder().decodeStream(input);
        final ArchiveFile? file = archive.findFile(entryName);
        if (file == null) {
          throw StateError('No existe "$entryName" en el contenedor');
        }
        Directory(p.dirname(destPath)).createSync(recursive: true);
        final String tmp = '$destPath.part';
        final OutputFileStream out = OutputFileStream(tmp);
        file.writeContent(out);
        out.closeSync();
        File(tmp).renameSync(destPath);
        return destPath;
      } finally {
        input.closeSync();
      }
    }, debugName: 'zip-extract');
  }

  /// Lee una entrada como bytes (para imágenes pequeñas / XML).
  static Future<Uint8List> readEntryBytes(String zipPath, String entryName) {
    return Isolate.run<Uint8List>(() {
      final InputFileStream input = InputFileStream(zipPath);
      try {
        final Archive archive = ZipDecoder().decodeStream(input);
        final ArchiveFile? file = archive.findFile(entryName);
        if (file == null) {
          throw StateError('No existe "$entryName" en el contenedor');
        }
        return Uint8List.fromList(file.content);
      } finally {
        input.closeSync();
      }
    }, debugName: 'zip-read');
  }

  /// Extrae todas las imágenes de un CBZ, ordenadas de forma natural, en
  /// [destDir]. Devuelve las rutas resultantes (reutiliza las ya extraídas).
  static Future<List<String>> extractComicPages(String zipPath, String destDir) {
    return Isolate.run<List<String>>(() {
      final InputFileStream input = InputFileStream(zipPath);
      try {
        final Archive archive = ZipDecoder().decodeStream(input);
        final List<ArchiveFile> pages = archive.files
            .where((ArchiveFile f) =>
                f.isFile &&
                PathSanitizer.isSafeArchiveEntry(f.name) &&
                !f.name.startsWith('__MACOSX/') &&
                imageExtensions.contains(p.extension(f.name).toLowerCase()))
            .toList()
          ..sort((ArchiveFile a, ArchiveFile b) => naturalCompare(a.name, b.name));
        Directory(destDir).createSync(recursive: true);
        final List<String> out = <String>[];
        for (int i = 0; i < pages.length; i++) {
          final String ext = p.extension(pages[i].name).toLowerCase();
          final String target = p.join(destDir, '${(i + 1).toString().padLeft(5, '0')}$ext');
          if (!File(target).existsSync()) {
            final OutputFileStream os = OutputFileStream('$target.part');
            pages[i].writeContent(os);
            os.closeSync();
            File('$target.part').renameSync(target);
          }
          out.add(target);
        }
        return out;
      } finally {
        input.closeSync();
      }
    }, debugName: 'cbz-extract');
  }

  /// Comparación natural: "p2.jpg" < "p10.jpg".
  static int naturalCompare(String a, String b) {
    final RegExp chunk = RegExp(r'(\d+|\D+)');
    final List<String> ca = chunk.allMatches(a.toLowerCase()).map((Match m) => m[0]!).toList();
    final List<String> cb = chunk.allMatches(b.toLowerCase()).map((Match m) => m[0]!).toList();
    for (int i = 0; i < ca.length && i < cb.length; i++) {
      final int? na = int.tryParse(ca[i]);
      final int? nb = int.tryParse(cb[i]);
      final int cmp = (na != null && nb != null) ? na.compareTo(nb) : ca[i].compareTo(cb[i]);
      if (cmp != 0) {
        return cmp;
      }
    }
    return ca.length.compareTo(cb.length);
  }
}
