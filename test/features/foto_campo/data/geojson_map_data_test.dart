import 'package:flutter_test/flutter_test.dart';

import 'package:dvfoto_app/features/foto_campo/data/geojson_map_data.dart';

void main() {
  test('parses EPSG 25831 coordinates declared in GeoJSON CRS', () {
    const geoJson = '''
{
  "type": "FeatureCollection",
  "crs": {
    "type": "name",
    "properties": { "name": "EPSG:25831" }
  },
  "features": [
    {
      "type": "Feature",
      "properties": { "REFCAT": "1234567TG4413S" },
      "geometry": {
        "type": "Polygon",
        "coordinates": [[
          [430000, 4582000],
          [430020, 4582000],
          [430020, 4582020],
          [430000, 4582020],
          [430000, 4582000]
        ]]
      }
    }
  ]
}
''';

    final mapData = parseGeoJsonMapData(geoJson);
    final firstPoint = mapData.polygons.single.points.first;

    expect(firstPoint.latitude, inInclusiveRange(41, 42));
    expect(firstPoint.longitude, inInclusiveRange(1, 3));
    expect(mapData.polygons.single.refcat, '1234567TG4413S');
  });

  test('auto detects EPSG 25831 coordinates when WGS84 would be invalid', () {
    const geoJson = '''
{
  "type": "Point",
  "coordinates": [430000, 4582000]
}
''';

    final mapData = parseGeoJsonMapData(geoJson);
    final point = mapData.points.single;

    expect(point.latitude, inInclusiveRange(41, 42));
    expect(point.longitude, inInclusiveRange(1, 3));
  });
}
