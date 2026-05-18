import 'package:dvfoto_app/core/database/app_database.dart';

class FieldPhotoMapState {
  const FieldPhotoMapState({
    required this.centerLatitude,
    required this.centerLongitude,
    required this.zoom,
  });

  final double centerLatitude;
  final double centerLongitude;
  final double zoom;
}

class FieldPhotoMapStateStore {
  const FieldPhotoMapStateStore({AppDatabase? database})
    : _database = database;

  final AppDatabase? _database;

  AppDatabase get _db => _database ?? AppDatabase.instance;

  Future<FieldPhotoMapState?> loadState({
    required String username,
    required String municipalityId,
  }) async {
    final database = await _db.connection;
    final rows = database.select(
      '''
      SELECT center_latitude, center_longitude, zoom
      FROM field_photo_map_states
      WHERE username = ? AND municipality_id = ?
      LIMIT 1;
      ''',
      [username, municipalityId],
    );

    if (rows.isEmpty) {
      return null;
    }

    final row = rows.single;
    return FieldPhotoMapState(
      centerLatitude: row['center_latitude'] as double,
      centerLongitude: row['center_longitude'] as double,
      zoom: row['zoom'] as double,
    );
  }

  Future<void> saveState({
    required String username,
    required String municipalityId,
    required FieldPhotoMapState state,
  }) async {
    final database = await _db.connection;
    database.execute(
      '''
      INSERT OR REPLACE INTO field_photo_map_states (
        username,
        municipality_id,
        center_latitude,
        center_longitude,
        zoom,
        updated_at_millis
      ) VALUES (?, ?, ?, ?, ?, ?);
      ''',
      [
        username,
        municipalityId,
        state.centerLatitude,
        state.centerLongitude,
        state.zoom,
        DateTime.now().millisecondsSinceEpoch,
      ],
    );
  }
}
