import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:archive/archive_io.dart';
import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;
import 'package:path/path.dart' as p;
import 'package:xml/xml.dart';

import '../utils/path_sanitizer.dart';

enum ParsedBlockType { heading, paragraph, quote, code, listItem, image, rule }

/// Bloque de contenido reflowable.
final class ParsedBlock {
  const ParsedBlock(this.type, {this.text = '', this.level = 0, this.imagePath});

  factory ParsedBlock.fromJson(Map<String, Object?> j) => ParsedBlock(
        ParsedBlockType.values[(j['t'] as num).toInt()],
        text: (j['x'] as String?) ?? '',
        level: ((j['l'] as num?) ?? 0).toInt(),
        imagePath: j['i'] as String?,
      );

  final ParsedBlockType type;
  final String text;
  final int level;
  final String? imagePath;

  Map<String, Object?> toJson() => <String, Object?>{
        't': type.index,
        if (text.isNotEmpty) 'x': text,
        if (level != 0) 'l': level,
        if (imagePath != null) 'i': imagePath,
      };
}

/// Sección (capítulo EPUB / bloque TXT / apartado MD). Equivale a una "página".
final class ParsedSection {
  const ParsedSection(this.title, this.blocks);

  factory ParsedSection.fromJson(Map<String, Object?> j) => ParsedSection(
        j['title'] as String,
        <ParsedBlock>[
          for (final Object? b in j['blocks'] as List<Object?>)
            ParsedBlock.fromJson(b as Map<String, Object?>),
        ],
      );

  final String title;
  final List<ParsedBlock> blocks;

  String get plainText => blocks
      .where((ParsedBlock b) => b.text.isNotEmpty)
      .map((ParsedBlock b) => b.text)
      .join('\n\n');

  Map<String, Object?> toJson() => <String, Object?>{
        'title': title,
        'blocks': <Object?>[for (final ParsedBlock b in blocks) b.toJson()],
      };
}

final class ParsedDocument {
  const ParsedDocument({
    required this.title,
    required this.author,
    required this.sections,
    this.coverImagePath,
  });

  factory ParsedDocument.fromJson(Map<String, Object?> j) => ParsedDocument(
        title: j['title'] as String,
        author: j['author'] as String,
        coverImagePath: j['cover'] as String?,
        sections: <ParsedSection>[
          for (final Object? s in j['sections'] as List<Object?>)
            ParsedSection.fromJson(s as Map<String, Object?>),
        ],
      );

  final String title;
  final String author;
  final String? coverImagePath;
  final List<ParsedSection> sections;

  Map<String, Object?> toJson() => <String, Object?>{
        'v': DocumentParserWorker.cacheVersion,
        'title': title,
        'author': author,
        'cover': coverImagePath,
        'sections': <Object?>[for (final ParsedSection s in sections) s.toJson()],
      };
}

/// Resultado de búsqueda de texto completo.
final class TextSearchHit {
  const TextSearchHit(this.sectionIndex, this.snippet);

  final int sectionIndex;
  final String snippet;
}

/// Parser/indexador de documentos textuales ejecutado en isolates.
abstract final class DocumentParserWorker {
  static const int cacheVersion = 3;
  static const int _txtSectionChars = 6000;

  /// Parsea [path] y cachea el resultado JSON en [cacheDir]. [format] es
  /// `epub`, `txt` o `md`.
  static Future<ParsedDocument> parse({
    required String path,
    required String format,
    required String cacheDir,
    String fallbackTitle = '',
  }) {
    return Isolate.run<ParsedDocument>(() {
      final File cache = File(p.join(cacheDir, 'document.json'));
      if (cache.existsSync()) {
        try {
          final Map<String, Object?> j =
              jsonDecode(cache.readAsStringSync()) as Map<String, Object?>;
          if ((j['v'] as num?)?.toInt() == cacheVersion) {
            return ParsedDocument.fromJson(j);
          }
        } on Object {
          // Caché corrupta: se regenera.
        }
      }
      Directory(cacheDir).createSync(recursive: true);
      final ParsedDocument doc = switch (format) {
        'epub' => _parseEpub(path, cacheDir, fallbackTitle),
        'md' => _parseMarkdown(_readText(path), fallbackTitle),
        _ => _parsePlainText(_readText(path), fallbackTitle),
      };
      cache.writeAsStringSync(jsonEncode(doc.toJson()));
      return doc;
    }, debugName: 'document-parse');
  }

  /// Búsqueda de texto completo sobre las secciones (en isolate).
  static Future<List<TextSearchHit>> search(List<String> sectionTexts, String query,
      {int limit = 200}) {
    return Isolate.run<List<TextSearchHit>>(() {
      final String q = query.toLowerCase().trim();
      final List<TextSearchHit> hits = <TextSearchHit>[];
      if (q.isEmpty) {
        return hits;
      }
      for (int i = 0; i < sectionTexts.length && hits.length < limit; i++) {
        final String lower = sectionTexts[i].toLowerCase();
        int from = 0;
        while (hits.length < limit) {
          final int idx = lower.indexOf(q, from);
          if (idx < 0) {
            break;
          }
          final int s = (idx - 60).clamp(0, lower.length);
          final int e = (idx + q.length + 60).clamp(0, lower.length);
          hits.add(TextSearchHit(i, sectionTexts[i].substring(s, e).replaceAll('\n', ' ')));
          from = idx + q.length;
        }
      }
      return hits;
    }, debugName: 'text-search');
  }

  // ---------------------------------------------------------------- TXT / MD

  static String _readText(String path) {
    final List<int> bytes = File(path).readAsBytesSync();
    final String utf = utf8.decode(bytes, allowMalformed: true);
    final int bad = '�'.allMatches(utf).length;
    if (bad > 8 && bad > utf.length ~/ 500) {
      return latin1.decode(bytes, allowInvalid: true);
    }
    return utf.startsWith('﻿') ? utf.substring(1) : utf;
  }

  static ParsedDocument _parsePlainText(String text, String title) {
    final String normalized = text.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
    List<String> paragraphs = normalized.split(RegExp(r'\n\s*\n'));
    if (paragraphs.length < 3) {
      paragraphs = normalized.split('\n');
    }
    final List<ParsedSection> sections = <ParsedSection>[];
    List<ParsedBlock> current = <ParsedBlock>[];
    int chars = 0;
    for (final String raw in paragraphs) {
      final String para = raw.replaceAll(RegExp(r'[ \t]+'), ' ').trim();
      if (para.isEmpty) {
        continue;
      }
      current.add(ParsedBlock(ParsedBlockType.paragraph, text: para));
      chars += para.length;
      if (chars >= _txtSectionChars) {
        sections.add(ParsedSection('Sección ${sections.length + 1}', current));
        current = <ParsedBlock>[];
        chars = 0;
      }
    }
    if (current.isNotEmpty || sections.isEmpty) {
      sections.add(ParsedSection('Sección ${sections.length + 1}', current));
    }
    return ParsedDocument(title: title, author: '', sections: sections);
  }

  static ParsedDocument _parseMarkdown(String text, String title) {
    final List<String> lines = text.replaceAll('\r\n', '\n').split('\n');
    final List<ParsedSection> sections = <ParsedSection>[];
    List<ParsedBlock> current = <ParsedBlock>[];
    String currentTitle = '';
    int chars = 0;
    final StringBuffer para = StringBuffer();
    final StringBuffer code = StringBuffer();
    bool inCode = false;
    String? docTitle;

    void flushPara() {
      final String t = para.toString().trim();
      if (t.isNotEmpty) {
        current.add(ParsedBlock(ParsedBlockType.paragraph, text: t));
        chars += t.length;
      }
      para.clear();
    }

    void closeSection() {
      flushPara();
      if (current.isNotEmpty) {
        sections.add(ParsedSection(
            currentTitle.isEmpty ? 'Sección ${sections.length + 1}' : currentTitle, current));
      }
      current = <ParsedBlock>[];
      chars = 0;
    }

    for (final String line in lines) {
      if (line.trimLeft().startsWith('```')) {
        if (inCode) {
          current.add(ParsedBlock(ParsedBlockType.code, text: code.toString().trimRight()));
          code.clear();
          inCode = false;
        } else {
          flushPara();
          inCode = true;
        }
        continue;
      }
      if (inCode) {
        code.writeln(line);
        continue;
      }
      final String t = line.trim();
      final Match? h = RegExp(r'^(#{1,6})\s+(.*)$').firstMatch(t);
      if (h != null) {
        final int level = h[1]!.length;
        final String headingText = h[2]!.replaceAll(RegExp(r'\s*#+$'), '');
        docTitle ??= level == 1 ? headingText : null;
        if (level <= 2 && (current.isNotEmpty || para.isNotEmpty)) {
          closeSection();
        }
        if (level <= 2) {
          currentTitle = headingText;
        }
        flushPara();
        current.add(ParsedBlock(ParsedBlockType.heading, text: headingText, level: level));
        continue;
      }
      if (t.isEmpty) {
        flushPara();
        if (chars >= _txtSectionChars) {
          closeSection();
        }
        continue;
      }
      if (RegExp(r'^(-{3,}|\*{3,}|_{3,})$').hasMatch(t)) {
        flushPara();
        current.add(const ParsedBlock(ParsedBlockType.rule));
        continue;
      }
      final Match? li = RegExp(r'^([-*+]|\d+[.)])\s+(.*)$').firstMatch(t);
      if (li != null) {
        flushPara();
        current.add(ParsedBlock(ParsedBlockType.listItem, text: li[2]!));
        continue;
      }
      if (t.startsWith('>')) {
        flushPara();
        current.add(ParsedBlock(ParsedBlockType.quote, text: t.replaceFirst(RegExp(r'^>\s?'), '')));
        continue;
      }
      if (para.isNotEmpty) {
        para.write(' ');
      }
      para.write(t);
    }
    if (inCode && code.isNotEmpty) {
      current.add(ParsedBlock(ParsedBlockType.code, text: code.toString().trimRight()));
    }
    closeSection();
    if (sections.isEmpty) {
      sections.add(const ParsedSection('Sección 1', <ParsedBlock>[]));
    }
    return ParsedDocument(title: docTitle ?? title, author: '', sections: sections);
  }

  // -------------------------------------------------------------------- EPUB

  static const Set<String> _blockTags = <String>{
    'p', 'div', 'section', 'article', 'blockquote', 'pre', 'ul', 'ol', 'li', 'table', //
    'h1', 'h2', 'h3', 'h4', 'h5', 'h6', 'figure', 'img', 'image', 'svg', 'hr', 'aside',
    'header', 'footer', 'main', 'nav', 'dl', 'dt', 'dd', 'tr', 'td', 'tbody', 'thead',
  };

  static ParsedDocument _parseEpub(String path, String cacheDir, String fallbackTitle) {
    final InputFileStream input = InputFileStream(path);
    try {
      final Archive zip = ZipDecoder().decodeStream(input);

      String? readEntry(String name) {
        final ArchiveFile? f = zip.findFile(name);
        if (f == null) {
          return null;
        }
        return utf8.decode(f.content, allowMalformed: true);
      }

      Iterable<XmlElement> byLocal(XmlNode root, String local) =>
          root.descendants.whereType<XmlElement>().where((XmlElement e) => e.name.local == local);

      final String? container = readEntry('META-INF/container.xml');
      if (container == null) {
        throw const FormatException('EPUB sin META-INF/container.xml');
      }
      final String opfPath = byLocal(XmlDocument.parse(container), 'rootfile')
              .first
              .getAttribute('full-path') ??
          'content.opf';
      final String? opfRaw = readEntry(opfPath);
      if (opfRaw == null) {
        throw FormatException('EPUB sin paquete OPF ($opfPath)');
      }
      final XmlDocument opf = XmlDocument.parse(opfRaw);
      final String opfDir = p.url.dirname(opfPath) == '.' ? '' : p.url.dirname(opfPath);
      String resolve(String base, String href) {
        final String clean = Uri.decodeFull(href.split('#').first);
        return p.url.normalize(base.isEmpty ? clean : p.url.join(base, clean));
      }

      final String title = byLocal(opf, 'title').map((XmlElement e) => e.innerText.trim()).firstWhere(
            (String t) => t.isNotEmpty,
            orElse: () => fallbackTitle,
          );
      final String author = byLocal(opf, 'creator')
          .map((XmlElement e) => e.innerText.trim())
          .where((String t) => t.isNotEmpty)
          .join(', ');

      final Map<String, ({String href, String type, String props})> manifest =
          <String, ({String href, String type, String props})>{};
      for (final XmlElement item in byLocal(opf, 'item')) {
        final String? id = item.getAttribute('id');
        final String? href = item.getAttribute('href');
        if (id == null || href == null) {
          continue;
        }
        manifest[id] = (
          href: resolve(opfDir, href),
          type: item.getAttribute('media-type') ?? '',
          props: item.getAttribute('properties') ?? '',
        );
      }

      // Portada: EPUB3 properties="cover-image" o EPUB2 <meta name="cover">.
      String? coverEntry;
      for (final ({String href, String type, String props}) m in manifest.values) {
        if (m.props.split(' ').contains('cover-image')) {
          coverEntry = m.href;
        }
      }
      if (coverEntry == null) {
        for (final XmlElement meta in byLocal(opf, 'meta')) {
          if (meta.getAttribute('name') == 'cover') {
            coverEntry = manifest[meta.getAttribute('content')]?.href;
          }
        }
      }

      // Tabla de contenidos (NCX o nav.xhtml) → títulos de capítulo.
      final Map<String, String> tocTitles = <String, String>{};
      final String? ncxHref = manifest.values
          .where((({String href, String type, String props}) m) => m.type == 'application/x-dtbncx+xml')
          .map((({String href, String type, String props}) m) => m.href)
          .firstOrNull;
      if (ncxHref != null) {
        final String? ncxRaw = readEntry(ncxHref);
        if (ncxRaw != null) {
          final String ncxDir = p.url.dirname(ncxHref) == '.' ? '' : p.url.dirname(ncxHref);
          for (final XmlElement np in byLocal(XmlDocument.parse(ncxRaw), 'navPoint')) {
            final String label = byLocal(np, 'text').firstOrNull?.innerText.trim() ?? '';
            final String? src = byLocal(np, 'content').firstOrNull?.getAttribute('src');
            if (src != null && label.isNotEmpty) {
              tocTitles.putIfAbsent(resolve(ncxDir, src), () => label);
            }
          }
        }
      }
      final String? navHref = manifest.values
          .where((({String href, String type, String props}) m) => m.props.split(' ').contains('nav'))
          .map((({String href, String type, String props}) m) => m.href)
          .firstOrNull;
      if (navHref != null && tocTitles.isEmpty) {
        final String? navRaw = readEntry(navHref);
        if (navRaw != null) {
          final String navDir = p.url.dirname(navHref) == '.' ? '' : p.url.dirname(navHref);
          for (final dom.Element a in html_parser.parse(navRaw).querySelectorAll('nav a')) {
            final String? href = a.attributes['href'];
            final String label = a.text.trim();
            if (href != null && label.isNotEmpty) {
              tocTitles.putIfAbsent(resolve(navDir, href), () => label);
            }
          }
        }
      }

      // Extracción de imágenes a disco con nombres saneados.
      final Map<String, String> extracted = <String, String>{};
      String? extractImage(String entry) {
        if (extracted.containsKey(entry)) {
          return extracted[entry];
        }
        if (!PathSanitizer.isSafeArchiveEntry(entry)) {
          return null;
        }
        final ArchiveFile? f = zip.findFile(entry);
        if (f == null) {
          return null;
        }
        final String ext = p.extension(entry).toLowerCase();
        final String out = p.join(cacheDir, 'img_${extracted.length}$ext');
        final OutputFileStream os = OutputFileStream(out);
        f.writeContent(os);
        os.closeSync();
        extracted[entry] = out;
        return out;
      }

      final String? coverPath = coverEntry == null ? null : extractImage(coverEntry);

      final List<ParsedSection> sections = <ParsedSection>[];
      for (final XmlElement ref in byLocal(opf, 'itemref')) {
        final String? idref = ref.getAttribute('idref');
        final ({String href, String type, String props})? item = manifest[idref];
        if (item == null) {
          continue;
        }
        final String? xhtml = readEntry(item.href);
        if (xhtml == null) {
          continue;
        }
        final String chapterDir = p.url.dirname(item.href) == '.' ? '' : p.url.dirname(item.href);
        final dom.Document doc = html_parser.parse(xhtml);
        final List<ParsedBlock> blocks = <ParsedBlock>[];
        final dom.Element? body = doc.body;
        if (body != null) {
          _walk(body, blocks, (String src) => extractImage(resolve(chapterDir, src)));
        }
        if (blocks.isEmpty) {
          continue;
        }
        final String heading = blocks
            .where((ParsedBlock b) => b.type == ParsedBlockType.heading)
            .map((ParsedBlock b) => b.text)
            .firstOrNull ??
            '';
        final String sectionTitle = tocTitles[item.href] ??
            (heading.isNotEmpty
                ? heading
                : (doc.querySelector('title')?.text.trim().isNotEmpty ?? false)
                    ? doc.querySelector('title')!.text.trim()
                    : 'Sección ${sections.length + 1}');
        sections.add(ParsedSection(sectionTitle, blocks));
      }
      if (sections.isEmpty) {
        sections.add(const ParsedSection('Sección 1', <ParsedBlock>[]));
      }
      return ParsedDocument(
        title: title.isEmpty ? fallbackTitle : title,
        author: author,
        sections: sections,
        coverImagePath: coverPath,
      );
    } finally {
      input.closeSync();
    }
  }

  static String _norm(String s) => s.replaceAll(RegExp(r'\s+'), ' ').trim();

  static bool _hasBlockChild(dom.Element e) =>
      e.children.any((dom.Element c) => _blockTags.contains(c.localName));

  static void _walk(dom.Element el, List<ParsedBlock> out, String? Function(String src) image) {
    for (final dom.Node node in el.nodes) {
      if (node is dom.Text) {
        final String t = _norm(node.text);
        if (t.isNotEmpty) {
          out.add(ParsedBlock(ParsedBlockType.paragraph, text: t));
        }
        continue;
      }
      if (node is! dom.Element) {
        continue;
      }
      final String tag = node.localName ?? '';
      switch (tag) {
        case 'script':
        case 'style':
        case 'head':
          break;
        case 'h1':
        case 'h2':
        case 'h3':
        case 'h4':
        case 'h5':
        case 'h6':
          final String t = _norm(node.text);
          if (t.isNotEmpty) {
            out.add(ParsedBlock(ParsedBlockType.heading, text: t, level: int.parse(tag.substring(1))));
          }
        case 'img':
        case 'image':
          final String? src = node.attributes['src'] ??
              node.attributes['xlink:href'] ??
              node.attributes['href'];
          if (src != null) {
            final String? path = image(src);
            if (path != null) {
              out.add(ParsedBlock(ParsedBlockType.image, imagePath: path));
            }
          }
        case 'hr':
          out.add(const ParsedBlock(ParsedBlockType.rule));
        case 'pre':
          final String t = node.text.trimRight();
          if (t.isNotEmpty) {
            out.add(ParsedBlock(ParsedBlockType.code, text: t));
          }
        case 'li':
          if (_hasBlockChild(node)) {
            _walk(node, out, image);
          } else {
            final String t = _norm(node.text);
            if (t.isNotEmpty) {
              out.add(ParsedBlock(ParsedBlockType.listItem, text: t));
            }
          }
        case 'blockquote':
          if (_hasBlockChild(node)) {
            final List<ParsedBlock> inner = <ParsedBlock>[];
            _walk(node, inner, image);
            for (final ParsedBlock b in inner) {
              out.add(b.type == ParsedBlockType.paragraph
                  ? ParsedBlock(ParsedBlockType.quote, text: b.text)
                  : b);
            }
          } else {
            final String t = _norm(node.text);
            if (t.isNotEmpty) {
              out.add(ParsedBlock(ParsedBlockType.quote, text: t));
            }
          }
        case 'br':
          break;
        default:
          final bool hasImages = node.querySelectorAll('img, image').isNotEmpty;
          if (_hasBlockChild(node) || hasImages) {
            _walk(node, out, image);
          } else {
            final String t = _norm(node.text);
            if (t.isNotEmpty) {
              out.add(ParsedBlock(ParsedBlockType.paragraph, text: t));
            }
          }
      }
    }
  }
}
