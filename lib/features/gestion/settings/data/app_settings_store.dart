import 'package:sqlite3/sqlite3.dart';

import 'package:dvfoto_app/core/database/app_database.dart';

class AppSettings {
  const AppSettings({
    this.isMapRotationEnabled = false,
    this.localExportDirectoryPath,
    this.driveExportDirectoryPath,
    this.noPhotoCsvExportDirectoryPath,
    this.userDisplayName,
  });

  final bool isMapRotationEnabled;
  final String? localExportDirectoryPath;
  final String? driveExportDirectoryPath;
  final String? noPhotoCsvExportDirectoryPath;
  final String? userDisplayName;
}

class AppSettingsStore {
  const AppSettingsStore({AppDatabase? database, String username = ''})
    : _database = database,
      _username = username;

  static const _mapRotationKey = 'map_rotation_enabled';
  static const _localExportDirectoryPathKey = 'local_export_directory_path';
  static const _driveExportDirectoryPathKey = 'drive_export_directory_path';
  static const _noPhotoCsvExportDirectoryPathKey =
      'no_photo_csv_export_directory_path';
  static const _userDisplayNameKey = 'user_display_name';

  final AppDatabase? _database;
  final String _username;

  AppDatabase get _db => _database ?? AppDatabase.instance;

  Future<AppSettings> loadSettings() async {
    final database = await _db.connection;
    _ensureSettingsTable(database);
    final rows = database.select(
      '''
      SELECT key, value
      FROM app_settings
      WHERE key IN (?, ?, ?, ?, ?);
      ''',
      [
        _settingKey(_mapRotationKey),
        _settingKey(_localExportDirectoryPathKey),
        _settingKey(_driveExportDirectoryPathKey),
        _settingKey(_noPhotoCsvExportDirectoryPathKey),
        _settingKey(_userDisplayNameKey),
      ],
    );

    final values = <String, String>{};
    for (final row in rows) {
      values[_baseKey(row['key'] as String)] = row['value'] as String;
    }

    final localExportDirectoryPath = _nullableTrimmed(
      values[_localExportDirectoryPathKey],
    );
    final driveExportDirectoryPath = _nullableTrimmed(
      values[_driveExportDirectoryPathKey],
    );
    final noPhotoCsvExportDirectoryPath = _nullableTrimmed(
      values[_noPhotoCsvExportDirectoryPathKey],
    );
    final userDisplayName = _nullableTrimmed(values[_userDisplayNameKey]);

    return AppSettings(
      isMapRotationEnabled: values[_mapRotationKey] == '1',
      localExportDirectoryPath: localExportDirectoryPath,
      driveExportDirectoryPath: driveExportDirectoryPath,
      noPhotoCsvExportDirectoryPath: noPhotoCsvExportDirectoryPath,
      userDisplayName: userDisplayName,
    );
  }

  Future<void> saveMapRotationEnabled(bool isEnabled) async {
    return _saveSetting(_mapRotationKey, isEnabled ? '1' : '0');
  }

  Future<void> saveLocalExportDirectoryPath(String path) async {
    return _saveSetting(_localExportDirectoryPathKey, path);
  }

  Future<void> saveDriveExportDirectoryPath(String path) async {
    return _saveSetting(_driveExportDirectoryPathKey, path);
  }

  Future<void> saveNoPhotoCsvExportDirectoryPath(String path) async {
    return _saveSetting(_noPhotoCsvExportDirectoryPathKey, path);
  }

  Future<void> saveUserDisplayName(String name) async {
    return _saveSetting(_userDisplayNameKey, name.trim());
  }

  Future<void> clearLocalExportDirectoryPath() async {
    return _clearSetting(_localExportDirectoryPathKey);
  }

  Future<void> clearDriveExportDirectoryPath() async {
    return _clearSetting(_driveExportDirectoryPathKey);
  }

  Future<void> clearNoPhotoCsvExportDirectoryPath() async {
    return _clearSetting(_noPhotoCsvExportDirectoryPathKey);
  }

  Future<void> _clearSetting(String key) async {
    final database = await _db.connection;
    _ensureSettingsTable(database);
    database.execute('DELETE FROM app_settings WHERE key = ?;', [
      _settingKey(key),
    ]);
  }

  String? _nullableTrimmed(String? value) {
    final trimmed = value?.trim();
    return trimmed == null || trimmed.isEmpty ? null : trimmed;
  }

  Future<void> _saveSetting(String key, String value) async {
    final database = await _db.connection;
    _ensureSettingsTable(database);
    database.execute(
      '''
      INSERT OR REPLACE INTO app_settings (
        key,
        value,
        updated_at_millis
      ) VALUES (?, ?, ?);
      ''',
      [_settingKey(key), value, DateTime.now().millisecondsSinceEpoch],
    );
  }

  String _settingKey(String key) {
    final userKey = _userKey;
    if (userKey.isEmpty) {
      return key;
    }

    return 'user:$userKey:$key';
  }

  String _baseKey(String key) {
    final userKey = _userKey;
    if (userKey.isEmpty) {
      return key;
    }

    return key.replaceFirst('user:$userKey:', '');
  }

  String get _userKey {
    return _username.trim().toLowerCase().replaceAll(
      RegExp(r'[^a-z0-9_-]+'),
      '_',
    );
  }

  void _ensureSettingsTable(Database database) {
    database.execute('''
      CREATE TABLE IF NOT EXISTS app_settings (
        key TEXT PRIMARY KEY,
        value TEXT NOT NULL,
        updated_at_millis INTEGER NOT NULL
      );
      ''');
  }
}

String defaultUserDisplayName(String username) {
  final trimmed = username.trim();
  if (trimmed.isEmpty) {
    return 'usuario';
  }

  final emailName = trimmed.split('@').first.trim();
  return emailName.isEmpty ? trimmed : emailName;
}
