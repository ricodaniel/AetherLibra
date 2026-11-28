import 'dart:isolate';
import 'dart:typed_data';

import '../domain/analytics_models.dart';
import 'xlsx_writer.dart';

/// Genera un libro `.xlsx` multi-pestaña (Resumen, Biblioteca, Sesiones,
/// Anotaciones) en un isolate para no bloquear la UI.
abstract final class ExcelWorkbookGenerator {
  static Future<Uint8List> generate(ExportPayload payload) =>
      Isolate.run<Uint8List>(() => build(payload), debugName: 'xlsx-build');

  static Uint8List build(ExportPayload payload) {
    final XlsxWorkbook wb = XlsxWorkbook(title: payload.title);
    final int header = XlsxStyle.header.index;
    final int label = XlsxStyle.label.index;
    final int dec = XlsxStyle.decimal.index;

    double mins(int seconds) => (seconds / 6).round() / 10;
    XlsxCell text(String v) => XlsxCell.text(v);
    XlsxCell num0(num v) => XlsxCell.number(v);
    XlsxCell numD(num v) => XlsxCell.number(v, style: dec);

    // ---- Resumen
    final ReadingMetrics m = payload.metrics;
    final XlsxSheet resumen = wb.addSheet('Resumen')
      ..widths.addAll(<int, double>{0: 30, 1: 22})
      ..append(<XlsxCell>[XlsxCell.text(payload.title, style: XlsxStyle.title.index)])
      ..append(<XlsxCell>[XlsxCell.text('Generado', style: label), XlsxCell.date(payload.generatedAt)])
      ..append(<XlsxCell>[]);
    final List<(String, XlsxCell)> stats = <(String, XlsxCell)>[
      ('Libros', num0(m.totalBooks)),
      ('Leyendo', num0(m.reading)),
      ('Terminados', num0(m.finished)),
      ('Favoritos', num0(m.favorites)),
      ('Sesiones de lectura', num0(m.sessions)),
      ('Tiempo total (min)', numD(mins(m.totalSeconds))),
      ('Páginas leídas', num0(m.totalPagesRead)),
      ('Ritmo medio (s/página)', numD(((m.averageSecondsPerPage ?? 0) * 10).round() / 10)),
      ('Racha actual (días)', num0(m.streakDays)),
      ('Anotaciones', num0(m.annotations)),
    ];
    for (final (String l, XlsxCell v) in stats) {
      resumen.append(<XlsxCell>[XlsxCell.text(l, style: label), v]);
    }
    resumen
      ..append(<XlsxCell>[])
      ..append(<XlsxCell>[XlsxCell.text('Día', style: header), XlsxCell.text('Minutos leídos', style: header)]);
    final DateTime today = DateTime(payload.generatedAt.year, payload.generatedAt.month, payload.generatedAt.day);
    for (int i = 0; i < m.dailySeconds.length; i++) {
      final DateTime d = today.subtract(Duration(days: m.dailySeconds.length - 1 - i));
      resumen.append(<XlsxCell>[XlsxCell.date(d, withTime: false), numD(mins(m.dailySeconds[i]))]);
    }

    // ---- Biblioteca
    final XlsxSheet lib = wb.addSheet('Biblioteca')
      ..widths.addAll(<int, double>{0: 42, 1: 26, 2: 14, 3: 13, 4: 10, 5: 14, 6: 13, 7: 13, 8: 10, 9: 15, 10: 18, 11: 18})
      ..header(<String>[
        'Título', 'Autor', 'Formato', 'Tamaño (MB)', 'Páginas', 'Página actual', //
        'Progreso (%)', 'Estado', 'Favorito', 'Minutos leídos', 'Añadido', 'Última lectura',
      ]);
    for (final ExportBookRow b in payload.books) {
      lib.append(<XlsxCell>[
        text(b.title),
        text(b.author),
        text(b.format),
        XlsxCell.number((b.fileSize / 1048576 * 100).round() / 100, style: dec),
        num0(b.totalPages),
        num0(b.currentPage),
        numD((b.progress * 1000).round() / 10),
        text(b.status),
        text(b.isFavorite ? 'Sí' : 'No'),
        numD(mins(b.secondsRead)),
        XlsxCell.date(b.addedAt),
        if (b.lastReadAt != null) XlsxCell.date(b.lastReadAt!) else text('—'),
      ]);
    }

    // ---- Sesiones
    final XlsxSheet ses = wb.addSheet('Sesiones')
      ..widths.addAll(<int, double>{0: 42, 1: 20, 2: 15, 3: 10, 4: 10, 5: 10})
      ..header(<String>['Libro', 'Inicio', 'Duración (min)', 'Páginas', 'Desde', 'Hasta']);
    for (final ExportSessionRow s in payload.sessions) {
      ses.append(<XlsxCell>[
        text(s.bookTitle),
        XlsxCell.date(s.startedAt),
        numD(mins(s.durationSeconds)),
        num0(s.pagesRead),
        num0(s.startPage),
        num0(s.endPage),
      ]);
    }

    // ---- Anotaciones
    final XlsxSheet ann = wb.addSheet('Anotaciones')
      ..widths.addAll(<int, double>{0: 36, 1: 12, 2: 9, 3: 60, 4: 46, 5: 10, 6: 18})
      ..header(<String>['Libro', 'Tipo', 'Página', 'Texto seleccionado', 'Nota', 'Color', 'Creada']);
    for (final ExportAnnotationRow a in payload.annotations) {
      final String hex = a.colorHex.replaceFirst('#', '');
      final bool validHex = RegExp(r'^[0-9a-fA-F]{6}$').hasMatch(hex);
      ann.append(<XlsxCell>[
        text(a.bookTitle),
        text(a.kind),
        num0(a.page),
        text(a.selectedText),
        text(a.note),
        validHex ? XlsxCell.text('#$hex', style: wb.fillStyle(hex)) : text(a.colorHex),
        XlsxCell.date(a.createdAt),
      ]);
    }

    return wb.encode();
  }
}
