import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// Migraciones versionadas. Cada versión es una lista de sentencias que se
/// ejecuta dentro de la transacción de apertura de sqflite (atómica).
abstract final class AppMigrations {
  static const int latestVersion = 2;

  static const Map<int, List<String>> _steps = <int, List<String>>{
    1: <String>[
      '''
      CREATE TABLE books (
        id TEXT PRIMARY KEY NOT NULL,
        file_hash TEXT NOT NULL UNIQUE,
        title TEXT NOT NULL,
        author TEXT NOT NULL DEFAULT '',
        file_path TEXT NOT NULL,
        archive_internal_path TEXT,
        format TEXT NOT NULL,
        file_size INTEGER NOT NULL DEFAULT 0,
        cover_path TEXT,
        accent_color INTEGER,
        total_pages INTEGER NOT NULL DEFAULT 0,
        current_page INTEGER NOT NULL DEFAULT 0,
        scroll_offset_y REAL NOT NULL DEFAULT 0,
        zoom_level REAL NOT NULL DEFAULT 1,
        progress_percent REAL NOT NULL DEFAULT 0,
        status TEXT NOT NULL DEFAULT 'unread',
        is_favorite INTEGER NOT NULL DEFAULT 0,
        last_read_at INTEGER,
        added_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL
      )''',
      'CREATE INDEX idx_books_status_last_read ON books(status, last_read_at DESC)',
      'CREATE INDEX idx_books_favorite_updated ON books(is_favorite, updated_at DESC)',
      'CREATE INDEX idx_books_title ON books(title COLLATE NOCASE)',
      '''
      CREATE TABLE collections (
        id TEXT PRIMARY KEY NOT NULL,
        name TEXT NOT NULL UNIQUE COLLATE NOCASE,
        color_hex TEXT NOT NULL DEFAULT '#26C6DA',
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL
      )''',
      '''
      CREATE TABLE book_collections (
        book_id TEXT NOT NULL REFERENCES books(id) ON DELETE CASCADE,
        collection_id TEXT NOT NULL REFERENCES collections(id) ON DELETE CASCADE,
        added_at INTEGER NOT NULL,
        PRIMARY KEY (book_id, collection_id)
      )''',
      'CREATE INDEX idx_book_collections_collection ON book_collections(collection_id, book_id)',
      '''
      CREATE TABLE annotations (
        id TEXT PRIMARY KEY NOT NULL,
        book_id TEXT NOT NULL REFERENCES books(id) ON DELETE CASCADE,
        kind TEXT NOT NULL DEFAULT 'highlight',
        page_number INTEGER NOT NULL,
        selected_text TEXT NOT NULL DEFAULT '',
        note_content TEXT NOT NULL DEFAULT '',
        color_hex TEXT NOT NULL DEFAULT '#FFE066',
        is_deleted INTEGER NOT NULL DEFAULT 0,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL
      )''',
      'CREATE INDEX idx_annotations_book_page ON annotations(book_id, is_deleted, page_number)',
      'CREATE INDEX idx_annotations_updated ON annotations(updated_at)',
      '''
      CREATE TABLE reading_logs (
        id TEXT PRIMARY KEY NOT NULL,
        book_id TEXT NOT NULL REFERENCES books(id) ON DELETE CASCADE,
        started_at INTEGER NOT NULL,
        ended_at INTEGER NOT NULL,
        duration_seconds INTEGER NOT NULL,
        pages_read INTEGER NOT NULL,
        start_page INTEGER NOT NULL DEFAULT 0,
        end_page INTEGER NOT NULL DEFAULT 0
      )''',
      'CREATE INDEX idx_reading_logs_book_started ON reading_logs(book_id, started_at DESC)',
      'CREATE INDEX idx_reading_logs_started ON reading_logs(started_at)',
      '''
      CREATE TABLE app_settings (
        key TEXT PRIMARY KEY NOT NULL,
        value TEXT NOT NULL
      )''',
    ],
    // v2 — Secuencia de cambios para AetherSync en vivo. Cada inserción o
    // modificación sincronizable recibe un número creciente asignado por
    // SQLite (independiente del reloj del dispositivo), lo que permite pedir
    // "todo lo cambiado después de N" sin consultas completas ni bucles.
    2: <String>[
      'ALTER TABLE books ADD COLUMN sync_seq INTEGER NOT NULL DEFAULT 0',
      'ALTER TABLE annotations ADD COLUMN sync_seq INTEGER NOT NULL DEFAULT 0',
      '''
      CREATE TABLE sync_counter (
        id INTEGER PRIMARY KEY CHECK (id = 1),
        value INTEGER NOT NULL
      )''',
      'INSERT INTO sync_counter (id, value) VALUES (1, 0)',
      'CREATE INDEX idx_books_sync_seq ON books(sync_seq)',
      'CREATE INDEX idx_annotations_sync_seq ON annotations(sync_seq)',
      '''
      CREATE TRIGGER trg_books_seq_ins AFTER INSERT ON books
      BEGIN
        UPDATE sync_counter SET value = value + 1 WHERE id = 1;
        UPDATE books SET sync_seq = (SELECT value FROM sync_counter WHERE id = 1) WHERE id = NEW.id;
      END''',
      '''
      CREATE TRIGGER trg_books_seq_upd AFTER UPDATE OF
        title, author, total_pages, current_page, scroll_offset_y, zoom_level,
        progress_percent, status, is_favorite, last_read_at, updated_at ON books
      BEGIN
        UPDATE sync_counter SET value = value + 1 WHERE id = 1;
        UPDATE books SET sync_seq = (SELECT value FROM sync_counter WHERE id = 1) WHERE id = NEW.id;
      END''',
      '''
      CREATE TRIGGER trg_annotations_seq_ins AFTER INSERT ON annotations
      BEGIN
        UPDATE sync_counter SET value = value + 1 WHERE id = 1;
        UPDATE annotations SET sync_seq = (SELECT value FROM sync_counter WHERE id = 1) WHERE id = NEW.id;
      END''',
      '''
      CREATE TRIGGER trg_annotations_seq_upd AFTER UPDATE OF
        kind, page_number, selected_text, note_content, color_hex, is_deleted, updated_at ON annotations
      BEGIN
        UPDATE sync_counter SET value = value + 1 WHERE id = 1;
        UPDATE annotations SET sync_seq = (SELECT value FROM sync_counter WHERE id = 1) WHERE id = NEW.id;
      END''',
    ],
  };

  static Future<void> migrate(DatabaseExecutor db, {required int from, required int to}) async {
    for (int v = from + 1; v <= to; v++) {
      final List<String>? statements = _steps[v];
      if (statements == null) {
        throw StateError('Falta la migración a la versión $v');
      }
      for (final String sql in statements) {
        await db.execute(sql);
      }
    }
  }
}
