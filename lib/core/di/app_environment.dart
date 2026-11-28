import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart' show databaseFactorySqflitePlugin;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../database/app_database.dart';
import '../database/settings_store.dart';

/// Rutas y servicios raíz resueltos una única vez durante el arranque.
final class AppEnvironment {
  AppEnvironment({
    required this.database,
    required this.settings,
    required this.supportDir,
    required this.cacheDir,
    required this.libraryDir,
    required this.exportsDir,
    required this.deviceId,
    required this.deviceName,
  });

  final AppDatabase database;
  final SettingsStore settings;

  /// Datos privados (BD, portadas).
  final Directory supportDir;

  /// Caché regenerable (extracciones ZIP/CBZ, documentos parseados).
  final Directory cacheDir;

  /// Destino de libros importados (Android) o recibidos por AetherSync.
  final Directory libraryDir;
  final Directory exportsDir;
  final String deviceId;
  final String deviceName;

  bool get isDesktop => Platform.isWindows || Platform.isLinux || Platform.isMacOS;

  String get platformName => Platform.isAndroid
      ? 'android'
      : Platform.isWindows
          ? 'windows'
          : Platform.operatingSystem;

  Directory get coversDir => Directory(p.join(supportDir.path, 'covers'));

  Directory extractionDir(String fileHash) =>
      Directory(p.join(cacheDir.path, 'extract', fileHash));

  Directory documentCacheDir(String fileHash) =>
      Directory(p.join(cacheDir.path, 'documents', fileHash));

  static Future<AppEnvironment> bootstrap() async {
    final bool desktop = Platform.isWindows || Platform.isLinux || Platform.isMacOS;
    late final DatabaseFactory factory;
    if (desktop) {
      sqfliteFfiInit();
      factory = databaseFactoryFfi;
    } else {
      factory = databaseFactorySqflitePlugin;
    }

    final Directory support = await getApplicationSupportDirectory();
    final Directory cache = Directory(p.join((await getApplicationCacheDirectory()).path, 'aether'));
    late final Directory library;
    late final Directory exports;
    if (desktop) {
      final Directory docs = await getApplicationDocumentsDirectory();
      library = Directory(p.join(docs.path, 'AetherLibra', 'Biblioteca'));
      exports = Directory(p.join(docs.path, 'AetherLibra', 'Exportaciones'));
    } else {
      final Directory docs = await getApplicationDocumentsDirectory();
      final Directory? external = await getExternalStorageDirectory();
      library = Directory(p.join(docs.path, 'library'));
      exports = Directory(p.join((external ?? docs).path, 'Exportaciones'));
    }
    for (final Directory d in <Directory>[support, cache, library, exports]) {
      await d.create(recursive: true);
    }
    await Directory(p.join(support.path, 'covers')).create(recursive: true);

    final AppDatabase db =
        await AppDatabase.open(factory: factory, path: p.join(support.path, AppDatabase.fileName));
    final SettingsStore settings = SettingsStore(db);
    final String id = await settings.deviceId();
    final String name = Platform.isAndroid ? 'Android · AetherLibra' : Platform.localHostname;

    return AppEnvironment(
      database: db,
      settings: settings,
      supportDir: support,
      cacheDir: cache,
      libraryDir: library,
      exportsDir: exports,
      deviceId: id,
      deviceName: name,
    );
  }
}
