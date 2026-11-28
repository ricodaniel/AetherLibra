import 'dart:io';
import 'dart:typed_data';

import 'package:aether_libra/core/errors/failures.dart';
import 'package:aether_libra/core/isolates/archive_worker.dart';
import 'package:aether_libra/core/isolates/color_worker.dart';
import 'package:aether_libra/core/isolates/document_parser_worker.dart';
import 'package:aether_libra/core/isolates/hash_worker.dart';
import 'package:aether_libra/core/utils/formatters.dart';
import 'package:aether_libra/core/utils/path_sanitizer.dart';
import 'package:aether_libra/core/utils/text_match.dart';
import 'package:aether_libra/features/reader/domain/reader_entities.dart';
import 'package:archive/archive_io.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  group('Formatters', () {
    test('bytes con coma decimal', () {
      expect(Formatters.bytes(2203008), '2,1 MB');
      expect(Formatters.bytes(47104), '46 kB');
      expect(Formatters.bytes(1887436), '1,8 MB');
      expect(Formatters.bytes(0), '0 B');
    });

    test('duraciones', () {
      expect(Formatters.duration(const Duration(minutes: 18), approx: true), '~18 min');
      expect(Formatters.duration(const Duration(minutes: 125)), '2 h 05 min');
      expect(Formatters.clock(const Duration(minutes: 24, seconds: 5)), '24:05');
    });
  });

  group('PathSanitizer', () {
    test('neutraliza nombres hostiles', () {
      expect(PathSanitizer.sanitizeFileName('../../etc/passwd'), 'passwd');
      expect(PathSanitizer.sanitizeFileName(r'..\..\Windows\evil.exe'), 'evil.exe');
      expect(PathSanitizer.sanitizeFileName('CON.txt'), '_CON.txt');
      expect(PathSanitizer.sanitizeFileName('a<b>c:"d|e?.pdf'), 'a_b_c__d_e_.pdf');
      expect(PathSanitizer.sanitizeFileName('...'), 'archivo');
    });

    test('safeJoin impide escapar del directorio raíz', () {
      final String root = Directory.systemTemp.path;
      expect(() => PathSanitizer.safeJoin(root, '../fuera.txt'), throwsA(isA<SecurityFailure>()));
      expect(PathSanitizer.safeJoin(root, 'dentro.txt'), p.join(p.normalize(root), 'dentro.txt'));
    });

    test('entradas ZIP peligrosas', () {
      expect(PathSanitizer.isSafeArchiveEntry('../x.pdf'), isFalse);
      expect(PathSanitizer.isSafeArchiveEntry('/abs.pdf'), isFalse);
      expect(PathSanitizer.isSafeArchiveEntry('C:/win.pdf'), isFalse);
      expect(PathSanitizer.isSafeArchiveEntry('docs/libro.pdf'), isTrue);
    });

    test('validación SHA-256', () {
      expect(PathSanitizer.isSha256('a' * 64), isTrue);
      expect(PathSanitizer.isSha256('A' * 64), isFalse);
      expect(PathSanitizer.isSha256('../${'a' * 61}'), isFalse);
    });
  });

  test('TextMatch tolera diferencias de espacios', () {
    const String hay = 'El  rápido\nzorro   marrón salta';
    final (int, int)? r = TextMatch.findNormalized(hay, 'rápido zorro marrón');
    expect(r, isNotNull);
    expect(hay.substring(r!.$1, r.$2), 'rápido\nzorro   marrón');
    expect(TextMatch.findAll('ab ab ab', 'ab'), hasLength(3));
  });

  test('ReadingPosition calcula progreso exacto', () {
    const ReadingPosition pos = ReadingPosition(page: 41, totalPages: 180, scrollOffsetY: 0.5);
    expect(pos.progress, closeTo(41.5 / 180, 1e-12));
    expect(const ReadingPosition(page: 179, totalPages: 180, scrollOffsetY: 1).isAtEnd, isTrue);
  });

  test('ColorWorker prioriza colores saturados frente a fondo blanco', () {
    final Uint8List px = Uint8List(4 * 100);
    for (int i = 0; i < 100; i++) {
      final bool red = i < 20;
      px[i * 4] = red ? 220 : 255;
      px[i * 4 + 1] = red ? 30 : 255;
      px[i * 4 + 2] = red ? 30 : 255;
      px[i * 4 + 3] = 255;
    }
    final int argb = ColorWorker.computeDominant(px);
    expect((argb >> 16) & 0xFF, greaterThan(180));
    expect((argb >> 8) & 0xFF, lessThan(80));
  });

  group('Isolates', () {
    late Directory tmp;
    setUp(() async => tmp = await Directory.systemTemp.createTemp('aether_iso_'));
    tearDown(() async => tmp.delete(recursive: true));

    test('SHA-256 por streaming en isolate', () async {
      final File f = File(p.join(tmp.path, 'x.txt'))..writeAsStringSync('abc');
      expect(await HashWorker.sha256OfFile(f.path), 'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad');
    });

    test('ZIP: lista, extrae y ordena páginas CBZ de forma natural', () async {
      final Archive a = Archive()
        ..addFile(ArchiveFile('p10.jpg', 3, <int>[1, 2, 3]))
        ..addFile(ArchiveFile('p2.jpg', 3, <int>[4, 5, 6]))
        ..addFile(ArchiveFile('__MACOSX/._p2.jpg', 1, <int>[0]))
        ..addFile(ArchiveFile('docs/libro.pdf', 4, <int>[9, 9, 9, 9]));
      final String zip = p.join(tmp.path, 'c.zip');
      File(zip).writeAsBytesSync(ZipEncoder().encode(a));
      final List<ArchiveEntryInfo> entries = await ArchiveWorker.listEntries(zip);
      expect(entries.map((ArchiveEntryInfo e) => e.name), isNot(contains('__MACOSX/._p2.jpg')));
      final String out = await ArchiveWorker.extractEntry(zip, 'docs/libro.pdf', p.join(tmp.path, 'out', 'l.pdf'));
      expect(File(out).readAsBytesSync(), <int>[9, 9, 9, 9]);
      final List<String> pages = await ArchiveWorker.extractComicPages(zip, p.join(tmp.path, 'pages'));
      expect(pages, hasLength(2));
      expect(File(pages.first).readAsBytesSync(), <int>[4, 5, 6], reason: 'p2 antes que p10');
      expect(() => ArchiveWorker.extractEntry(zip, '../evil', p.join(tmp.path, 'e')), throwsA(anything));
    });

    test('Parser Markdown divide por encabezados y conserva bloques', () async {
      final File f = File(p.join(tmp.path, 'n.md'))
        ..writeAsStringSync('# Título\n\nIntro **negrita**.\n\n## Parte A\n\n- uno\n- dos\n\n> cita\n\n```\ncode\n```\n\n## Parte B\n\nFin.');
      final ParsedDocument d = await DocumentParserWorker.parse(path: f.path, format: 'md', cacheDir: p.join(tmp.path, 'c1'));
      expect(d.title, 'Título');
      expect(d.sections.map((ParsedSection s) => s.title), <String>['Título', 'Parte A', 'Parte B']);
      final List<ParsedBlockType> types = d.sections[1].blocks.map((ParsedBlock b) => b.type).toList();
      expect(types, containsAll(<ParsedBlockType>[ParsedBlockType.listItem, ParsedBlockType.quote, ParsedBlockType.code]));
      // Segunda llamada: caché JSON.
      final ParsedDocument cached = await DocumentParserWorker.parse(path: f.path, format: 'md', cacheDir: p.join(tmp.path, 'c1'));
      expect(cached.sections.length, d.sections.length);
    });

    test('Parser EPUB: OPF, spine, TOC y portada', () async {
      final Archive epub = Archive()
        ..addFile(ArchiveFile.string('mimetype', 'application/epub+zip'))
        ..addFile(ArchiveFile.string('META-INF/container.xml',
            '<?xml version="1.0"?><container xmlns="urn:oasis:names:tc:opendocument:xmlns:container" version="1.0"><rootfiles><rootfile full-path="OEBPS/content.opf" media-type="application/oebps-package+xml"/></rootfiles></container>'))
        ..addFile(ArchiveFile.string('OEBPS/content.opf', '''
<?xml version="1.0"?>
<package xmlns="http://www.idpf.org/2007/opf" version="3.0">
  <metadata xmlns:dc="http://purl.org/dc/elements/1.1/"><dc:title>Mi EPUB</dc:title><dc:creator>Ada</dc:creator></metadata>
  <manifest>
    <item id="c1" href="text/c1.xhtml" media-type="application/xhtml+xml"/>
    <item id="c2" href="text/c2.xhtml" media-type="application/xhtml+xml"/>
    <item id="cov" href="img/cover.png" media-type="image/png" properties="cover-image"/>
    <item id="ncx" href="toc.ncx" media-type="application/x-dtbncx+xml"/>
  </manifest>
  <spine><itemref idref="c1"/><itemref idref="c2"/></spine>
</package>'''))
        ..addFile(ArchiveFile.string('OEBPS/toc.ncx',
            '<ncx xmlns="http://www.daisy.org/z3986/2005/ncx/"><navMap><navPoint><navLabel><text>Primero</text></navLabel><content src="text/c1.xhtml"/></navPoint></navMap></ncx>'))
        ..addFile(ArchiveFile.string('OEBPS/text/c1.xhtml',
            '<html><body><h1>Uno</h1><p>Hola <em>mundo</em>.</p><p><img src="../img/cover.png"/></p></body></html>'))
        ..addFile(ArchiveFile.string('OEBPS/text/c2.xhtml', '<html><body><h2>Dos</h2><blockquote><p>Cita</p></blockquote></body></html>'))
        ..addFile(ArchiveFile('OEBPS/img/cover.png', 4, <int>[137, 80, 78, 71]));
      final String path = p.join(tmp.path, 'b.epub');
      File(path).writeAsBytesSync(ZipEncoder().encode(epub));
      final ParsedDocument d = await DocumentParserWorker.parse(path: path, format: 'epub', cacheDir: p.join(tmp.path, 'c2'));
      expect(d.title, 'Mi EPUB');
      expect(d.author, 'Ada');
      expect(d.sections, hasLength(2));
      expect(d.sections.first.title, 'Primero', reason: 'título desde toc.ncx');
      expect(d.sections.last.title, 'Dos', reason: 'título desde el primer encabezado');
      expect(d.sections.first.plainText, contains('Hola mundo.'));
      expect(d.sections.first.blocks.any((ParsedBlock b) => b.type == ParsedBlockType.image), isTrue);
      expect(d.sections.last.blocks.any((ParsedBlock b) => b.type == ParsedBlockType.quote), isTrue);
      expect(d.coverImagePath, isNotNull);
      expect(File(d.coverImagePath!).existsSync(), isTrue);
    });
  });
}
