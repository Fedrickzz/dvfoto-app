import 'package:flutter_test/flutter_test.dart';

import 'package:dvfoto_app/features/foto_campo/data/field_photo_map_state_store.dart';

import '../../../helpers/test_app.dart';

void main() {
  setUpTestDatabase();

  test('field photo map state is saved per user', () async {
    const store = FieldPhotoMapStateStore();

    await store.saveState(
      username: 'ana',
      municipalityId: 'alcala',
      state: const FieldPhotoMapState(
        centerLatitude: 37.33,
        centerLongitude: -5.84,
        zoom: 15,
      ),
    );
    await store.saveState(
      username: 'luis',
      municipalityId: 'alcala',
      state: const FieldPhotoMapState(
        centerLatitude: 40.41,
        centerLongitude: -3.70,
        zoom: 9,
      ),
    );

    final anaState = await store.loadState(
      username: 'ana',
      municipalityId: 'alcala',
    );
    final luisState = await store.loadState(
      username: 'luis',
      municipalityId: 'alcala',
    );

    expect(anaState?.centerLatitude, 37.33);
    expect(anaState?.centerLongitude, -5.84);
    expect(anaState?.zoom, 15);
    expect(luisState?.centerLatitude, 40.41);
    expect(luisState?.centerLongitude, -3.70);
    expect(luisState?.zoom, 9);
  });
}
