import 'dart:convert';

int countGeoJsonParcels(String geoJsonContent) {
  final decoded = jsonDecode(geoJsonContent);

  if (decoded is Map<String, Object?>) {
    final features = decoded['features'];
    if (features is List<Object?>) {
      return features.length;
    }
  }

  return 0;
}
