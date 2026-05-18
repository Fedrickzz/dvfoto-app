import 'dart:io';

Future<String> readGeoJsonFileForPlatform(String path) {
  return File(path).readAsString();
}
