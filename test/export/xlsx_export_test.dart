import 'dart:convert';
import 'dart:typed_data';

import 'package:aether_libra/features/analytics_export/data/excel_workbook_generator.dart';
import 'package:aether_libra/features/analytics_export/data/markdown_exporter.dart';
import 'package:aether_libra/features/analytics_export/data/xlsx_writer.dart';
import 'package:aether_libra/features/analytics_export/domain/analytics_models.dart';
import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xml/xml.dart';

ExportPayload _payload() => ExportPayload(
      title: 'Informe & <prueba>',
      generatedAt: DateTime(2026, 11, 28, 10, 30),
      metrics: const ReadingMetrics(
        totalBooks: 2,
        reading: 1,
        finished: 1,
        favorites: 1,
        totalSeconds: 5400,
        totalPagesRead: 120,
        sessions: 3,
        annotations: 1,
        dailySeconds: <int>[0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 600, 1200, 3600],
        streakDays: 3,
        averageSecondsPerPage: 45,
      ),
      books: <ExportBookRow>[
        ExportBookRow(
          id: '1',
          title: 'Física "cuántica"',
          author: 'Ada',
          format: 'PDF',
          fileSize: 2203008,
          totalPages: 180,
          currentPage: 42,
          progress: 0.233,
          status: 'Leyendo',
          isFavorite: true,
          secondsRead: 3600,
          addedAt: DateTime(2026, 11, 1),
          lastReadAt: DateTime(2026, 11, 27),
        ),
      ],
      sessions: <ExportSessionRow>[
        ExportSessionRow(bookTitle: 'Física', startedAt: DateTime(2026, 11, 27, 21), durationSeconds: 1800, pagesRead: 20, startPage: 22, endPage: 42),
      ],
      annotations: <ExportAnnotationRow>[
        ExportAnnotationRow(
          bookTitle: 'Física',
          kind: 'Subrayado',
          page: 42,
          selectedText: 'E = mc²\u0007',
          note: 'Clave',
          colorHex: '#FFE066',
          createdAt: DateTime(2026, 11, 27),
        ),
      ],
    );

void main() {
  test('el .xlsx es un paquete OOXML válido con 4 pestañas y XML bien formado', () {
    final Uint8List bytes = ExcelWorkbookGenerator.build(_payload());
    expect(bytes.sublist(0, 2), <int>[0x50, 0x4B], reason: 'firma ZIP');
    final Archive zip = ZipDecoder().decodeBytes(bytes);
    final Set<String> names = <String>{for (final ArchiveFile f in zip.files) f.name};
    expect(
      names,
      containsAll(<String>[
        '[Content_Types].xml',
        '_rels/.rels',
        'xl/workbook.xml',
        'xl/_rels/workbook.xml.rels',
        'xl/styles.xml',
        'xl/worksheets/sheet1.xml',
        'xl/worksheets/sheet4.xml',
      ]),
    );
    for (final ArchiveFile f in zip.files) {
      expect(() => XmlDocument.parse(utf8.decode(f.content)), returnsNormally, reason: f.name);
    }
    final String wb = utf8.decode(zip.findFile('xl/workbook.xml')!.content);
    for (final String s in <String>['Resumen', 'Biblioteca', 'Sesiones', 'Anotaciones']) {
      expect(wb, contains('name="$s"'));
    }
    final String lib = utf8.decode(zip.findFile('xl/worksheets/sheet2.xml')!.content);
    expect(lib, contains('Física &quot;cuántica&quot;'));
    expect(lib, contains('<autoFilter ref="A1:L2"/>'));
    final String ann = utf8.decode(zip.findFile('xl/worksheets/sheet4.xml')!.content);
    expect(ann, isNot(contains('\u0007')), reason: 'caracteres de control eliminados');
    final String styles = utf8.decode(zip.findFile('xl/styles.xml')!.content);
    expect(styles, contains('FFFFE066'));
  });

  test('utilidades de celdas', () {
    expect(XlsxWorkbook.columnName(0), 'A');
    expect(XlsxWorkbook.columnName(25), 'Z');
    expect(XlsxWorkbook.columnName(26), 'AA');
    expect(XlsxWorkbook.columnName(701), 'ZZ');
    expect(XlsxWorkbook.excelSerial(DateTime(1900, 3, 1)), 61);
    expect(XlsxWorkbook.excelSerial(DateTime(2026, 1, 1, 12)), closeTo(46023.5, 1e-9));
  });

  test('Markdown agrupa notas por libro', () {
    final String md = MarkdownExporter.build(_payload());
    expect(md, startsWith('# Informe & <prueba>'));
    expect(md, contains('### Física'));
    expect(md, contains('**Pág. 42** · Subrayado'));
    expect(md, contains(r'Física "cuántica"'));
  });
}
