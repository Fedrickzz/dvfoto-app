import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';

import 'package:dvfoto_app/features/foto_campo/data/field_photo_cartography_cache_service.dart';
import 'package:dvfoto_app/features/foto_campo/data/field_photo_parcel_state_store.dart';
import 'package:dvfoto_app/features/gestion/municipalities/data/municipality_local_store.dart';
import 'package:dvfoto_app/features/gestion/municipalities/domain/municipality.dart';
import 'package:dvfoto_app/features/gestion/municipalities/domain/municipality_repository.dart';

class FirebaseMunicipalityRepository implements MunicipalityRepository {
  const FirebaseMunicipalityRepository({
    this.localStore = const MunicipalityLocalStore(),
    this.parcelStateStore = const FieldPhotoParcelStateStore(),
    this.cartographyCacheService = const FieldPhotoCartographyCacheService(),
    FirebaseFirestore? firestore,
  }) : _firestore = firestore;

  static const _geoJsonChunkSize = 700000;

  final MunicipalityLocalStore localStore;
  final FieldPhotoParcelStateStore parcelStateStore;
  final FieldPhotoCartographyCacheService cartographyCacheService;
  final FirebaseFirestore? _firestore;

  bool get _isRemoteAvailable =>
      Firebase.apps.isNotEmpty && FirebaseAuth.instance.currentUser != null;

  FirebaseFirestore get _db => _firestore ?? FirebaseFirestore.instance;

  @override
  Future<List<Municipality>> loadMunicipalities() async {
    if (!_isRemoteAvailable) {
      return localStore.loadMunicipalities();
    }

    try {
      await _syncPendingLocalChanges();
      final snapshot = await _collection().orderBy('name').get();
      final municipalities = <Municipality>[];
      for (final document in snapshot.docs) {
        municipalities.add(await _municipalityFromDocument(document));
      }
      await localStore.replaceSyncedMunicipalities(municipalities);
      return localStore.loadMunicipalities();
    } catch (_) {
      return localStore.loadMunicipalities();
    }
  }

  @override
  Stream<List<Municipality>> watchMunicipalities() async* {
    yield await localStore.loadMunicipalities();

    if (!_isRemoteAvailable) {
      return;
    }

    await _syncPendingLocalChanges();
    await for (final snapshot in _collection().orderBy('name').snapshots()) {
      final municipalities = <Municipality>[];
      for (final document in snapshot.docs) {
        municipalities.add(await _municipalityFromDocument(document));
      }
      await localStore.replaceSyncedMunicipalities(municipalities);
      yield await localStore.loadMunicipalities();
    }
  }

  @override
  Future<List<Municipality>> loadActiveMunicipalities() async {
    final municipalities = await loadMunicipalities();
    return municipalities
        .where((municipality) => !municipality.isDeleted)
        .toList(growable: false);
  }

  @override
  Stream<List<Municipality>> watchActiveMunicipalities() {
    return watchMunicipalities().map((municipalities) {
      return municipalities
          .where((municipality) => !municipality.isDeleted)
          .toList(growable: false);
    });
  }

  @override
  Future<Municipality> createMunicipality(Municipality municipality) async {
    final savedMunicipality = await localStore.createMunicipality(municipality);

    if (_isRemoteAvailable) {
      try {
        await _upsertRemoteMunicipality(savedMunicipality);
        await localStore.markMunicipalitySynced(savedMunicipality.id ?? '');
        return savedMunicipality.copyWith(syncStatus: 'synced');
      } catch (_) {
        return savedMunicipality.copyWith(syncStatus: 'pending');
      }
    }

    return savedMunicipality;
  }

  @override
  Future<void> saveMunicipalities(List<Municipality> municipalities) async {
    await localStore.saveMunicipalities(municipalities);
    if (!_isRemoteAvailable) {
      return;
    }

    for (final municipality in municipalities) {
      try {
        await _upsertRemoteMunicipality(municipality);
        await localStore.markMunicipalitySynced(municipality.id ?? '');
      } catch (_) {
        // The local copy is already stored; it will be retried on the next load.
      }
    }
  }

  @override
  Future<void> updateMunicipality({
    required String municipalityId,
    required Municipality updatedMunicipality,
  }) async {
    await localStore.updateMunicipality(
      municipalityId: municipalityId,
      updatedMunicipality: updatedMunicipality,
    );

    if (!_isRemoteAvailable) {
      return;
    }

    try {
      await _upsertRemoteMunicipality(
        updatedMunicipality.copyWith(id: municipalityId),
      );
      await localStore.markMunicipalitySynced(municipalityId);
    } catch (_) {
      // Keep the SQLite change as pending so the app remains usable offline.
    }
  }

  @override
  Future<void> deleteMunicipalityPermanently(String municipalityId) async {
    if (_isRemoteAvailable) {
      try {
        await cartographyCacheService.deleteMunicipalityCache(municipalityId);
      } catch (_) {
        // The municipality deletion should still work if cache cleanup fails.
      }
    }

    await localStore.deleteMunicipalityPermanently(municipalityId);

    if (!_isRemoteAvailable) {
      return;
    }

    unawaited(_deleteRemoteMunicipality(municipalityId).catchError((_) {}));
  }

  Future<void> _syncPendingLocalChanges() async {
    final items = await localStore.loadPendingMunicipalitySyncItems();
    for (final item in items) {
      try {
        if (item.operation == 'delete') {
          await _deleteRemoteMunicipality(item.municipalityId);
          await localStore.markSyncItemSynced(item.id);
          continue;
        }

        final municipality = await localStore.loadMunicipalityById(
          item.municipalityId,
        );
        if (municipality == null) {
          await localStore.markSyncItemSynced(item.id);
          continue;
        }

        await _upsertRemoteMunicipality(municipality);
        await localStore.markMunicipalitySynced(item.municipalityId);
        await localStore.markSyncItemSynced(item.id);
      } catch (error) {
        await localStore.markSyncItemFailed(item.id, error);
      }
    }
  }

  Future<void> _deleteRemoteMunicipality(String municipalityId) async {
    await _deleteCollection(_chunksCollection(municipalityId));
    await _deleteCollection(_parcelStatesCollection(municipalityId));
    await _collection().doc(municipalityId).delete();
  }

  Future<void> _upsertRemoteMunicipality(Municipality municipality) async {
    final id = municipality.id;
    if (id == null || id.trim().isEmpty) {
      return;
    }

    await _collection().doc(id).set({
      'name': municipality.name,
      'geo_json_file_name': municipality.geoJsonFileName,
      'geo_json_path': municipality.geoJsonPath,
      'parcel_count': municipality.parcelCount,
      'is_deleted': municipality.isDeleted,
      'sync_status': 'synced',
      'remote_id': municipality.remoteId,
      'created_at_millis': municipality.createdAt?.millisecondsSinceEpoch,
      'updated_at_millis':
          municipality.updatedAt?.millisecondsSinceEpoch ??
          DateTime.now().millisecondsSinceEpoch,
      'deleted_at_millis': municipality.deletedAt?.millisecondsSinceEpoch,
      'updated_at': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));

    await _saveGeoJsonChunks(id, municipality.geoJsonContent);
  }

  Future<void> _saveGeoJsonChunks(
    String municipalityId,
    String? content,
  ) async {
    if (content == null) {
      return;
    }

    final chunksCollection = _chunksCollection(municipalityId);
    final oldChunks = await chunksCollection.get();
    var batch = _db.batch();
    var operationCount = 0;
    for (final chunk in oldChunks.docs) {
      batch.delete(chunk.reference);
      operationCount += 1;
      if (operationCount == 450) {
        await batch.commit();
        batch = _db.batch();
        operationCount = 0;
      }
    }

    final chunkCount = (content.length / _geoJsonChunkSize).ceil();
    for (var index = 0; index < chunkCount; index += 1) {
      final start = index * _geoJsonChunkSize;
      final end = start + _geoJsonChunkSize > content.length
          ? content.length
          : start + _geoJsonChunkSize;
      batch.set(chunksCollection.doc(index.toString().padLeft(6, '0')), {
        'index': index,
        'content': content.substring(start, end),
      });
      operationCount += 1;
      if (operationCount == 450) {
        await batch.commit();
        batch = _db.batch();
        operationCount = 0;
      }
    }

    if (operationCount > 0) {
      await batch.commit();
    }
  }

  Future<Municipality> _municipalityFromDocument(
    QueryDocumentSnapshot<Map<String, dynamic>> document,
  ) async {
    final data = document.data();
    final geoJsonContent = await _loadGeoJsonContent(document.id);

    return Municipality(
      id: document.id,
      name: data['name'] as String? ?? '',
      geoJsonFileName: data['geo_json_file_name'] as String? ?? 'map.geojson',
      geoJsonPath: data['geo_json_path'] as String?,
      geoJsonContent: geoJsonContent,
      parcelCount: data['parcel_count'] as int? ?? 0,
      isDeleted: data['is_deleted'] as bool? ?? false,
      syncStatus: data['sync_status'] as String? ?? 'synced',
      remoteId: data['remote_id'] as String?,
      createdAt: _dateFromMillis(data['created_at_millis']),
      updatedAt: _dateFromMillis(data['updated_at_millis']),
      deletedAt: _dateFromMillis(data['deleted_at_millis']),
    );
  }

  Future<String?> _loadGeoJsonContent(String municipalityId) async {
    final chunks = await _chunksCollection(
      municipalityId,
    ).orderBy('index').get();
    if (chunks.docs.isEmpty) {
      return null;
    }

    final buffer = StringBuffer();
    for (final chunk in chunks.docs) {
      buffer.write(chunk.data()['content'] as String? ?? '');
    }
    return buffer.toString();
  }

  DateTime? _dateFromMillis(Object? value) {
    if (value is int) {
      return DateTime.fromMillisecondsSinceEpoch(value);
    }
    return null;
  }

  CollectionReference<Map<String, dynamic>> _collection() {
    return _db.collection('municipalities');
  }

  CollectionReference<Map<String, dynamic>> _chunksCollection(
    String municipalityId,
  ) {
    return _collection().doc(municipalityId).collection('geojson_chunks');
  }

  CollectionReference<Map<String, dynamic>> _parcelStatesCollection(
    String municipalityId,
  ) {
    return _collection().doc(municipalityId).collection('parcel_states');
  }

  Future<void> _deleteCollection(
    CollectionReference<Map<String, dynamic>> collection,
  ) async {
    while (true) {
      final snapshot = await collection.limit(450).get();
      if (snapshot.docs.isEmpty) {
        return;
      }

      final batch = _db.batch();
      for (final document in snapshot.docs) {
        batch.delete(document.reference);
      }
      await batch.commit();
    }
  }
}
