import 'dart:io';

import 'package:aether_libra/core/database/app_database.dart';
import 'package:aether_libra/core/database/settings_store.dart';
import 'package:aether_libra/core/di/app_environment.dart';
import 'package:aether_libra/features/library/data/book_import_service.dart';
import 'package:aether_libra/features/library/data/cover_service.dart';
import 'package:aether_libra/features/library/data/sqlite_library_repository.dart';
import 'package:aether_libra/features/library/data/zip_container_loader.dart';
import 'package:aether_libra/features/reader/data/sqlite_reader_repositories.dart';
import 'package:aether_libra/features/sync/data/sync_service.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// Entorno aislado: BD SQLite en memoria (FFI) + directorios temporales.
final class TestNode {
  TestNode._(this.env, this.root);

  final AppEnvironment env;
  final Directory root;

  late final SqliteLibraryRepository library = SqliteLibraryRepository(env.database);
  late final SqliteAnnotationRepository annotations = SqliteAnnotationRepository(env.database);
  late final SqliteProgressRepository progress = SqliteProgressRepository(env.database);
  late final ZipContainerLoader loader = ZipContainerLoader(env);
  late final CoverService covers = CoverService(env, library, loader);
  late final BookImportService importer = BookImportService(env, library, covers);
  late final SyncService sync = SyncService(
    env: env,
    library: library,
    annotations: annotations,
    importer: importer,
    loader: loader,
  );

  static Future<TestNode> create(String name) async {
    sqfliteFfiInit();
    final Directory root = await Directory.systemTemp.createTemp('aether_${name}_');
    Directory sub(String n) => Directory(p.join(root.path, n))..createSync(recursive: true);
    // Un archivo por nodo: `inMemoryDatabasePath` es single-instance en FFI y
    // haría que dos nodos compartieran la misma base de datos.
    final AppDatabase db =
        await AppDatabase.open(factory: databaseFactoryFfi, path: p.join(root.path, 'node.db'));
    final SettingsStore settings = SettingsStore(db);
    final AppEnvironment env = AppEnvironment(
      database: db,
      settings: settings,
      supportDir: sub('support'),
      cacheDir: sub('cache'),
      libraryDir: sub('library'),
      exportsDir: sub('exports'),
      deviceId: await settings.deviceId(),
      deviceName: 'Nodo $name',
    );
    sub(p.join('support', 'covers'));
    return TestNode._(env, root);
  }

  /// Crea un archivo de texto dentro de una carpeta "externa" del nodo.
  Future<String> writeExternal(String name, String content) async {
    final Directory dir = Directory(p.join(root.path, 'external'))..createSync(recursive: true);
    final File f = File(p.join(dir.path, name));
    await f.writeAsString(content);
    return f.path;
  }

  Future<void> dispose() async {
    await env.database.close();
    try {
      await root.delete(recursive: true);
    } on FileSystemException {
      // Windows puede retener el handle unos milisegundos.
    }
  }
}
