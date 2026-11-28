import '../../../core/utils/formatters.dart';
import '../domain/analytics_models.dart';

/// Informe estructurado en Markdown: resumen + notas agrupadas por libro.
abstract final class MarkdownExporter {
  static String build(ExportPayload p) {
    final StringBuffer md = StringBuffer()
      ..writeln('# ${p.title}')
      ..writeln()
      ..writeln('_Generado el ${Formatters.dateTime(p.generatedAt)} · AetherLibra (offline)_')
      ..writeln()
      ..writeln('## Resumen')
      ..writeln()
      ..writeln('| Métrica | Valor |')
      ..writeln('|---|---|')
      ..writeln('| Libros | ${p.metrics.totalBooks} |')
      ..writeln('| Leyendo | ${p.metrics.reading} |')
      ..writeln('| Terminados | ${p.metrics.finished} |')
      ..writeln('| Tiempo total | ${Formatters.duration(Duration(seconds: p.metrics.totalSeconds))} |')
      ..writeln('| Páginas leídas | ${p.metrics.totalPagesRead} |')
      ..writeln('| Racha actual | ${p.metrics.streakDays} días |')
      ..writeln('| Anotaciones | ${p.metrics.annotations} |')
      ..writeln();

    if (p.books.isNotEmpty) {
      md
        ..writeln('## Biblioteca')
        ..writeln()
        ..writeln('| Título | Autor | Formato | Progreso | Estado |')
        ..writeln('|---|---|---|---|---|');
      for (final ExportBookRow b in p.books) {
        md.writeln('| ${_cell(b.title)} | ${_cell(b.author)} | ${b.format} | '
            '${Formatters.percent(b.progress)} | ${b.status} |');
      }
      md.writeln();
    }

    final Map<String, List<ExportAnnotationRow>> byBook = <String, List<ExportAnnotationRow>>{};
    for (final ExportAnnotationRow a in p.annotations) {
      byBook.putIfAbsent(a.bookTitle, () => <ExportAnnotationRow>[]).add(a);
    }
    if (byBook.isNotEmpty) {
      md
        ..writeln('## Subrayados y notas')
        ..writeln();
      byBook.forEach((String title, List<ExportAnnotationRow> rows) {
        md
          ..writeln('### $title')
          ..writeln();
        for (final ExportAnnotationRow a in rows) {
          md.writeln('- **Pág. ${a.page}** · ${a.kind}');
          if (a.selectedText.isNotEmpty) {
            md.writeln('  > ${a.selectedText.replaceAll('\n', ' ')}');
          }
          if (a.note.isNotEmpty) {
            md.writeln('  - 📝 ${a.note.replaceAll('\n', ' ')}');
          }
        }
        md.writeln();
      });
    }
    return md.toString();
  }

  static String _cell(String s) => s.replaceAll('|', r'\|').replaceAll('\n', ' ');
}
