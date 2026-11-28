import 'dart:async';

import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../errors/failures.dart';
import 'migrations.dart';

/// Tablas observables. Cada escritura notifica qué tablas cambiaron para que
/// los `Stream` reactivos de los repositorios se re-evalúen.
abstract final class Tables {
  static const String books = 'books';
  static const String collections = 'collections';
  static const String bookCollections = 'book_collections';
  static const String annotations = 'annotations';
  static const String readingLogs = 'reading_logs';
  static const String settings = 'app_settings';
}

/// Envoltorio de SQLite compartido por Windows (FFI) y Android (plugin).
final class AppDatabase {
  AppDatabase._(this._db);

  final Database _db;
  final StreamController<Set<String>> _changes =
      StreamController<Set<String>>.broadcast(sync: false);

  static const String fileName = 'aether_libra.db';

  Database get raw => _db;

  /// Notificaciones de tablas modificadas.
  Stream<Set<String>> get changes => _changes.stream;

  static Future<AppDatabase> open({
    required DatabaseFactory factory,
    required String path,
  }) async {
    try {
      final Database db = await factory.openDatabase(
        path,
        options: OpenDatabaseOptions(
          version: AppMigrations.latestVersion,
          onConfigure: (Database db) async {
            await db.execute('PRAGMA foreign_keys = ON');
          },
          onCreate: (Database db, int version) async {
            await AppMigrations.migrate(db, from: 0, to: version);
          },
          onUpgrade: (Database db, int from, int to) async {
            await AppMigrations.migrate(db, from: from, to: to);
          },
        ),
      );
      // WAL mejora la concurrencia lector/escritor (no disponible en memoria).
      if (path != inMemoryDatabasePath) {
        await db.rawQuery('PRAGMA journal_mode = WAL');
      }
      return AppDatabase._(db);
    } on Object catch (e) {
      throw StorageFailure('No se pudo abrir la base de datos', e);
    }
  }

  /// Ejecuta [action] dentro de `BEGIN TRANSACTION ... COMMIT` y notifica
  /// [touched] sólo si la transacción se confirmó.
  Future<T> write<T>(
    Set<String> touched,
    Future<T> Function(Transaction txn) action,
  ) async {
    try {
      final T result = await _db.transaction<T>(action);
      notify(touched);
      return result;
    } on Failure {
      rethrow;
    } on Object catch (e) {
      throw StorageFailure('Error de escritura en ${touched.join(', ')}', e);
    }
  }

  Future<List<Map<String, Object?>>> query(String sql, [List<Object?>? args]) async {
    try {
      return await _db.rawQuery(sql, args);
    } on Object catch (e) {
      throw StorageFailure('Error de lectura', e);
    }
  }

  void notify(Set<String> tables) {
    if (!_changes.isClosed && tables.isNotEmpty) {
      _changes.add(tables);
    }
  }

  /// Emite el resultado de [load] ahora y cada vez que cambie alguna de [tables].
  Stream<T> watch<T>(Set<String> tables, Future<T> Function() load) async* {
    yield await load();
    await for (final Set<String> changed in changes) {
      if (changed.any(tables.contains)) {
        yield await load();
      }
    }
  }

  Future<void> close() async {
    await _changes.close();
    await _db.close();
  }
}
