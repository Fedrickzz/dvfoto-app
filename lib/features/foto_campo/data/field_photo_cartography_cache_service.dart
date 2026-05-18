import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as path;

import 'package:dvfoto_app/features/foto_campo/data/field_photo_drive_upload_service.dart';

class FieldPhotoCartographyCacheService {
  const FieldPhotoCartographyCacheService({
    this.baseUrl = photoUploadWorkerUrl,
    http.Client? httpClient,
    FirebaseAuth? firebaseAuth,
  }) : _httpClient = httpClient,
       _firebaseAuth = firebaseAuth;

  final String baseUrl;
  final http.Client? _httpClient;
  final FirebaseAuth? _firebaseAuth;

  bool get isConfigured => baseUrl.trim().isNotEmpty;

  Future<bool> downloadLayerCache({
    required String municipalityId,
    required String layer,
    required int zoom,
    required Directory targetDirectory,
  }) async {
    final trimmedBaseUrl = baseUrl.trim();
    if (trimmedBaseUrl.isEmpty || Firebase.apps.isEmpty) {
      return false;
    }

    final uri = Uri.parse('$trimmedBaseUrl/cartography-cache').replace(
      queryParameters: {
        'municipalityId': municipalityId,
        'layer': layer,
        'zoom': zoom.toString(),
      },
    );
    final client = _httpClient ?? http.Client();
    final closeClient = _httpClient == null;
    try {
      final response = await client.get(
        uri,
        headers: {'authorization': 'Bearer ${await _firebaseToken()}'},
      );
      if (response.statusCode == HttpStatus.notFound) {
        return false;
      }
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw FieldPhotoCartographyCacheException(
          'download_failed_${response.statusCode}',
        );
      }

      await _extractZipToDirectory(response.bodyBytes, targetDirectory);
      return true;
    } finally {
      if (closeClient) {
        client.close();
      }
    }
  }

  Future<void> uploadLayerCache({
    required String municipalityId,
    required String layer,
    required int zoom,
    required Directory sourceDirectory,
  }) async {
    final trimmedBaseUrl = baseUrl.trim();
    if (trimmedBaseUrl.isEmpty || Firebase.apps.isEmpty) {
      return;
    }
    if (!await sourceDirectory.exists()) {
      return;
    }

    final zipBytes = await _buildZipFromDirectory(sourceDirectory);
    if (zipBytes.isEmpty) {
      return;
    }

    final request =
        http.MultipartRequest(
            'POST',
            Uri.parse('$trimmedBaseUrl/cartography-cache'),
          )
          ..headers['authorization'] = 'Bearer ${await _firebaseToken()}'
          ..fields['municipalityId'] = municipalityId
          ..fields['layer'] = layer
          ..fields['zoom'] = zoom.toString()
          ..files.add(
            http.MultipartFile.fromBytes(
              'file',
              zipBytes,
              filename: _cacheFileName(layer: layer, zoom: zoom),
            ),
          );

    final client = _httpClient ?? http.Client();
    final closeClient = _httpClient == null;
    try {
      final response = await http.Response.fromStream(
        await client.send(request),
      );
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw FieldPhotoCartographyCacheException(
          'upload_failed_${response.statusCode}',
        );
      }
    } finally {
      if (closeClient) {
        client.close();
      }
    }
  }

  Future<void> deleteMunicipalityCache(String municipalityId) async {
    final trimmedBaseUrl = baseUrl.trim();
    if (trimmedBaseUrl.isEmpty || Firebase.apps.isEmpty) {
      return;
    }

    final client = _httpClient ?? http.Client();
    final closeClient = _httpClient == null;
    try {
      final response = await client.post(
        Uri.parse('$trimmedBaseUrl/delete-cartography-cache-municipio'),
        headers: {
          'authorization': 'Bearer ${await _firebaseToken()}',
          'content-type': 'application/json',
        },
        body: '{"municipalityId":"${_escapeJsonString(municipalityId)}"}',
      );
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw FieldPhotoCartographyCacheException(
          'delete_failed_${response.statusCode}',
        );
      }
    } finally {
      if (closeClient) {
        client.close();
      }
    }
  }

  Future<Uint8List> _buildZipFromDirectory(Directory sourceDirectory) async {
    final archive = Archive();
    await for (final entity in sourceDirectory.list(recursive: true)) {
      if (entity is! File) {
        continue;
      }

      final bytes = await entity.readAsBytes();
      if (bytes.isEmpty) {
        continue;
      }

      final relativePath = path
          .relative(entity.path, from: sourceDirectory.path)
          .replaceAll('\\', '/');
      if (!_isSafeArchivePath(relativePath)) {
        continue;
      }

      archive.addFile(ArchiveFile.bytes(relativePath, bytes));
    }

    return ZipEncoder().encodeBytes(archive);
  }

  Future<void> _extractZipToDirectory(
    List<int> zipBytes,
    Directory targetDirectory,
  ) async {
    final archive = ZipDecoder().decodeBytes(zipBytes);
    await targetDirectory.create(recursive: true);
    for (final entry in archive.files) {
      if (!entry.isFile || !_isSafeArchivePath(entry.name)) {
        continue;
      }

      final targetFile = File(
        path.joinAll([targetDirectory.path, ...entry.name.split('/')]),
      );
      await targetFile.parent.create(recursive: true);
      await targetFile.writeAsBytes(entry.content as List<int>, flush: true);
    }
  }

  Future<String> _firebaseToken() async {
    final user = (_firebaseAuth ?? FirebaseAuth.instance).currentUser;
    final token = await user?.getIdToken();
    if (token == null || token.isEmpty) {
      throw const FieldPhotoCartographyCacheException(
        'missing_firebase_session',
      );
    }

    return token;
  }

  bool _isSafeArchivePath(String value) {
    final parts = value.replaceAll('\\', '/').split('/');
    return value.isNotEmpty &&
        !path.isAbsolute(value) &&
        !parts.any((part) => part.isEmpty || part == '.' || part == '..');
  }

  String _cacheFileName({required String layer, required int zoom}) {
    return '${layer.toLowerCase()}-$zoom.zip';
  }

  String _escapeJsonString(String value) {
    return value.replaceAll(r'\', r'\\').replaceAll('"', r'\"');
  }
}

class FieldPhotoCartographyCacheException implements Exception {
  const FieldPhotoCartographyCacheException(this.code);

  final String code;

  @override
  String toString() => code;
}
