import 'dart:io';
import 'dart:typed_data';

import 'package:image/image.dart' as img;
import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';
import 'package:sqlite3/sqlite3.dart';

import 'package:dvfoto_app/core/database/app_database.dart';

class FieldPhotoParcelLocalState {
  const FieldPhotoParcelLocalState({
    required this.notViewedParcelIds,
    required this.remotePhotoParcelIds,
    required this.facadePhotosByParcelId,
  });

  final Set<String> notViewedParcelIds;
  final Set<String> remotePhotoParcelIds;
  final Map<String, List<LocalFacadePhoto>> facadePhotosByParcelId;
}

class FieldPhotoParcelViewedStateSyncItem {
  const FieldPhotoParcelViewedStateSyncItem({
    required this.id,
    required this.municipalityId,
    required this.parcelId,
    required this.refcat,
    required this.isNotViewed,
    required this.updatedBy,
  });

  final int id;
  final String municipalityId;
  final String parcelId;
  final String refcat;
  final bool isNotViewed;
  final String updatedBy;
}

class FieldPhotoParcelPhotoStateSyncItem {
  const FieldPhotoParcelPhotoStateSyncItem({
    required this.id,
    required this.municipalityId,
    required this.parcelId,
    required this.refcat,
    required this.localPhotoCount,
    required this.updatedBy,
  });

  final int id;
  final String municipalityId;
  final String parcelId;
  final String refcat;
  final int localPhotoCount;
  final String updatedBy;
}

class LocalFacadePhoto {
  const LocalFacadePhoto({
    required this.id,
    required this.parcelId,
    required this.refcat,
    required this.name,
    required this.localFilePath,
    required this.thumbnailFilePath,
    required this.createdBy,
    this.driveFileId,
    this.driveName,
    this.driveWebViewLink,
    this.fieldNote,
  });

  final String id;
  final String parcelId;
  final String refcat;
  final String name;
  final String localFilePath;
  final String? thumbnailFilePath;
  final String createdBy;
  final String? driveFileId;
  final String? driveName;
  final String? driveWebViewLink;
  final String? fieldNote;

  bool get isUploadedToDrive => driveFileId?.trim().isNotEmpty == true;

  LocalFacadePhoto copyWith({
    String? name,
    String? driveFileId,
    String? driveName,
    String? driveWebViewLink,
    String? fieldNote,
  }) {
    return LocalFacadePhoto(
      id: id,
      parcelId: parcelId,
      refcat: refcat,
      name: name ?? this.name,
      localFilePath: localFilePath,
      thumbnailFilePath: thumbnailFilePath,
      createdBy: createdBy,
      driveFileId: driveFileId ?? this.driveFileId,
      driveName: driveName ?? this.driveName,
      driveWebViewLink: driveWebViewLink ?? this.driveWebViewLink,
      fieldNote: fieldNote ?? this.fieldNote,
    );
  }
}

class FieldPhotoParcelStateStore {
  const FieldPhotoParcelStateStore({AppDatabase? database})
    : _database = database;

  final AppDatabase? _database;

  AppDatabase get _db => _database ?? AppDatabase.instance;

  Future<FieldPhotoParcelLocalState> loadState({
    required String municipalityId,
  }) async {
    final database = await _db.connection;
    _ensureParcelStateColumns(database);
    _ensureFacadePhotoColumns(database);
    final stateRows = database.select(
      '''
      SELECT parcel_id
      FROM field_photo_parcel_states
      WHERE municipality_id = ? AND is_not_viewed = 1;
      ''',
      [municipalityId],
    );
    final remotePhotoRows = database.select(
      '''
      SELECT parcel_id
      FROM field_photo_parcel_states
      WHERE municipality_id = ? AND has_remote_photos = 1;
      ''',
      [municipalityId],
    );
    final photoRows = database.select(
      '''
      SELECT
        id,
        parcel_id,
        refcat,
        name,
        local_file_path,
        thumbnail_file_path,
        field_note,
        created_by,
        drive_file_id,
        drive_name,
        drive_web_view_link
      FROM field_photo_facade_photos
      WHERE municipality_id = ?
      ORDER BY created_at_millis ASC;
      ''',
      [municipalityId],
    );

    final photosByParcelId = <String, List<LocalFacadePhoto>>{};
    for (final row in photoRows) {
      final parcelId = row['parcel_id'] as String;
      photosByParcelId.putIfAbsent(parcelId, () => <LocalFacadePhoto>[]).add(
        LocalFacadePhoto(
          id: row['id'] as String,
          parcelId: parcelId,
          refcat: row['refcat'] as String? ?? '',
          name: row['name'] as String,
          localFilePath: row['local_file_path'] as String,
          thumbnailFilePath: row['thumbnail_file_path'] as String?,
          createdBy: row['created_by'] as String? ?? '',
          driveFileId: row['drive_file_id'] as String?,
          driveName: row['drive_name'] as String?,
          driveWebViewLink: row['drive_web_view_link'] as String?,
          fieldNote: row['field_note'] as String?,
        ),
      );
    }
    for (final photos in photosByParcelId.values) {
      photos.sort(_compareFacadePhotosByName);
    }

    return FieldPhotoParcelLocalState(
      notViewedParcelIds: stateRows
          .map((row) => row['parcel_id'] as String)
          .toSet(),
      remotePhotoParcelIds: remotePhotoRows
          .map((row) => row['parcel_id'] as String)
          .toSet(),
      facadePhotosByParcelId: photosByParcelId,
    );
  }

  Future<void> saveViewedState({
    required String municipalityId,
    required String parcelId,
    required String refcat,
    required bool isNotViewed,
    required String updatedBy,
    bool enqueueSync = true,
    String syncStatus = 'pending',
  }) async {
    final database = await _db.connection;
    _ensureParcelStateColumns(database);
    final now = DateTime.now();
    database.execute(
      '''
      INSERT INTO field_photo_parcel_states (
        municipality_id,
        parcel_id,
        refcat,
        is_not_viewed,
        updated_by,
        updated_at_millis,
        sync_status
      ) VALUES (?, ?, ?, ?, ?, ?, ?)
      ON CONFLICT(municipality_id, parcel_id) DO UPDATE SET
        refcat = excluded.refcat,
        is_not_viewed = excluded.is_not_viewed,
        updated_by = excluded.updated_by,
        updated_at_millis = excluded.updated_at_millis,
        sync_status = excluded.sync_status;
      ''',
      [
        municipalityId,
        parcelId,
        refcat,
        isNotViewed ? 1 : 0,
        updatedBy,
        now.millisecondsSinceEpoch,
        syncStatus,
      ],
    );

    if (enqueueSync) {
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
          'parcel_viewed_state',
          '$municipalityId|$parcelId',
          'upsert',
          now.millisecondsSinceEpoch,
          now.millisecondsSinceEpoch,
        ],
      );
    }
  }

  Future<void> saveParcelPhotoState({
    required String municipalityId,
    required String parcelId,
    required String refcat,
    required bool hasRemotePhotos,
    required int localPhotoCount,
    required String updatedBy,
    bool enqueueSync = true,
    String photoSyncStatus = 'pending',
  }) async {
    final database = await _db.connection;
    _ensureParcelStateColumns(database);
    final now = DateTime.now();
    database.execute(
      '''
      INSERT INTO field_photo_parcel_states (
        municipality_id,
        parcel_id,
        refcat,
        is_not_viewed,
        updated_by,
        updated_at_millis,
        sync_status,
        has_remote_photos,
        local_photo_count,
        photo_sync_status
      ) VALUES (?, ?, ?, 0, ?, ?, 'synced', ?, ?, ?)
      ON CONFLICT(municipality_id, parcel_id) DO UPDATE SET
        refcat = excluded.refcat,
        updated_by = excluded.updated_by,
        updated_at_millis = excluded.updated_at_millis,
        has_remote_photos = excluded.has_remote_photos,
        local_photo_count = excluded.local_photo_count,
        photo_sync_status = excluded.photo_sync_status;
      ''',
      [
        municipalityId,
        parcelId,
        refcat,
        updatedBy,
        now.millisecondsSinceEpoch,
        hasRemotePhotos ? 1 : 0,
        localPhotoCount.clamp(0, 1 << 31),
        photoSyncStatus,
      ],
    );

    if (enqueueSync) {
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
          'parcel_photo_state',
          '$municipalityId|$parcelId',
          'upsert',
          now.millisecondsSinceEpoch,
          now.millisecondsSinceEpoch,
        ],
      );
    }
  }

  Future<List<FieldPhotoParcelViewedStateSyncItem>>
  loadPendingViewedStateSyncItems({String? municipalityId}) async {
    final database = await _db.connection;
    _ensureParcelStateColumns(database);
    final rows = database.select(
      '''
      SELECT
        sync_queue_items.id AS sync_item_id,
        field_photo_parcel_states.municipality_id,
        field_photo_parcel_states.parcel_id,
        field_photo_parcel_states.refcat,
        field_photo_parcel_states.is_not_viewed,
        field_photo_parcel_states.updated_by
      FROM sync_queue_items
      INNER JOIN field_photo_parcel_states
        ON sync_queue_items.entity_id =
          field_photo_parcel_states.municipality_id || '|' ||
          field_photo_parcel_states.parcel_id
      WHERE sync_queue_items.entity_type = 'parcel_viewed_state'
        AND sync_queue_items.status = 'pending'
        AND (? IS NULL OR field_photo_parcel_states.municipality_id = ?)
      ORDER BY sync_queue_items.created_at_millis ASC,
               sync_queue_items.id ASC;
      ''',
      [municipalityId, municipalityId],
    );

    return rows.map((row) {
      return FieldPhotoParcelViewedStateSyncItem(
        id: row['sync_item_id'] as int,
        municipalityId: row['municipality_id'] as String,
        parcelId: row['parcel_id'] as String,
        refcat: row['refcat'] as String? ?? '',
        isNotViewed: (row['is_not_viewed'] as int) == 1,
        updatedBy: row['updated_by'] as String? ?? '',
      );
    }).toList(growable: false);
  }

  Future<void> markViewedStateSynced({
    required String municipalityId,
    required String parcelId,
  }) async {
    final database = await _db.connection;
    _ensureParcelStateColumns(database);
    database.execute(
      '''
      UPDATE field_photo_parcel_states
      SET sync_status = 'synced'
      WHERE municipality_id = ? AND parcel_id = ?;
      ''',
      [municipalityId, parcelId],
    );
  }

  Future<void> markViewedStateSyncItemSynced(int syncItemId) async {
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

  Future<void> markViewedStateSyncItemFailed(
    int syncItemId,
    Object error,
  ) async {
    final database = await _db.connection;
    database.execute(
      '''
      UPDATE sync_queue_items
      SET attempts = attempts + 1,
          last_error = ?,
          updated_at_millis = ?
      WHERE id = ?;
      ''',
      [error.toString(), DateTime.now().millisecondsSinceEpoch, syncItemId],
    );
  }

  Future<List<FieldPhotoParcelPhotoStateSyncItem>>
  loadPendingPhotoStateSyncItems({String? municipalityId}) async {
    final database = await _db.connection;
    _ensureParcelStateColumns(database);
    final rows = database.select(
      '''
      SELECT
        sync_queue_items.id AS sync_item_id,
        field_photo_parcel_states.municipality_id,
        field_photo_parcel_states.parcel_id,
        field_photo_parcel_states.refcat,
        field_photo_parcel_states.local_photo_count,
        field_photo_parcel_states.updated_by
      FROM sync_queue_items
      INNER JOIN field_photo_parcel_states
        ON sync_queue_items.entity_id =
          field_photo_parcel_states.municipality_id || '|' ||
          field_photo_parcel_states.parcel_id
      WHERE sync_queue_items.entity_type = 'parcel_photo_state'
        AND sync_queue_items.status = 'pending'
        AND (? IS NULL OR field_photo_parcel_states.municipality_id = ?)
      ORDER BY sync_queue_items.created_at_millis ASC,
               sync_queue_items.id ASC;
      ''',
      [municipalityId, municipalityId],
    );

    return rows.map((row) {
      return FieldPhotoParcelPhotoStateSyncItem(
        id: row['sync_item_id'] as int,
        municipalityId: row['municipality_id'] as String,
        parcelId: row['parcel_id'] as String,
        refcat: row['refcat'] as String? ?? '',
        localPhotoCount: row['local_photo_count'] as int? ?? 0,
        updatedBy: row['updated_by'] as String? ?? '',
      );
    }).toList(growable: false);
  }

  Future<void> markPhotoStateSynced({
    required String municipalityId,
    required String parcelId,
  }) async {
    final database = await _db.connection;
    _ensureParcelStateColumns(database);
    database.execute(
      '''
      UPDATE field_photo_parcel_states
      SET photo_sync_status = 'synced'
      WHERE municipality_id = ? AND parcel_id = ?;
      ''',
      [municipalityId, parcelId],
    );
  }

  Future<void> markPhotoStateSyncItemSynced(int syncItemId) async {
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

  Future<void> markPhotoStateSyncItemFailed(
    int syncItemId,
    Object error,
  ) async {
    final database = await _db.connection;
    database.execute(
      '''
      UPDATE sync_queue_items
      SET attempts = attempts + 1,
          last_error = ?,
          updated_at_millis = ?
      WHERE id = ?;
      ''',
      [error.toString(), DateTime.now().millisecondsSinceEpoch, syncItemId],
    );
  }

  Future<LocalFacadePhoto> saveFacadePhoto({
    required String municipalityId,
    required String parcelId,
    required String refcat,
    required String name,
    required Uint8List bytes,
    required String createdBy,
  }) async {
    final safeMunicipalityId = _safeFilePart(municipalityId);
    final safeParcelId = _safeFilePart(parcelId);
    final safeName = _safeFilePart(name);
    final directory = await getApplicationDocumentsDirectory();
    final photosDirectory = Directory(
      path.join(
        directory.path,
        'field_photo_facades',
        safeMunicipalityId,
        safeParcelId,
      ),
    );
    await photosDirectory.create(recursive: true);

    final now = DateTime.now();
    final id = 'photo_${now.microsecondsSinceEpoch}';
    final filePath = path.join(photosDirectory.path, '$safeName.jpg');
    final thumbnailFilePath = path.join(
      photosDirectory.path,
      '${safeName}_thumb.jpg',
    );
    await File(filePath).writeAsBytes(bytes, flush: true);
    await _writeThumbnail(bytes, thumbnailFilePath);

    final database = await _db.connection;
    _ensureFacadePhotoColumns(database);
    database.execute(
      '''
      INSERT INTO field_photo_facade_photos (
        id,
        municipality_id,
        parcel_id,
        refcat,
        name,
        local_file_path,
        thumbnail_file_path,
        field_note,
        created_by,
        created_at_millis
      ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?);
      ''',
      [
        id,
        municipalityId,
        parcelId,
        refcat,
        name,
        filePath,
        thumbnailFilePath,
        null,
        createdBy,
        now.millisecondsSinceEpoch,
      ],
    );

    return LocalFacadePhoto(
      id: id,
      parcelId: parcelId,
      refcat: refcat,
      name: name,
      localFilePath: filePath,
      thumbnailFilePath: thumbnailFilePath,
      createdBy: createdBy,
    );
  }

  Future<void> updateFacadePhotoNote({
    required String photoId,
    required String note,
  }) async {
    final database = await _db.connection;
    _ensureFacadePhotoColumns(database);
    database.execute(
      '''
      UPDATE field_photo_facade_photos
      SET field_note = ?
      WHERE id = ?;
      ''',
      [note, photoId],
    );
  }

  Future<void> markFacadePhotoUploaded({
    required String photoId,
    required String driveFileId,
    required String driveName,
    required String webViewLink,
  }) async {
    final database = await _db.connection;
    _ensureFacadePhotoColumns(database);
    database.execute(
      '''
      UPDATE field_photo_facade_photos
      SET
        drive_file_id = ?,
        drive_name = ?,
        drive_web_view_link = ?
      WHERE id = ?;
      ''',
      [driveFileId, driveName, webViewLink, photoId],
    );
  }

  Future<void> deleteFacadePhoto(LocalFacadePhoto photo) async {
    final database = await _db.connection;
    database.execute(
      'DELETE FROM field_photo_facade_photos WHERE id = ?;',
      [photo.id],
    );

    await _deleteFileIfExists(photo.localFilePath);
    final thumbnailFilePath = photo.thumbnailFilePath;
    if (thumbnailFilePath != null) {
      await _deleteFileIfExists(thumbnailFilePath);
    }
  }

  Future<void> _deleteFileIfExists(String filePath) async {
    final file = File(filePath);
    if (await file.exists()) {
      await file.delete();
    }
  }

  Future<void> _writeThumbnail(Uint8List bytes, String thumbnailFilePath) async {
    final decoded = img.decodeImage(bytes);
    if (decoded == null) {
      await File(thumbnailFilePath).writeAsBytes(bytes, flush: true);
      return;
    }

    final thumbnail = img.copyResize(
      decoded,
      width: decoded.width >= decoded.height ? 420 : null,
      height: decoded.height > decoded.width ? 420 : null,
      interpolation: img.Interpolation.average,
    );
    final encodedThumbnail = img.encodeJpg(thumbnail, quality: 72);
    await File(thumbnailFilePath).writeAsBytes(encodedThumbnail, flush: true);
  }

  Future<void> renameFacadePhotos(List<LocalFacadePhoto> photos) async {
    final database = await _db.connection;
    _ensureFacadePhotoColumns(database);
    database.execute('BEGIN TRANSACTION;');
    try {
      final now = DateTime.now().millisecondsSinceEpoch;
      for (var index = 0; index < photos.length; index += 1) {
        final photo = photos[index];
        database.execute(
          '''
          UPDATE field_photo_facade_photos
          SET name = ?, created_at_millis = ?
          WHERE id = ?;
          ''',
          [photo.name, now + index, photo.id],
        );
      }
      database.execute('COMMIT;');
    } catch (_) {
      database.execute('ROLLBACK;');
      rethrow;
    }
  }

  String _safeFilePart(String value) {
    return value.trim().replaceAll(RegExp(r'[^A-Za-z0-9_-]+'), '_');
  }

  void _ensureFacadePhotoColumns(Database database) {
    final columns = database.select(
      'PRAGMA table_info(field_photo_facade_photos);',
    );
    final columnNames = columns.map((row) => row['name'] as String).toSet();
    if (!columnNames.contains('thumbnail_file_path')) {
      database.execute(
        'ALTER TABLE field_photo_facade_photos ADD COLUMN thumbnail_file_path TEXT;',
      );
    }
    if (!columnNames.contains('field_note')) {
      database.execute(
        'ALTER TABLE field_photo_facade_photos ADD COLUMN field_note TEXT;',
      );
    }
    if (!columnNames.contains('drive_file_id')) {
      database.execute(
        'ALTER TABLE field_photo_facade_photos ADD COLUMN drive_file_id TEXT;',
      );
    }
    if (!columnNames.contains('drive_name')) {
      database.execute(
        'ALTER TABLE field_photo_facade_photos ADD COLUMN drive_name TEXT;',
      );
    }
    if (!columnNames.contains('drive_web_view_link')) {
      database.execute(
        'ALTER TABLE field_photo_facade_photos ADD COLUMN drive_web_view_link TEXT;',
      );
    }
  }

  void _ensureParcelStateColumns(Database database) {
    final columns = database.select(
      'PRAGMA table_info(field_photo_parcel_states);',
    );
    final columnNames = columns.map((row) => row['name'] as String).toSet();
    if (!columnNames.contains('sync_status')) {
      database.execute(
        "ALTER TABLE field_photo_parcel_states ADD COLUMN sync_status TEXT NOT NULL DEFAULT 'pending';",
      );
    }
    if (!columnNames.contains('has_remote_photos')) {
      database.execute(
        'ALTER TABLE field_photo_parcel_states ADD COLUMN has_remote_photos INTEGER NOT NULL DEFAULT 0;',
      );
    }
    if (!columnNames.contains('local_photo_count')) {
      database.execute(
        'ALTER TABLE field_photo_parcel_states ADD COLUMN local_photo_count INTEGER NOT NULL DEFAULT 0;',
      );
    }
    if (!columnNames.contains('photo_sync_status')) {
      database.execute(
        "ALTER TABLE field_photo_parcel_states ADD COLUMN photo_sync_status TEXT NOT NULL DEFAULT 'synced';",
      );
    }
  }

  int _compareFacadePhotosByName(LocalFacadePhoto a, LocalFacadePhoto b) {
    final indexCompare = _facadePhotoNameIndex(
      a.name,
    ).compareTo(_facadePhotoNameIndex(b.name));
    if (indexCompare != 0) {
      return indexCompare;
    }

    return a.name.compareTo(b.name);
  }

  int _facadePhotoNameIndex(String name) {
    final match = RegExp(r'_FOTO_(\d+)$').firstMatch(name.trim());
    if (match == null) {
      return 0;
    }

    return int.tryParse(match.group(1) ?? '') ?? 0;
  }
}
