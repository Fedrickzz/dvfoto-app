import 'package:flutter_test/flutter_test.dart';

import 'package:dvfoto_app/features/gestion/settings/data/app_settings_store.dart';

import '../../../../helpers/test_app.dart';

void main() {
  setUpTestDatabase();

  test('local export directory path is saved and cleared', () async {
    const store = AppSettingsStore();

    await store.saveLocalExportDirectoryPath('C:\\Exports\\DVFoto');
    await store.saveDriveExportDirectoryPath('C:\\Exports\\Drive');
    await store.saveNoPhotoCsvExportDirectoryPath('C:\\Exports\\CSV');
    final savedSettings = await store.loadSettings();

    expect(savedSettings.localExportDirectoryPath, 'C:\\Exports\\DVFoto');
    expect(savedSettings.driveExportDirectoryPath, 'C:\\Exports\\Drive');
    expect(savedSettings.noPhotoCsvExportDirectoryPath, 'C:\\Exports\\CSV');

    await store.clearLocalExportDirectoryPath();
    await store.clearDriveExportDirectoryPath();
    await store.clearNoPhotoCsvExportDirectoryPath();
    final clearedSettings = await store.loadSettings();

    expect(clearedSettings.localExportDirectoryPath, isNull);
    expect(clearedSettings.driveExportDirectoryPath, isNull);
    expect(clearedSettings.noPhotoCsvExportDirectoryPath, isNull);
  });

  test('user display name is saved', () async {
    const store = AppSettingsStore();

    await store.saveUserDisplayName('Ana Maria');
    final savedSettings = await store.loadSettings();

    expect(savedSettings.userDisplayName, 'Ana Maria');
  });

  test('settings are stored per user', () async {
    const anaStore = AppSettingsStore(username: 'ana@dvfoto.es');
    const luisStore = AppSettingsStore(username: 'luis@dvfoto.es');

    await anaStore.saveUserDisplayName('Ana');
    await anaStore.saveMapRotationEnabled(true);
    await luisStore.saveUserDisplayName('Luis');
    await luisStore.saveLocalExportDirectoryPath('C:\\Luis\\Exports');
    await luisStore.saveDriveExportDirectoryPath('C:\\Luis\\Drive');

    final anaSettings = await anaStore.loadSettings();
    final luisSettings = await luisStore.loadSettings();

    expect(anaSettings.userDisplayName, 'Ana');
    expect(anaSettings.isMapRotationEnabled, isTrue);
    expect(anaSettings.localExportDirectoryPath, isNull);
    expect(anaSettings.driveExportDirectoryPath, isNull);
    expect(luisSettings.userDisplayName, 'Luis');
    expect(luisSettings.isMapRotationEnabled, isFalse);
    expect(luisSettings.localExportDirectoryPath, 'C:\\Luis\\Exports');
    expect(luisSettings.driveExportDirectoryPath, 'C:\\Luis\\Drive');
  });

  test('default user display name uses email name part', () {
    expect(defaultUserDisplayName('ana@dvfoto.es'), 'ana');
    expect(defaultUserDisplayName(''), 'usuario');
  });
}
