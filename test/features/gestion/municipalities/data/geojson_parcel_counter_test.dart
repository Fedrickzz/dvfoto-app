import 'package:flutter_test/flutter_test.dart';

import 'package:dvfoto_app/features/gestion/municipalities/data/geojson_parcel_counter.dart';

void main() {
  test('counts parcels from geojson features', () {
    const geoJson = '''
{
  "type": "FeatureCollection",
  "features": [
    { "type": "Feature", "properties": {}, "geometry": null },
    { "type": "Feature", "properties": {}, "geometry": null },
    { "type": "Feature", "properties": {}, "geometry": null }
  ]
}
''';

    expect(countGeoJsonParcels(geoJson), 3);
  });
}
