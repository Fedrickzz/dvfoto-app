import 'geojson_file_reader_stub.dart'
    if (dart.library.io) 'geojson_file_reader_io.dart';

Future<String> readGeoJsonFile(String path) {
  return readGeoJsonFileForPlatform(path);
}
