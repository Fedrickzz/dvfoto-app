import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

import 'package:dvfoto_app/core/database/app_database.dart';
import 'package:dvfoto_app/features/gestion/municipalities/data/municipality_local_store.dart';
import 'package:dvfoto_app/features/gestion/municipalities/domain/municipality.dart';

import '../../../../helpers/test_app.dart';

void main() {
  setUpTestDatabase();
  late _FakePathProviderPlatform pathProvider;

  setUp(() {
    pathProvider = _FakePathProviderPlatform();
    PathProviderPlatform.instance = pathProvider;
  });

  test('municipalities are saved in local storage', () async {
    const store = MunicipalityLocalStore();
    const municipality = Municipality(
      name: 'Alcala de Guadaira',
      geoJsonFileName: 'parcelas.geojson',
      geoJsonPath: 'C:\\datos\\parcelas.geojson',
      geoJsonContent: '{"type":"FeatureCollection","features":[]}',
      parcelCount: 12,
    );

    await store.saveMunicipalities([municipality]);
    final savedMunicipalities = await store.loadMunicipalities();

    expect(savedMunicipalities, hasLength(1));
    expect(savedMunicipalities.single.name, municipality.name);
    expect(
      savedMunicipalities.single.geoJsonFileName,
      municipality.geoJsonFileName,
    );
    expect(savedMunicipalities.single.geoJsonPath, municipality.geoJsonPath);
    expect(
      savedMunicipalities.single.geoJsonContent,
      municipality.geoJsonContent,
    );
    expect(savedMunicipalities.single.parcelCount, municipality.parcelCount);
  });

  test('synced refresh keeps pending offline municipalities', () async {
    const store = MunicipalityLocalStore();
    final pendingMunicipality = await store.createMunicipality(
      const Municipality(
        name: 'Blanes',
        geoJsonFileName: 'blanes.geojson',
        geoJsonContent: '{"type":"FeatureCollection","features":[]}',
        parcelCount: 1,
      ),
    );

    await store.replaceSyncedMunicipalities([
      const Municipality(
        id: 'remote-girona',
        name: 'Girona',
        geoJsonFileName: 'girona.geojson',
        geoJsonContent: '{"type":"FeatureCollection","features":[]}',
        parcelCount: 2,
        syncStatus: 'synced',
      ),
    ]);

    final savedMunicipalities = await store.loadMunicipalities();

    expect(savedMunicipalities.map((municipality) => municipality.name), [
      'Blanes',
      'Girona',
    ]);
    expect(
      savedMunicipalities
          .singleWhere((municipality) => municipality.id == pendingMunicipality.id)
          .syncStatus,
      'pending',
    );
  });

  test('municipality sync queue items can be completed', () async {
    const store = MunicipalityLocalStore();
    final municipality = await store.createMunicipality(
      const Municipality(
        name: 'Tossa de Mar',
        geoJsonFileName: 'tossa.geojson',
      ),
    );

    final pendingItems = await store.loadPendingMunicipalitySyncItems();

    expect(pendingItems, hasLength(1));
    expect(pendingItems.single.municipalityId, municipality.id);
    expect(pendingItems.single.operation, 'upsert');

    await store.markMunicipalitySynced(municipality.id ?? '');
    await store.markSyncItemSynced(pendingItems.single.id);

    final syncedMunicipality = await store.loadMunicipalityById(
      municipality.id ?? '',
    );
    final remainingItems = await store.loadPendingMunicipalitySyncItems();

    expect(syncedMunicipality?.syncStatus, 'synced');
    expect(remainingItems, isEmpty);
  });

  test('permanent delete removes local related data and files', () async {
    const store = MunicipalityLocalStore();
    final municipality = await store.createMunicipality(
      const Municipality(
        id: 'alcala',
        name: 'Alcala',
        geoJsonFileName: 'alcala.geojson',
      ),
    );
    final database = await AppDatabase.instance.connection;
    database.execute(
      '''
      INSERT INTO field_photo_parcel_states (
        municipality_id,
        parcel_id,
        refcat,
        is_not_viewed,
        updated_by,
        updated_at_millis
      ) VALUES (?, ?, ?, ?, ?, ?);
      ''',
      [
        municipality.id,
        'parcel-1',
        'parcel-1',
        1,
        'ana',
        DateTime.now().millisecondsSinceEpoch,
      ],
    );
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
        'photo-1',
        municipality.id,
        'parcel-1',
        'parcel-1',
        'FACHADA',
        'unused.jpg',
        null,
        null,
        'ana',
        DateTime.now().millisecondsSinceEpoch,
      ],
    );
    database.execute(
      '''
      INSERT INTO field_photo_map_states (
        username,
        municipality_id,
        center_latitude,
        center_longitude,
        zoom,
        updated_at_millis
      ) VALUES (?, ?, ?, ?, ?, ?);
      ''',
      ['ana', municipality.id, 41.0, 2.0, 18.0, 1],
    );
    database.execute(
      '''
      INSERT INTO field_photo_cartography_downloads (
        municipality_id,
        layer,
        zoom,
        downloaded_at_millis
      ) VALUES (?, ?, ?, ?);
      ''',
      [municipality.id, 'icgc', 18, 1],
    );
    final facadeDirectory = pathProvider.directory(
      'field_photo_facades',
      'alcala',
    );
    final cartographyDirectory = pathProvider.directory(
      'field_photo_cartography',
      'alcala',
    );
    await facadeDirectory.create(recursive: true);
    await cartographyDirectory.create(recursive: true);

    await store.deleteMunicipalityPermanently(municipality.id ?? '');

    expect(await store.loadMunicipalities(), isEmpty);
    expect(
      database.select(
        'SELECT * FROM field_photo_parcel_states WHERE municipality_id = ?;',
        [municipality.id],
      ),
      isEmpty,
    );
    expect(
      database.select(
        'SELECT * FROM field_photo_facade_photos WHERE municipality_id = ?;',
        [municipality.id],
      ),
      isEmpty,
    );
    expect(
      database.select(
        'SELECT * FROM field_photo_map_states WHERE municipality_id = ?;',
        [municipality.id],
      ),
      isEmpty,
    );
    expect(
      database.select(
        'SELECT * FROM field_photo_cartography_downloads WHERE municipality_id = ?;',
        [municipality.id],
      ),
      isEmpty,
    );
    expect(await facadeDirectory.exists(), isFalse);
    expect(await cartographyDirectory.exists(), isFalse);
  });
}

class _FakePathProviderPlatform extends PathProviderPlatform {
  _FakePathProviderPlatform();

  final _root = Directory.systemTemp.createTempSync(
    'dvfoto_municipality_store_test_',
  );

  Directory directory(String first, [String? second]) {
    if (second == null) {
      return Directory(path.join(_root.path, first));
    }
    return Directory(path.join(_root.path, first, second));
  }

  @override
  Future<String?> getApplicationDocumentsPath() async => _root.path;
}
