/// Convierte nombres de archivo y metadatos en **sólo el nombre del libro**:
/// sin autor, webs de descarga, códigos, fechas, extensiones, "(2)" ni
/// paréntesis de edición. Lógica pura (sin E/S).
abstract final class TitleCleaner {
  /// Prefijos/sufijos de webs de descarga y palabras de relleno habituales.
  static const Set<String> _noise = <String>{
    'pdlibros', 'pdf', 'ebook', 'ebooks', 'epub', 'mobi', 'azw3', 'www', 'com', 'org', 'net', 'es', //
    'freelibros', 'lectulandia', 'zlibrary', 'zlib', 'dokumen', 'pub', 'pdfdrive', 'scribd',
    'descargar', 'gratis', 'librosgratis', 'elejandria', 'espaebook', 'epublibre', 'annas',
    'libgen', 'bookzz', 'booksc', 'docer', 'idoc', 'vdocuments', 'pdfcoffee', 'studocu', 'infolibros',
    'copia', 'copy', 'final', 'definitivo',
  };

  static final RegExp _separators = RegExp(r'[\s_\-.+~]+');
  static final RegExp _longNumber = RegExp(r'^\d{6,}$');
  static final RegExp _hexHash = RegExp(r'^[0-9a-f]{6,}$');
  static final RegExp _duplicateSuffix = RegExp(r'\s*\(\d+\)$');
  static final RegExp _brackets = RegExp(r'\s*[\(\[\{][^\)\]\}]*[\)\]\}]');
  static final RegExp _titleAuthorSplit = RegExp(r'\s+[-–—]\s+');

  /// Títulos de metadatos que en realidad son un capítulo o una sección.
  static final RegExp _sectionTitle = RegExp(
    r'^(cap[ií]tulo|chapter|parte|part|tema|lecci[oó]n|unidad|secci[oó]n|introducci[oó]n|pr[oó]logo|'
    r'pr[eé]facio|[ií]ndice|contents?|contenido|portada|cubierta|p[aá]gina|page)\b',
    caseSensitive: false,
  );

  /// Título por defecto que asignaban las versiones anteriores al importar:
  /// sirve para reconocer títulos "sin tocar" que se pueden mejorar.
  static String legacyTitle(String fileName) {
    final String stem = _stem(fileName);
    final String spaced = stem.replaceAll(RegExp(r'[_]+'), ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
    return spaced.isEmpty ? 'Sin título' : spaced;
  }

  /// `pdlibros-48leyesdelpoder-240410142145-3bbbcbea.pdf` → `48 leyes del poder`
  /// `After - Anna Todd (2).pdf` → `After`
  /// `orgullo-y-prejuicio-jane-austen.pdf` + autor `Jane Austen` → `Orgullo y prejuicio`
  static String fromFileName(String fileName, {String? knownAuthor}) {
    String stem = _stem(fileName).replaceAll(_duplicateSuffix, '');
    final String noBrackets = stem.replaceAll(_brackets, ' ').trim();
    if (noBrackets.isNotEmpty) {
      stem = noBrackets;
    }
    // "Título - Autor": el autor va aparte, no en el nombre del libro.
    final ({String title, String? author}) split = _splitTitleAuthor(stem);
    // Cada tramo separado por " - " se limpia aparte y se conserva el guion
    // (subtítulos); el autor se busca en el nombre completo.
    final List<List<String>> segments = <List<String>>[
      for (final String seg in split.title.split(_titleAuthorSplit)) _meaningfulTokens(seg),
    ]..removeWhere((List<String> s) => s.isEmpty);
    if (segments.length == 1) {
      _removeAuthor(segments.first, knownAuthor ?? split.author);
    } else if (segments.isNotEmpty) {
      _removeAuthor(segments.last, knownAuthor ?? split.author, allowAll: true);
      segments.removeWhere((List<String> s) => s.isEmpty);
    }
    String title = segments.map((List<String> s) => _splitGlued(s.join(' '))).join(' - ');
    title = title.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (title.isEmpty) {
      return legacyTitle(fileName);
    }
    return _sentenceCase(title);
  }

  /// Título que generaba la versión 1.1.2 a partir del nombre de archivo
  /// (para reconocerlo como automático y poder mejorarlo).
  static String previousFromFileName(String fileName) {
    String title = _meaningfulTokens(_stem(fileName).replaceAll(_duplicateSuffix, '')).join(' ');
    title = title.replaceAllMapped(RegExp(r'(\d)([a-zA-ZáéíóúñÁÉÍÓÚÑ]{3,})'), (Match m) => '${m[1]} ${m[2]}');
    title = title.replaceAll(RegExp(r'\s+'), ' ').trim();
    return title.isEmpty ? legacyTitle(fileName) : _sentenceCase(title);
  }

  /// Autor deducible del nombre de archivo (`Título - Nombre Apellido`).
  static String? authorFromFileName(String fileName) {
    final String stem = _stem(fileName).replaceAll(_duplicateSuffix, '').replaceAll(_brackets, ' ').trim();
    return _splitTitleAuthor(stem).author;
  }

  /// Valida un título procedente de metadatos (descarta valores genéricos)
  /// y le quita el autor y los añadidos de edición.
  static String? fromMetadata(String? raw, {required String fileName, String? author}) {
    if (raw == null) {
      return null;
    }
    String t = raw.replaceAll(RegExp(r'[\x00-\x1F]'), ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
    // "Microsoft Word - informe.docx" → "informe"
    t = t.replaceFirst(RegExp(r'^Microsoft (Word|PowerPoint|Excel)\s*-\s*', caseSensitive: false), '');
    t = t.replaceFirst(RegExp(r'\.(docx?|pptx?|xlsx?|odt|rtf|pdf|indd|txt|epub)$', caseSensitive: false), '');
    // "(Spanish Edition)", "[z-lib.org]"…
    final String noBrackets = t.replaceAll(_brackets, ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
    if (noBrackets.length >= 2) {
      t = noBrackets;
    }
    if (author != null && author.trim().isNotEmpty) {
      t = _stripAuthorPhrase(t, author.trim());
    }
    final String lower = t.toLowerCase();
    const Set<String> generic = <String>{
      'untitled', 'sin título', 'sin titulo', 'title', 'titulo', 'título', 'document', 'documento', //
      'unknown', 'desconocido', 'microsoft word', 'pdf', 'book', 'libro', 'portada', 'cover',
    };
    if (t.length < 2 || generic.contains(lower) || isSectionTitle(t)) {
      return null;
    }
    // Rechaza metadatos que son a su vez un nombre de archivo o un código.
    if (lower == _stem(fileName).toLowerCase() ||
        _longNumber.hasMatch(t) ||
        RegExp(r'^[0-9a-f-]{12,}$').hasMatch(lower) ||
        RegExp(r'^[\w-]+\.(pdf|docx?|indd)$', caseSensitive: false).hasMatch(t)) {
      return null;
    }
    if (t.length > 160) {
      t = t.substring(0, 160).trim();
    }
    // Títulos en MAYÚSCULAS (habitual en metadatos) → formato frase.
    return t == t.toUpperCase() && t.contains(RegExp('[A-ZÁÉÍÓÚÑ]')) ? _sentenceCase(t) : t;
  }

  /// "Capítulo 1", "Chapter IV", "Índice"… no son el nombre de un libro.
  static bool isSectionTitle(String title) => _sectionTitle.hasMatch(title.trim());

  static String? authorFromMetadata(String? raw) {
    if (raw == null) {
      return null;
    }
    String a = raw.replaceAll(RegExp(r'[\x00-\x1F]'), ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
    // "Robert Greene -21a ed.- ISBN 978-950-08-3768-2" → "Robert Greene"
    a = a
        .replaceAll(RegExp(r'\bISBN[\s:‐-]*[\dXx‐-]{9,}', caseSensitive: false), ' ')
        .replaceAll(RegExp(r'-?\s*\b\d+\s*[ªºa]?\s*ed(\.|ici[oó]n)?\s*-?', caseSensitive: false), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .replaceAll(RegExp(r'^[\s,;:\-–—]+|[\s,;:\-–—]+$'), '')
        .trim();
    const Set<String> generic = <String>{'unknown', 'desconocido', 'admin', 'administrator', 'user', 'usuario', 'author'};
    if (a.length < 2 || a.length > 120 || generic.contains(a.toLowerCase())) {
      return null;
    }
    return a == a.toUpperCase() ? _titleCaseWords(a) : a;
  }

  // ------------------------------------------------------------- Internos

  static ({String title, String? author}) _splitTitleAuthor(String stem) {
    final List<String> parts = stem.split(_titleAuthorSplit);
    if (parts.length < 2) {
      return (title: stem, author: null);
    }
    final String last = parts.last.trim();
    final String first = parts.first.trim();
    if (_looksLikePersonName(last)) {
      return (title: parts.sublist(0, parts.length - 1).join(' - '), author: last);
    }
    // "Autor - Título" sólo con nombres completos (3+ palabras): "Harry
    // Potter - La piedra filosofal" no debe perder "Harry Potter".
    if (_looksLikePersonName(first) && first.split(RegExp(r'\s+')).length >= 3) {
      return (title: parts.sublist(1).join(' - '), author: first);
    }
    return (title: stem, author: null);
  }

  /// "Anna Todd", "Gabriel García Márquez", "J. K. Rowling".
  static bool _looksLikePersonName(String s) {
    final List<String> words = s.split(RegExp(r'\s+')).where((String w) => w.isNotEmpty).toList();
    if (words.length < 2 || words.length > 5) {
      return false;
    }
    const Set<String> particles = <String>{'de', 'del', 'la', 'van', 'von', 'y', 'da', 'di'};
    return words.every((String w) =>
        particles.contains(w) || RegExp(r"^[A-ZÁÉÍÓÚÑÜ][a-záéíóúñü'’]*\.?$").hasMatch(w));
  }

  static List<String> _meaningfulTokens(String stem) {
    // Las webs suelen añadir el dominio: "titulo.www.ejemplo.com".
    final String s = stem.replaceAll(RegExp(r'(www\.)?[a-z0-9-]+\.(com|org|net|es)\b', caseSensitive: false), ' ');
    final List<String> kept = <String>[];
    for (final String raw in s.split(_separators)) {
      final String token = raw.trim();
      if (token.isEmpty) {
        continue;
      }
      final String lower = token.toLowerCase();
      if (_noise.contains(lower) || _longNumber.hasMatch(token)) {
        continue;
      }
      // Códigos/hash (p. ej. "3bbbcbea"): sólo hex y con dígitos y letras.
      if (_hexHash.hasMatch(lower) && lower.contains(RegExp(r'\d')) && lower.contains(RegExp('[a-f]'))) {
        continue;
      }
      kept.add(token);
    }
    return kept;
  }

  /// Quita el autor si aparece al final o al principio del nombre.
  static void _removeAuthor(List<String> tokens, String? author, {bool allowAll = false}) {
    if (author == null) {
      return;
    }
    final List<String> a = author.split(RegExp(r'[\s.]+')).where((String w) => w.isNotEmpty).map(_fold).toList();
    if (a.isEmpty || a.length > tokens.length || (!allowAll && a.length == tokens.length)) {
      return;
    }
    bool matchesAt(int start) {
      for (int i = 0; i < a.length; i++) {
        if (_fold(tokens[start + i]) != a[i]) {
          return false;
        }
      }
      return true;
    }

    if (matchesAt(tokens.length - a.length)) {
      tokens.removeRange(tokens.length - a.length, tokens.length);
    } else if (matchesAt(0)) {
      tokens.removeRange(0, a.length);
    }
  }

  /// "Orgullo y prejuicio, de Jane Austen" → "Orgullo y prejuicio".
  static String _stripAuthorPhrase(String title, String author) {
    final String escaped = RegExp.escape(author);
    final String out = title
        .replaceFirst(RegExp(r'\s*[,:\-–—|/]?\s*(de|por|by)?\s*' + escaped + r'\s*$', caseSensitive: false), '')
        .replaceFirst(RegExp(r'^' + escaped + r'\s*[,:\-–—|/]\s*', caseSensitive: false), '')
        .trim();
    return out.length >= 2 ? out : title;
  }

  /// Separa palabras pegadas típicas de las webs de descarga:
  /// "48leyesdelpoder" → "48 leyes del poder".
  static String _splitGlued(String title) {
    // Frontera número/letra: "48leyes" → "48 leyes".
    String t = title.replaceAllMapped(RegExp(r'(\d)([a-zA-ZáéíóúñÁÉÍÓÚÑ]{3,})'), (Match m) => '${m[1]} ${m[2]}');
    // Sólo en palabras largas en minúsculas (no existen así en el idioma).
    t = t.split(' ').map((String w) {
      if (w.length < 12 || w != w.toLowerCase()) {
        return w;
      }
      return w.replaceAllMapped(
        RegExp(r'^([a-záéíóúñ]{4,})(del|de|y)([a-záéíóúñ]{4,})$'),
        (Match m) => '${m[1]} ${m[2]} ${m[3]}',
      );
    }).join(' ');
    return t;
  }

  static String _fold(String s) {
    const String from = 'áéíóúüñàèìòù';
    const String to = 'aeiouunaeiou';
    final StringBuffer b = StringBuffer();
    for (final int c in s.toLowerCase().runes) {
      final String ch = String.fromCharCode(c);
      final int i = from.indexOf(ch);
      b.write(i < 0 ? ch : to[i]);
    }
    return b.toString();
  }

  static String _stem(String fileName) {
    final String base = fileName.replaceAll('\\', '/').split('/').last;
    final int dot = base.lastIndexOf('.');
    return dot > 0 ? base.substring(0, dot) : base;
  }

  static String _sentenceCase(String s) {
    final bool allLower = s == s.toLowerCase();
    final bool allUpper = s == s.toUpperCase();
    final String base = allUpper ? s.toLowerCase() : s;
    if (!allLower && !allUpper) {
      return s;
    }
    final int i = base.indexOf(RegExp(r'[a-zA-ZáéíóúñÁÉÍÓÚÑ]'));
    if (i < 0) {
      return base;
    }
    return '${base.substring(0, i)}${base[i].toUpperCase()}${base.substring(i + 1)}';
  }

  static String _titleCaseWords(String s) => s
      .toLowerCase()
      .split(' ')
      .map((String w) => w.isEmpty ? w : '${w[0].toUpperCase()}${w.substring(1)}')
      .join(' ');
}
