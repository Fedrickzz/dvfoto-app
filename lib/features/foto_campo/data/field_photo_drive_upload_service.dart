import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as path;

import 'package:dvfoto_app/features/foto_campo/data/field_photo_parcel_state_store.dart';

const photoUploadWorkerUrl = String.fromEnvironment(
  'PHOTO_UPLOAD_WORKER_URL',
  defaultValue: 'https://db-foto-photo-upload.dv-foto.workers.dev',
);
const photoUploadFolderTarget = String.fromEnvironment(
  'PHOTO_UPLOAD_FOLDER_TARGET',
);

class FieldPhotoDriveUploadResult {
  const FieldPhotoDriveUploadResult({
    required this.driveFileId,
    required this.driveName,
    required this.webContentLink,
    required this.webViewLink,
  });

  final String driveFileId;
  final String driveName;
  final String webContentLink;
  final String webViewLink;
}

class FieldPhotoDriveUploadService {
  const FieldPhotoDriveUploadService({
    this.baseUrl = photoUploadWorkerUrl,
    this.folderTarget = photoUploadFolderTarget,
    http.Client? httpClient,
    FirebaseAuth? firebaseAuth,
  }) : _httpClient = httpClient,
       _firebaseAuth = firebaseAuth;

  final String baseUrl;
  final String folderTarget;
  final http.Client? _httpClient;
  final FirebaseAuth? _firebaseAuth;

  bool get isConfigured => baseUrl.trim().isNotEmpty;

  Future<FieldPhotoDriveUploadResult> uploadPhoto({
    required LocalFacadePhoto photo,
    required String municipalityId,
    required String municipalityName,
    required String refcat,
  }) async {
    final trimmedBaseUrl = baseUrl.trim();
    if (trimmedBaseUrl.isEmpty) {
      throw const FieldPhotoDriveUploadException('worker_not_configured');
    }
    if (Firebase.apps.isEmpty) {
      throw const FieldPhotoDriveUploadException('firebase_not_available');
    }

    final token = await _firebaseToken();
    final file = File(photo.localFilePath);
    if (!await file.exists()) {
      throw const FieldPhotoDriveUploadException('photo_file_not_found');
    }

    final request =
        http.MultipartRequest('POST', Uri.parse('$trimmedBaseUrl/upload-photo'))
          ..headers['authorization'] = 'Bearer $token'
          ..fields['municipioId'] = municipalityId
          ..fields['municipioName'] = municipalityName
          ..fields['photoId'] = photo.id
          ..fields['refcat'] = refcat
          ..files.add(
            http.MultipartFile.fromBytes(
              'file',
              await file.readAsBytes(),
              filename: _photoUploadFileName(photo),
            ),
          );

    final target = folderTarget.trim();
    if (target.isNotEmpty) {
      request.fields['folderTarget'] = target;
    }

    final client = _httpClient ?? http.Client();
    final closeClient = _httpClient == null;
    try {
      final response = await http.Response.fromStream(
        await client.send(request),
      );
      final data = _decodeJsonObject(response.body);
      if (response.statusCode < 200 || response.statusCode >= 300) {
        final error = data['error'] as String? ?? 'upload_failed';
        throw FieldPhotoDriveUploadException(error);
      }

      final driveFileId = data['driveFileId'] as String? ?? '';
      if (driveFileId.isEmpty) {
        throw const FieldPhotoDriveUploadException('missing_drive_file_id');
      }

      return FieldPhotoDriveUploadResult(
        driveFileId: driveFileId,
        driveName: data['driveName'] as String? ?? _photoUploadFileName(photo),
        webContentLink: data['webContentLink'] as String? ?? '',
        webViewLink: data['webViewLink'] as String? ?? '',
      );
    } finally {
      if (closeClient) {
        client.close();
      }
    }
  }

  Future<void> deleteMunicipalityFolder({
    required String folderName,
    required Iterable<String> fileIds,
  }) async {
    final trimmedBaseUrl = baseUrl.trim();
    if (trimmedBaseUrl.isEmpty) {
      throw const FieldPhotoDriveUploadException('worker_not_configured');
    }
    if (Firebase.apps.isEmpty) {
      throw const FieldPhotoDriveUploadException('firebase_not_available');
    }

    final body = <String, Object?>{
      'folderName': folderName,
      'fileIds': fileIds
          .map((fileId) => fileId.trim())
          .where((fileId) => fileId.isNotEmpty)
          .toList(growable: false),
    };
    final target = folderTarget.trim();
    if (target.isNotEmpty) {
      body['folderTarget'] = target;
    }

    final client = _httpClient ?? http.Client();
    final closeClient = _httpClient == null;
    try {
      final response = await client.post(
        Uri.parse('$trimmedBaseUrl/delete-drive-municipio'),
        headers: {
          'authorization': 'Bearer ${await _firebaseToken()}',
          'content-type': 'application/json',
        },
        body: jsonEncode(body),
      );
      if (response.statusCode >= 200 && response.statusCode < 300) {
        return;
      }

      final data = _decodeJsonObject(response.body);
      final error = data['error'] as String? ?? 'drive_delete_failed';
      throw FieldPhotoDriveUploadException(error);
    } finally {
      if (closeClient) {
        client.close();
      }
    }
  }

  Future<Uint8List> downloadMunicipalityZip({
    required String folderName,
  }) async {
    final trimmedBaseUrl = baseUrl.trim();
    if (trimmedBaseUrl.isEmpty) {
      throw const FieldPhotoDriveUploadException('worker_not_configured');
    }
    if (Firebase.apps.isEmpty) {
      throw const FieldPhotoDriveUploadException('firebase_not_available');
    }

    final uri = Uri.parse('$trimmedBaseUrl/drive-municipio-zip').replace(
      queryParameters: {
        'folderName': folderName,
        if (folderTarget.trim().isNotEmpty) 'folderTarget': folderTarget.trim(),
      },
    );
    final client = _httpClient ?? http.Client();
    final closeClient = _httpClient == null;
    try {
      final response = await client.get(
        uri,
        headers: {'authorization': 'Bearer ${await _firebaseToken()}'},
      );
      if (response.statusCode >= 200 && response.statusCode < 300) {
        return response.bodyBytes;
      }

      final data = _decodeJsonObject(response.body);
      final error = data['error'] as String? ?? 'drive_zip_download_failed';
      throw FieldPhotoDriveUploadException(error);
    } finally {
      if (closeClient) {
        client.close();
      }
    }
  }

  Future<String> _firebaseToken() async {
    final user = (_firebaseAuth ?? FirebaseAuth.instance).currentUser;
    final token = await user?.getIdToken();
    if (token == null || token.isEmpty) {
      throw const FieldPhotoDriveUploadException('missing_firebase_session');
    }

    return token;
  }

  Map<String, Object?> _decodeJsonObject(String body) {
    try {
      final data = jsonDecode(body);
      if (data is Map<String, Object?>) {
        return data;
      }
    } catch (_) {}

    return const {};
  }

  String _photoUploadFileName(LocalFacadePhoto photo) {
    final extension = path.extension(photo.localFilePath).toLowerCase();
    final fileName = photo.name.trim().isEmpty ? photo.id : photo.name.trim();
    if (extension.isEmpty) {
      return '$fileName.jpg';
    }

    return '$fileName$extension';
  }
}

class FieldPhotoDriveUploadException implements Exception {
  const FieldPhotoDriveUploadException(this.code);

  final String code;

  @override
  String toString() => code;
}
