import 'dart:io';

import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';
import 'package:sqlite3/sqlite3.dart';

import 'package:dvfoto_app/core/database/app_database.dart';
import 'package:dvfoto_app/features/gestion/municipalities/domain/municipality.dart';

class MunicipalitySyncItem {
  const MunicipalitySyncItem({
    required this.id,
    required this.municipalityId,
    required this.operation,
  });

  final int id;
  final String municipalityId;
  final String operation;
}

class MunicipalityLocalStore {
  const MunicipalityLocalStore({AppDatabase? database}) : _database = database;

  final AppDatabase? _database;

  static int _localIdCounter = 0;

  AppDatabase get _db => _database ?? AppDatabase.instance;

  Future<List<Municipality>> loadMunicipalities() async {
    final database = await _db.connection;
    _ensureMunicipalityColumns(database);
    final rows = database.select(
      '''
      SELECT *
      FROM local_municipalities
      ORDER BY name COLLATE NOCASE ASC;
      ''',
    );

    return rows.map(_municipalityFromRow).toList(growable: false);
  }

  Future<void> saveMunicipalities(List<Municipality> municipalities) async {
    final database = await _db.connection;
    _ensureMunicipalityColumns(database);
    final now = DateTime.now();

    database.execute('BEGIN TRANSACTION;');
    try {
      database.execute('DELETE FROM local_municipalities;');
      for (final municipality in municipalities) {
        _upsertMunicipality(database, municipality, now: now);
      }
      database.execute('COMMIT;');
    } catch (_) {
      database.execute('ROLLBACK;');
      rethrow;
    }
  }

  Future<void> replaceSyncedMunicipalities(
    List<Municipality> municipalities,
  ) async {
    final database = await _db.connection;
    _ensureMunicipalityColumns(database);
    final now = DateTime.now();

    database.execute('BEGIN TRANSACTION;');
    try {
      database.execute(
        "DELETE FROM local_municipalities WHERE sync_status = 'synced';",
      );
      for (final municipality in municipalities) {
        _upsertMunicipality(
          database,
          municipality.copyWith(syncStatus: 'synced'),
          now: now,
        );
      }
      database.execute('COMMIT;');
    } catch (_) {
      database.execute('ROLLBACK;');
      rethrow;
    }
  }

  Future<Municipality> createMunicipality(Municipality municipality) async {
    final database = await _db.connection;
    _ensureMunicipalityColumns(database);
    final now = DateTime.now();
    final savedMunicipality = municipality.copyWith(
      id: municipality.id ?? _createLocalId(),
      syncStatus: 'pending',
      createdAt: municipality.createdAt ?? now,
      updatedAt: municipality.updatedAt ?? now,
    );

    database.execute('BEGIN TRANSACTION;');
    try {
      _upsertMunicipality(database, savedMunicipality, now: now);
      _enqueueSync(
        database,
        entityType: 'municipality',
        entityId: savedMunicipality.id ?? '',
        operation: 'upsert',
        now: now,
      );
      database.execute('COMMIT;');
    } catch (_) {
      database.execute('ROLLBACK;');
      rethrow;
    }

    return savedMunicipality;
  }

  Future<void> updateMunicipality({
    required String municipalityId,
    required Municipality updatedMunicipality,
  }) async {
    final database = await _db.connection;
    _ensureMunicipalityColumns(database);
    final currentMunicipality = _findMunicipalityById(
      database,
      municipalityId,
    );
    if (currentMunicipality == null) {
      return;
    }

    final now = DateTime.now();
    final deletedAtMillis = updatedMunicipality.isDeleted
        ? now.millisecondsSinceEpoch
        : null;

    database.execute(
      '''
      UPDATE local_municipalities
      SET name = ?,
          geo_json_file_name = ?,
          geo_json_path = ?,
          geo_json_content = ?,
          parcel_count = ?,
          is_deleted = ?,
          sync_status = 'pending',
          updated_at_millis = ?,
          deleted_at_millis = ?
      WHERE id = ?;
      ''',
      [
        updatedMunicipality.name,
        updatedMunicipality.geoJsonFileName,
        updatedMunicipality.geoJsonPath,
        updatedMunicipality.geoJsonContent,
        updatedMunicipality.parcelCount,
        updatedMunicipality.isDeleted ? 1 : 0,
        now.millisecondsSinceEpoch,
        deletedAtMillis,
        municipalityId,
      ],
    );

    _enqueueSync(
      database,
      entityType: 'municipality',
      entityId: municipalityId,
      operation: 'upsert',
      now: now,
    );
  }

  Future<List<Municipality>> loadActiveMunicipalities() async {
    final municipalities = await loadMunicipalities();

    return municipalities
        .where((municipality) => !municipality.isDeleted)
        .toList(growable: false);
  }

  Future<Municipality?> loadMunicipalityById(String municipalityId) async {
    final database = await _db.connection;
    _ensureMunicipalityColumns(database);
    return _findMunicipalityById(database, municipalityId);
  }

  Future<List<MunicipalitySyncItem>> loadPendingMunicipalitySyncItems() async {
    final database = await _db.connection;
    final rows = database.select(
      '''
      SELECT id, entity_id, operation
      FROM sync_queue_items
      WHERE entity_type = 'municipality' AND status = 'pending'
      ORDER BY created_at_millis ASC, id ASC;
      ''',
    );

    return rows.map((row) {
      return MunicipalitySyncItem(
        id: row['id'] as int,
        municipalityId: row['entity_id'] as String,
        operation: row['operation'] as String,
      );
    }).toList(growable: false);
  }

  Future<void> markMunicipalitySynced(String municipalityId) async {
    final database = await _db.connection;
    database.execute(
      '''
      UPDATE local_municipalities
      SET sync_status = 'synced',
          updated_at_millis = ?
      WHERE id = ?;
      ''',
      [DateTime.now().millisecondsSinceEpoch, municipalityId],
    );
  }

  Future<void> markSyncItemSynced(int syncItemId) async {
    final database = await _db.connection;
    database.execute(
      '''
      UPDATE sync_queue_items
      SET status = 'synced',
          updated_at_millis = ?
      WHERE id = ?;
      ''',
      [DateTime.now().millisecondsSinceEpoch, syncItemId],
    );
  }

  Future<void> markSyncItemFailed(int syncItemId, Object error) async {
    final database = await _db.connection;
    database.execute(
      '''
      UPDATE sync_queue_items
      SET attempts = attempts + 1,
          last_error = ?,
          updated_at_millis = ?
      WHERE id = ?;
      ''',
      [
        error.toString(),
        DateTime.now().millisecondsSinceEpoch,
        syncItemId,
      ],
    );
  }

  Future<void> deleteMunicipalityPermanently(String municipalityId) async {
    final database = await _db.connection;
    _ensureMunicipalityColumns(database);
    final currentMunicipality = _findMunicipalityById(
      database,
      municipalityId,
    );
    if (currentMunicipality == null) {
      return;
    }

    final now = DateTime.now();
    final entityKey = '$municipalityId|%';
    database.execute('BEGIN TRANSACTION;');
    try {
      database.execute(
        '''
        DELETE FROM sync_queue_items
        WHERE entity_id = ?
           OR entity_id LIKE ?;
        ''',
        [municipalityId, entityKey],
      );
      database.execute(
        'DELETE FROM field_photo_facade_photos WHERE municipality_id = ?;',
        [municipalityId],
      );
      database.execute(
        'DELETE FROM field_photo_parcel_states WHERE municipality_id = ?;',
        [municipalityId],
      );
      database.execute(
        'DELETE FROM field_photo_cartography_downloads WHERE municipality_id = ?;',
        [municipalityId],
      );
      database.execute(
        'DELETE FROM field_photo_map_states WHERE municipality_id = ?;',
        [municipalityId],
      );
      database.execute(
        'DELETE FROM field_photos WHERE municipality_id = ?;',
        [municipalityId],
      );
      database.execute(
        'DELETE FROM local_municipalities WHERE id = ?;',
        [municipalityId],
      );

      _enqueueSync(
        database,
        entityType: 'municipality',
        entityId: municipalityId,
        operation: 'delete',
        now: now,
      );
      database.execute('COMMIT;');
    } catch (_) {
      database.execute('ROLLBACK;');
      rethrow;
    }

    try {
      await _deleteMunicipalityFiles(municipalityId);
    } catch (_) {
      // Database cleanup should not be rolled back if local files are already gone
      // or the platform file provider is unavailable.
    }
  }

  Municipality? _findMunicipalityById(Database database, String id) {
    final rows = database.select(
      '''
      SELECT *
      FROM local_municipalities
      WHERE id = ?
      LIMIT 1;
      ''',
      [id],
    );

    if (rows.isEmpty) {
      return null;
    }

    return _municipalityFromRow(rows.single);
  }

  void _upsertMunicipality(
    Database database,
    Municipality municipality, {
    required DateTime now,
  }) {
    final id = municipality.id ?? _createLocalId();
    final createdAt = municipality.createdAt ?? now;
    final updatedAt = municipality.updatedAt ?? now;

    database.execute(
      '''
      INSERT OR REPLACE INTO local_municipalities (
        id,
        name,
        geo_json_file_name,
        geo_json_path,
        geo_json_content,
        parcel_count,
        is_deleted,
        sync_status,
        remote_id,
        created_at_millis,
        updated_at_millis,
        deleted_at_millis
      ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?);
      ''',
      [
        id,
        municipality.name,
        municipality.geoJsonFileName,
        municipality.geoJsonPath,
        municipality.geoJsonContent,
        municipality.parcelCount,
        municipality.isDeleted ? 1 : 0,
        municipality.syncStatus,
        municipality.remoteId,
        createdAt.millisecondsSinceEpoch,
        updatedAt.millisecondsSinceEpoch,
        municipality.deletedAt?.millisecondsSinceEpoch,
      ],
    );
  }

  Municipality _municipalityFromRow(Row row) {
    final deletedAtMillis = row['deleted_at_millis'] as int?;

    return Municipality(
      id: row['id'] as String,
      name: row['name'] as String,
      geoJsonFileName: row['geo_json_file_name'] as String,
      geoJsonPath: row['geo_json_path'] as String?,
      geoJsonContent: row['geo_json_content'] as String?,
      parcelCount: row['parcel_count'] as int,
      isDeleted: (row['is_deleted'] as int) == 1,
      syncStatus: row['sync_status'] as String,
      remoteId: row['remote_id'] as String?,
      createdAt: DateTime.fromMillisecondsSinceEpoch(
        row['created_at_millis'] as int,
      ),
      updatedAt: DateTime.fromMillisecondsSinceEpoch(
        row['updated_at_millis'] as int,
      ),
      deletedAt: deletedAtMillis == null
          ? null
          : DateTime.fromMillisecondsSinceEpoch(deletedAtMillis),
    );
  }

  void _enqueueSync(
    Database database, {
    required String entityType,
    required String entityId,
    required String operation,
    required DateTime now,
  }) {
    database.execute(
      '''
      INSERT INTO sync_queue_items (
        entity_type,
        entity_id,
        operation,
        created_at_millis,
        updated_at_millis
      ) VALUES (?, ?, ?, ?, ?);
      ''',
      [
        entityType,
        entityId,
        operation,
        now.millisecondsSinceEpoch,
        now.millisecondsSinceEpoch,
      ],
    );
  }

  void _ensureMunicipalityColumns(Database database) {
    final columns = database.select('PRAGMA table_info(local_municipalities);');
    final columnNames = columns.map((row) => row['name'] as String).toSet();
    if (!columnNames.contains('geo_json_content')) {
      database.execute(
        'ALTER TABLE local_municipalities ADD COLUMN geo_json_content TEXT;',
      );
    }
  }

  String _createLocalId() {
    _localIdCounter += 1;
    return 'local_${DateTime.now().microsecondsSinceEpoch}_$_localIdCounter';
  }

  Future<void> _deleteMunicipalityFiles(String municipalityId) async {
    final directory = await getApplicationDocumentsDirectory();
    final safeMunicipalityId = _safeFilePart(municipalityId);
    final directories = [
      path.join(directory.path, 'field_photo_facades', safeMunicipalityId),
      path.join(directory.path, 'field_photo_cartography', safeMunicipalityId),
      path.join(directory.path, 'field_photos', safeMunicipalityId),
    ];

    for (final directoryPath in directories) {
      final target = Directory(directoryPath);
      if (await target.exists()) {
        await target.delete(recursive: true);
      }
    }
  }

  String _safeFilePart(String value) {
    return value.trim().replaceAll(RegExp(r'[^A-Za-z0-9_-]+'), '_');
  }
}
