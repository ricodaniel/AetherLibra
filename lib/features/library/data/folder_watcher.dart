import 'dart:async';
import 'dart:io';

import 'book_import_service.dart';

/// Vigila una carpeta (Windows) e importa automáticamente documentos nuevos.
final class FolderWatcher {
  FolderWatcher(this._importer);

  final BookImportService _importer;
  StreamSubscription<FileSystemEvent>? _sub;
  Timer? _debounce;
  final Set<String> _pending = <String>{};
  String? _path;

  String? get watchedPath => _path;
  bool get isWatching => _sub != null;

  final StreamController<ImportReport> _reports = StreamController<ImportReport>.broadcast();
  Stream<ImportReport> get reports => _reports.stream;

  Future<void> start(String path, {bool initialScan = true}) async {
    await stop();
    final Directory dir = Directory(path);
    if (!dir.existsSync()) {
      return;
    }
    _path = path;
    _sub = dir.watch(recursive: true).listen((FileSystemEvent e) {
      if ((e.type == FileSystemEvent.create || e.type == FileSystemEvent.modify || e.type == FileSystemEvent.move) &&
          BookImportService.isSupported(e.path)) {
        _pending.add(e is FileSystemMoveEvent ? (e.destination ?? e.path) : e.path);
        _debounce?.cancel();
        // Espera a que la copia termine antes de hashear.
        _debounce = Timer(const Duration(seconds: 2), _drain);
      }
    }, onError: (Object _) => stop());
    if (initialScan) {
      final ImportReport report = await _importer.importPaths(<String>[path]);
      if (report.added.isNotEmpty) {
        _reports.add(report);
      }
    }
  }

  Future<void> _drain() async {
    final List<String> batch = _pending.where((String f) => File(f).existsSync()).toList();
    _pending.clear();
    if (batch.isEmpty) {
      return;
    }
    final ImportReport report = await _importer.importPaths(batch);
    if (report.added.isNotEmpty) {
      _reports.add(report);
    }
  }

  Future<void> stop() async {
    _debounce?.cancel();
    await _sub?.cancel();
    _sub = null;
    _path = null;
  }
}
