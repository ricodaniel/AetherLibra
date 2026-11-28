import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:share_plus/share_plus.dart';

import '../../../core/di/app_environment.dart';
import '../../../core/di/providers.dart';
import '../../../core/errors/error_handler.dart';
import '../../../core/utils/path_sanitizer.dart';
import '../data/excel_workbook_generator.dart';
import '../data/markdown_exporter.dart';
import '../domain/analytics_models.dart';

/// Orquesta la exportación (.xlsx / .md): genera, guarda y ofrece abrir o
/// compartir el archivo resultante.
abstract final class ExportController {
  static Future<String?> exportExcel(BuildContext context, WidgetRef ref, {String? bookId}) =>
      _export(context, ref, bookId: bookId, extension: 'xlsx', build: ExcelWorkbookGenerator.generate);

  static Future<String?> exportMarkdown(BuildContext context, WidgetRef ref, {String? bookId}) => _export(
        context,
        ref,
        bookId: bookId,
        extension: 'md',
        build: (ExportPayload pl) async => utf8.encode(MarkdownExporter.build(pl)),
      );

  static Future<String?> _export(
    BuildContext context,
    WidgetRef ref, {
    required String extension,
    required Future<Uint8List> Function(ExportPayload) build,
    String? bookId,
  }) async {
    final ScaffoldMessengerState? messenger = ScaffoldMessenger.maybeOf(context);
    final AppEnvironment env = ref.read(appEnvironmentProvider);
    messenger?.showSnackBar(const SnackBar(content: Text('Generando informe…'), duration: Duration(seconds: 1)));
    try {
      final ExportPayload payload = await ref.read(analyticsServiceProvider).buildPayload(bookId: bookId);
      final Uint8List bytes = await build(payload);
      final DateTime n = payload.generatedAt;
      final String stamp = '${n.year}${_two(n.month)}${_two(n.day)}_${_two(n.hour)}${_two(n.minute)}';
      final String base = bookId == null
          ? 'AetherLibra_Informe_$stamp'
          : 'AetherLibra_${payload.books.firstOrNull?.title ?? 'Libro'}_$stamp';
      final String path = PathSanitizer.uniquePath(env.exportsDir.path, '$base.$extension');
      await File(path).writeAsBytes(bytes, flush: true);
      messenger
        ?..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(
          content: Text('Exportado: ${p.basename(path)}'),
          duration: const Duration(seconds: 6),
          action: SnackBarAction(
            label: Platform.isWindows ? 'Mostrar' : 'Compartir',
            onPressed: () => reveal(path),
          ),
        ));
      return path;
    } on Object catch (e, st) {
      GlobalErrorHandler.instance.record(e, st);
      messenger
        ?..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text('No se pudo exportar: $e')));
      return null;
    }
  }

  /// Muestra el archivo en el Explorador (Windows) o abre la hoja de
  /// compartir (Android).
  static Future<void> reveal(String path) async {
    if (Platform.isWindows) {
      await Process.run('explorer.exe', <String>['/select,', path]);
    } else {
      await SharePlus.instance.share(ShareParams(files: <XFile>[XFile(path)]));
    }
  }

  static String _two(int v) => v.toString().padLeft(2, '0');
}
