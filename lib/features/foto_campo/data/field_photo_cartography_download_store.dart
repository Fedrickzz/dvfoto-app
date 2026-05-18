import 'package:sqlite3/sqlite3.dart';

import 'package:dvfoto_app/core/database/app_database.dart';

class FieldPhotoCartographyDownloadStore {
  const FieldPhotoCartographyDownloadStore({AppDatabase? database})
    : _database = database;

  final AppDatabase? _database;

  AppDatabase get _db => _database ?? AppDatabase.instance;

  Future<Set<String>> loadDownloadedKeys({
    required String municipalityId,
  }) async {
    final database = await _db.connection;
    _ensureTable(database);
    final rows = database.select(
      '''
      SELECT layer, zoom
      FROM field_photo_cartography_downloads
      WHERE municipality_id = ?;
      ''',
      [municipalityId],
    );

    return rows
        .map((row) => _downloadKey(row['layer'] as String, row['zoom'] as int))
        .toSet();
  }

  Future<void> saveDownloaded({
    required String municipalityId,
    required String layer,
    required int zoom,
  }) async {
    final database = await _db.connection;
    _ensureTable(database);
    database.execute(
      '''
      INSERT OR REPLACE INTO field_photo_cartography_downloads (
        municipality_id,
        layer,
        zoom,
        downloaded_at_millis
      ) VALUES (?, ?, ?, ?);
      ''',
      [
        municipalityId,
        layer,
        zoom,
        DateTime.now().millisecondsSinceEpoch,
      ],
    );
  }

  static String keyFor({required String layer, required int zoom}) {
    return _downloadKey(layer, zoom);
  }

  static String _downloadKey(String layer, int zoom) {
    return '${layer.toLowerCase()}@$zoom';
  }

  void _ensureTable(Database database) {
    database.execute(
      '''
      CREATE TABLE IF NOT EXISTS field_photo_cartography_downloads (
        municipality_id TEXT NOT NULL,
        layer TEXT NOT NULL,
        zoom INTEGER NOT NULL,
        downloaded_at_millis INTEGER NOT NULL,
        PRIMARY KEY (municipality_id, layer, zoom)
      );
      ''',
    );
  }
}
