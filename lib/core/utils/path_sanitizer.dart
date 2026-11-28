import 'dart:io';

import 'package:path/path.dart' as p;

import '../errors/failures.dart';

/// Utilidades defensivas contra Path Traversal y nombres de archivo hostiles.
abstract final class PathSanitizer {
  static final RegExp _sha256 = RegExp(r'^[a-f0-9]{64}$');
  static final RegExp _illegal = RegExp(r'[<>:"/\\|?*\x00-\x1F]');
  static const Set<String> _reserved = <String>{
    'con', 'prn', 'aux', 'nul', //
    'com1', 'com2', 'com3', 'com4', 'com5', 'com6', 'com7', 'com8', 'com9',
    'lpt1', 'lpt2', 'lpt3', 'lpt4', 'lpt5', 'lpt6', 'lpt7', 'lpt8', 'lpt9',
  };

  static bool isSha256(String value) => _sha256.hasMatch(value);

  /// Reduce un nombre recibido por red a un único segmento seguro.
  static String sanitizeFileName(String raw, {String fallback = 'archivo'}) {
    String name = p.basename(raw.replaceAll('\\', '/'));
    name = name.replaceAll(_illegal, '_').trim();
    while (name.startsWith('.')) {
      name = name.substring(1);
    }
    name = name.replaceAll(RegExp(r'[. ]+$'), '');
    if (name.isEmpty) {
      name = fallback;
    }
    final String stem = p.basenameWithoutExtension(name).toLowerCase();
    if (_reserved.contains(stem)) {
      name = '_$name';
    }
    if (name.length > 180) {
      final String ext = p.extension(name);
      name = '${name.substring(0, 180 - ext.length)}$ext';
    }
    return name;
  }

  /// Une [relative] a [root] garantizando que el resultado no escape de root.
  static String safeJoin(String root, String relative) {
    final String normalizedRoot = p.normalize(p.absolute(root));
    final String candidate = p.normalize(p.join(normalizedRoot, relative));
    if (!p.isWithin(normalizedRoot, candidate)) {
      throw SecurityFailure('Ruta fuera del directorio permitido: $relative');
    }
    return candidate;
  }

  /// Ruta de destino única dentro de [dir] (añade sufijos " (2)", " (3)"...).
  static String uniquePath(String dir, String fileName) {
    final String safe = sanitizeFileName(fileName);
    String candidate = safeJoin(dir, safe);
    int i = 2;
    while (File(candidate).existsSync()) {
      final String stem = p.basenameWithoutExtension(safe);
      final String ext = p.extension(safe);
      candidate = safeJoin(dir, '$stem ($i)$ext');
      i++;
    }
    return candidate;
  }

  /// Valida una ruta interna de un ZIP (sin rutas absolutas ni `..`).
  static bool isSafeArchiveEntry(String entry) {
    final String n = entry.replaceAll('\\', '/');
    if (n.startsWith('/') || RegExp(r'^[a-zA-Z]:').hasMatch(n)) {
      return false;
    }
    return !n.split('/').contains('..');
  }
}
