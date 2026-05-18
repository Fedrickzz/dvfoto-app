import 'dart:io';

import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';
import 'package:sqlite3/sqlite3.dart';

class AppDatabase {
  AppDatabase._(this._openDatabase);

  factory AppDatabase() {
    return AppDatabase._(() async {
      final directory = await getApplicationDocumentsDirectory();
      final databasePath = path.join(directory.path, 'dvfoto_offline.sqlite');
      await Directory(path.dirname(databasePath)).create(recursive: true);

      return sqlite3.open(databasePath);
    });
  }

  factory AppDatabase.memory() {
    return AppDatabase._(() async => sqlite3.openInMemory());
  }

  final Future<Database> Function() _openDatabase;
  Database? _database;

  static AppDatabase? _instance;

  static AppDatabase get instance {
    return _instance ??= AppDatabase();
  }

  static set debugInstance(AppDatabase? database) {
    _instance?.close();
    _instance = database;
  }

  Future<Database> get connection async {
    final currentDatabase = _database;
    if (currentDatabase != null) {
      return currentDatabase;
    }

    final database = await _openDatabase();
    _database = database;
    _configure(database);
    _migrate(database);

    return database;
  }

  void close() {
    _database?.close();
    _database = null;
  }

  void _configure(Database database) {
    database.execute('PRAGMA foreign_keys = ON;');
    database.execute('PRAGMA journal_mode = WAL;');
  }

  void _migrate(Database database) {
    final version = database.userVersion;
    if (version < 1) {
      database.execute(_createLocalMunicipalitiesTable);
      database.execute(_createFieldPhotosTable);
      database.execute(_createSyncQueueTable);
      database.execute(_createFieldPhotosMunicipalityIndex);
      database.execute(_createFieldPhotosSyncStatusIndex);
      database.execute(_createSyncQueueStatusIndex);
      database.execute('PRAGMA user_version = 1;');
    }

    if (version < 2) {
      database.execute(_createAuthSessionTable);
      database.execute('PRAGMA user_version = 2;');
    }

    if (version < 3) {
      database.execute(_createFieldPhotoMapStatesTable);
      database.execute('PRAGMA user_version = 3;');
    }

    if (version < 4) {
      database.execute(_createFieldPhotoParcelStatesTable);
      database.execute(_createFieldPhotoFacadePhotosTable);
      database.execute(_createFacadePhotosParcelIndex);
      database.execute('PRAGMA user_version = 4;');
    }

    if (version < 5) {
      _addColumnIfMissing(
        database,
        tableName: 'field_photo_facade_photos',
        columnName: 'thumbnail_file_path',
        definition: 'thumbnail_file_path TEXT',
      );
      database.execute('PRAGMA user_version = 5;');
    }

    if (version < 6) {
      _addColumnIfMissing(
        database,
        tableName: 'field_photo_facade_photos',
        columnName: 'field_note',
        definition: 'field_note TEXT',
      );
      database.execute('PRAGMA user_version = 6;');
    }

    if (version < 7) {
      database.execute(_createAppSettingsTable);
      database.execute('PRAGMA user_version = 7;');
    }

    if (version < 8) {
      database.execute(_createFieldPhotoCartographyDownloadsTable);
      database.execute('PRAGMA user_version = 8;');
    }

    if (version < 9) {
      _addColumnIfMissing(
        database,
        tableName: 'local_municipalities',
        columnName: 'geo_json_content',
        definition: 'geo_json_content TEXT',
      );
      database.execute('PRAGMA user_version = 9;');
    }

    if (version < 10) {
      _addColumnIfMissing(
        database,
        tableName: 'field_photo_parcel_states',
        columnName: 'sync_status',
        definition: "sync_status TEXT NOT NULL DEFAULT 'pending'",
      );
      database.execute('PRAGMA user_version = 10;');
    }

    if (version < 11) {
      _addColumnIfMissing(
        database,
        tableName: 'field_photo_parcel_states',
        columnName: 'has_remote_photos',
        definition: 'has_remote_photos INTEGER NOT NULL DEFAULT 0',
      );
      _addColumnIfMissing(
        database,
        tableName: 'field_photo_parcel_states',
        columnName: 'local_photo_count',
        definition: 'local_photo_count INTEGER NOT NULL DEFAULT 0',
      );
      _addColumnIfMissing(
        database,
        tableName: 'field_photo_parcel_states',
        columnName: 'photo_sync_status',
        definition: "photo_sync_status TEXT NOT NULL DEFAULT 'synced'",
      );
      database.execute('PRAGMA user_version = 11;');
    }
  }

  void _addColumnIfMissing(
    Database database, {
    required String tableName,
    required String columnName,
    required String definition,
  }) {
    final columns = database.select('PRAGMA table_info($tableName);');
    final exists = columns.any((row) => row['name'] == columnName);
    if (!exists) {
      database.execute('ALTER TABLE $tableName ADD COLUMN $definition;');
    }
  }
}

const _createLocalMunicipalitiesTable = '''
CREATE TABLE IF NOT EXISTS local_municipalities (
  id TEXT PRIMARY KEY,
  name TEXT NOT NULL UNIQUE,
  geo_json_file_name TEXT NOT NULL,
  geo_json_path TEXT,
  geo_json_content TEXT,
  parcel_count INTEGER NOT NULL DEFAULT 0,
  is_deleted INTEGER NOT NULL DEFAULT 0,
  sync_status TEXT NOT NULL DEFAULT 'pending',
  remote_id TEXT,
  created_at_millis INTEGER NOT NULL,
  updated_at_millis INTEGER NOT NULL,
  deleted_at_millis INTEGER
);
''';

const _createFieldPhotosTable = '''
CREATE TABLE IF NOT EXISTS field_photos (
  id TEXT PRIMARY KEY,
  municipality_id TEXT NOT NULL REFERENCES local_municipalities(id),
  local_file_path TEXT NOT NULL,
  thumbnail_file_path TEXT,
  remote_storage_path TEXT,
  remote_download_url TEXT,
  latitude REAL,
  longitude REAL,
  parcel_reference TEXT,
  file_size_bytes INTEGER,
  checksum TEXT,
  sync_status TEXT NOT NULL DEFAULT 'pending',
  sync_attempts INTEGER NOT NULL DEFAULT 0,
  last_sync_error TEXT,
  captured_at_millis INTEGER NOT NULL,
  created_at_millis INTEGER NOT NULL,
  updated_at_millis INTEGER NOT NULL,
  deleted_at_millis INTEGER
);
''';

const _createSyncQueueTable = '''
CREATE TABLE IF NOT EXISTS sync_queue_items (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  entity_type TEXT NOT NULL,
  entity_id TEXT NOT NULL,
  operation TEXT NOT NULL,
  status TEXT NOT NULL DEFAULT 'pending',
  attempts INTEGER NOT NULL DEFAULT 0,
  last_error TEXT,
  created_at_millis INTEGER NOT NULL,
  updated_at_millis INTEGER NOT NULL
);
''';

const _createAuthSessionTable = '''
CREATE TABLE IF NOT EXISTS auth_session (
  id INTEGER PRIMARY KEY CHECK (id = 1),
  username TEXT NOT NULL,
  logged_in_at_millis INTEGER NOT NULL
);
''';

const _createAppSettingsTable = '''
CREATE TABLE IF NOT EXISTS app_settings (
  key TEXT PRIMARY KEY,
  value TEXT NOT NULL,
  updated_at_millis INTEGER NOT NULL
);
''';

const _createFieldPhotoMapStatesTable = '''
CREATE TABLE IF NOT EXISTS field_photo_map_states (
  username TEXT NOT NULL,
  municipality_id TEXT NOT NULL,
  center_latitude REAL NOT NULL,
  center_longitude REAL NOT NULL,
  zoom REAL NOT NULL,
  updated_at_millis INTEGER NOT NULL,
  PRIMARY KEY (username, municipality_id)
);
''';

const _createFieldPhotoCartographyDownloadsTable = '''
CREATE TABLE IF NOT EXISTS field_photo_cartography_downloads (
  municipality_id TEXT NOT NULL,
  layer TEXT NOT NULL,
  zoom INTEGER NOT NULL,
  downloaded_at_millis INTEGER NOT NULL,
  PRIMARY KEY (municipality_id, layer, zoom)
);
''';

const _createFieldPhotoParcelStatesTable = '''
CREATE TABLE IF NOT EXISTS field_photo_parcel_states (
  municipality_id TEXT NOT NULL,
  parcel_id TEXT NOT NULL,
  refcat TEXT,
  is_not_viewed INTEGER NOT NULL DEFAULT 0,
  updated_by TEXT,
  updated_at_millis INTEGER NOT NULL,
  sync_status TEXT NOT NULL DEFAULT 'pending',
  has_remote_photos INTEGER NOT NULL DEFAULT 0,
  local_photo_count INTEGER NOT NULL DEFAULT 0,
  photo_sync_status TEXT NOT NULL DEFAULT 'synced',
  PRIMARY KEY (municipality_id, parcel_id)
);
''';

const _createFieldPhotoFacadePhotosTable = '''
CREATE TABLE IF NOT EXISTS field_photo_facade_photos (
  id TEXT PRIMARY KEY,
  municipality_id TEXT NOT NULL,
  parcel_id TEXT NOT NULL,
  refcat TEXT,
  name TEXT NOT NULL,
  local_file_path TEXT NOT NULL,
  thumbnail_file_path TEXT,
  field_note TEXT,
  drive_file_id TEXT,
  drive_name TEXT,
  drive_web_view_link TEXT,
  created_by TEXT,
  created_at_millis INTEGER NOT NULL
);
''';

const _createFieldPhotosMunicipalityIndex = '''
CREATE INDEX IF NOT EXISTS idx_field_photos_municipality_id
ON field_photos(municipality_id);
''';

const _createFieldPhotosSyncStatusIndex = '''
CREATE INDEX IF NOT EXISTS idx_field_photos_sync_status
ON field_photos(sync_status);
''';

const _createSyncQueueStatusIndex = '''
CREATE INDEX IF NOT EXISTS idx_sync_queue_items_status
ON sync_queue_items(status, created_at_millis);
''';

const _createFacadePhotosParcelIndex = '''
CREATE INDEX IF NOT EXISTS idx_field_photo_facade_photos_parcel
ON field_photo_facade_photos(municipality_id, parcel_id, created_at_millis);
''';
