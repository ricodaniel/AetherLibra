import 'dart:math';

import 'app_database.dart';

/// Almacén clave/valor persistente sobre la tabla `app_settings`.
final class SettingsStore {
  SettingsStore(this._db);

  final AppDatabase _db;

  static const String deviceIdKey = 'device_id';
  static const String readerPaletteKey = 'reader_palette';
  static const String watchedFolderKey = 'watched_folder';
  static const String lastServerKey = 'last_sync_server';
  static const String ttsRateKey = 'tts_rate';
  static const String serverTokenKey = 'sync_server_token';
  static const String serverAutostartKey = 'sync_server_autostart';
  static const String serverPortKey = 'sync_server_port';
  static const String liveSyncKey = 'live_sync_enabled';
  static const String livePushCursorKey = 'live_push_seq';

  Future<String?> get(String key) async {
    final List<Map<String, Object?>> rows =
        await _db.query('SELECT value FROM app_settings WHERE key = ?', <Object?>[key]);
    return rows.isEmpty ? null : rows.first['value'] as String?;
  }

  Future<void> set(String key, String? value) {
    return _db.write(<String>{Tables.settings}, (txn) async {
      if (value == null) {
        await txn.delete(Tables.settings, where: 'key = ?', whereArgs: <Object?>[key]);
        return;
      }
      final int updated = await txn.update(
        Tables.settings,
        <String, Object?>{'value': value},
        where: 'key = ?',
        whereArgs: <Object?>[key],
      );
      if (updated == 0) {
        await txn.insert(Tables.settings, <String, Object?>{'key': key, 'value': value});
      }
    });
  }

  /// Identificador estable de este nodo para AetherSync.
  Future<String> deviceId() async {
    final String? existing = await get(deviceIdKey);
    if (existing != null) {
      return existing;
    }
    final Random rnd = Random.secure();
    final String id = List<String>.generate(
      16,
      (_) => rnd.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
    await set(deviceIdKey, id);
    return id;
  }
}
