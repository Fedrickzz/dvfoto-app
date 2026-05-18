import 'package:flutter_test/flutter_test.dart';

import 'package:dvfoto_app/core/database/app_database.dart';
import 'package:dvfoto_app/features/foto_campo/data/field_photo_parcel_state_store.dart';

import '../../../helpers/test_app.dart';

void main() {
  setUpTestDatabase();

  test('field photo parcel viewed state is saved locally', () async {
    const store = FieldPhotoParcelStateStore();

    await store.saveViewedState(
      municipalityId: 'alcala',
      parcelId: '1234567TG4413S',
      refcat: '1234567TG4413S',
      isNotViewed: true,
      updatedBy: 'ana',
    );

    final savedState = await store.loadState(municipalityId: 'alcala');

    expect(savedState.notViewedParcelIds, contains('1234567TG4413S'));

    await store.saveViewedState(
      municipalityId: 'alcala',
      parcelId: '1234567TG4413S',
      refcat: '1234567TG4413S',
      isNotViewed: false,
      updatedBy: 'ana',
    );

    final updatedState = await store.loadState(municipalityId: 'alcala');

    expect(updatedState.notViewedParcelIds, isNot(contains('1234567TG4413S')));
  });

  test('viewed state changes are queued for sync', () async {
    const store = FieldPhotoParcelStateStore();

    await store.saveViewedState(
      municipalityId: 'alcala',
      parcelId: '1234567TG4413S',
      refcat: '1234567TG4413S',
      isNotViewed: true,
      updatedBy: 'ana',
    );

    final pendingItems = await store.loadPendingViewedStateSyncItems(
      municipalityId: 'alcala',
    );

    expect(pendingItems, hasLength(1));
    expect(pendingItems.single.municipalityId, 'alcala');
    expect(pendingItems.single.parcelId, '1234567TG4413S');
    expect(pendingItems.single.refcat, '1234567TG4413S');
    expect(pendingItems.single.isNotViewed, isTrue);
    expect(pendingItems.single.updatedBy, 'ana');

    await store.markViewedStateSynced(
      municipalityId: 'alcala',
      parcelId: '1234567TG4413S',
    );
    await store.markViewedStateSyncItemSynced(pendingItems.single.id);

    final remainingItems = await store.loadPendingViewedStateSyncItems(
      municipalityId: 'alcala',
    );

    expect(remainingItems, isEmpty);
  });

  test('remote viewed state cache does not queue another sync', () async {
    const store = FieldPhotoParcelStateStore();

    await store.saveViewedState(
      municipalityId: 'alcala',
      parcelId: '1234567TG4413S',
      refcat: '1234567TG4413S',
      isNotViewed: true,
      updatedBy: 'bea',
      enqueueSync: false,
      syncStatus: 'synced',
    );

    final savedState = await store.loadState(municipalityId: 'alcala');
    final pendingItems = await store.loadPendingViewedStateSyncItems(
      municipalityId: 'alcala',
    );

    expect(savedState.notViewedParcelIds, contains('1234567TG4413S'));
    expect(pendingItems, isEmpty);
  });

  test('parcel photo state changes are queued for sync', () async {
    const store = FieldPhotoParcelStateStore();

    await store.saveParcelPhotoState(
      municipalityId: 'alcala',
      parcelId: '1234567TG4413S',
      refcat: '1234567TG4413S',
      hasRemotePhotos: true,
      localPhotoCount: 2,
      updatedBy: 'ana',
    );

    final savedState = await store.loadState(municipalityId: 'alcala');
    final pendingItems = await store.loadPendingPhotoStateSyncItems(
      municipalityId: 'alcala',
    );

    expect(savedState.remotePhotoParcelIds, contains('1234567TG4413S'));
    expect(pendingItems, hasLength(1));
    expect(pendingItems.single.municipalityId, 'alcala');
    expect(pendingItems.single.parcelId, '1234567TG4413S');
    expect(pendingItems.single.localPhotoCount, 2);

    await store.markPhotoStateSynced(
      municipalityId: 'alcala',
      parcelId: '1234567TG4413S',
    );
    await store.markPhotoStateSyncItemSynced(pendingItems.single.id);

    final remainingItems = await store.loadPendingPhotoStateSyncItems(
      municipalityId: 'alcala',
    );

    expect(remainingItems, isEmpty);
  });

  test('remote parcel photo cache does not queue another sync', () async {
    const store = FieldPhotoParcelStateStore();

    await store.saveParcelPhotoState(
      municipalityId: 'alcala',
      parcelId: '1234567TG4413S',
      refcat: '1234567TG4413S',
      hasRemotePhotos: true,
      localPhotoCount: 0,
      updatedBy: 'bea',
      enqueueSync: false,
      photoSyncStatus: 'synced',
    );

    final savedState = await store.loadState(municipalityId: 'alcala');
    final pendingItems = await store.loadPendingPhotoStateSyncItems(
      municipalityId: 'alcala',
    );

    expect(savedState.remotePhotoParcelIds, contains('1234567TG4413S'));
    expect(pendingItems, isEmpty);
  });

  test('viewed state updates keep cached parcel photo state', () async {
    const store = FieldPhotoParcelStateStore();

    await store.saveParcelPhotoState(
      municipalityId: 'alcala',
      parcelId: '1234567TG4413S',
      refcat: '1234567TG4413S',
      hasRemotePhotos: true,
      localPhotoCount: 0,
      updatedBy: 'bea',
      enqueueSync: false,
      photoSyncStatus: 'synced',
    );
    await store.saveViewedState(
      municipalityId: 'alcala',
      parcelId: '1234567TG4413S',
      refcat: '1234567TG4413S',
      isNotViewed: true,
      updatedBy: 'ana',
    );

    final savedState = await store.loadState(municipalityId: 'alcala');

    expect(savedState.notViewedParcelIds, contains('1234567TG4413S'));
    expect(savedState.remotePhotoParcelIds, contains('1234567TG4413S'));
  });

  test('field photo note is saved locally', () async {
    const store = FieldPhotoParcelStateStore();
    final database = await AppDatabase.instance.connection;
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
        'photo_1',
        'alcala',
        '1234567TG4413S',
        '1234567TG4413S',
        'FACHADA',
        'C:\\fotos\\fachada.jpg',
        null,
        null,
        'ana',
        DateTime.now().millisecondsSinceEpoch,
      ],
    );

    await store.updateFacadePhotoNote(
      photoId: 'photo_1',
      note: 'Nota de campo',
    );

    final savedState = await store.loadState(municipalityId: 'alcala');
    final savedPhoto = savedState.facadePhotosByParcelId['1234567TG4413S']
        ?.single;

    expect(savedPhoto?.fieldNote, 'Nota de campo');
    expect(savedPhoto?.createdBy, 'ana');
  });
}
