import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

import 'package:dvfoto_app/features/foto_campo/data/field_photo_cartography_download_store.dart';
import 'package:dvfoto_app/features/foto_campo/data/field_photo_parcel_state_store.dart';
import 'package:dvfoto_app/features/foto_campo/presentation/field_photo_map_page.dart';

void main() {
  testWidgets('facade photo placeholder shows saving message', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: FacadePhotoListPlaceholder(isSaving: true),
        ),
      ),
    );

    expect(find.text('Guardando foto'), findsOneWidget);
    expect(find.text('No hay fotos'), findsNothing);
  });

  test('online catastro layer uses the map CRS', () {
    final layer = buildOnlineCatastroTileLayer();

    expect(layer.wmsOptions?.layers, contains('catastro'));
    expect(layer.wmsOptions?.format, 'image/png');
    expect(layer.wmsOptions?.transparent, isTrue);
    expect(layer.wmsOptions?.crs, isA<Epsg3857>());
  });

  test('cartography storage bytes sums icgc and catastro local files', () async {
    final directory = await Directory.systemTemp.createTemp(
      'dvfoto_cartography_test_',
    );
    try {
      final icgcTile = File('${directory.path}/icgc/18/1/1.jpg');
      final catastroTile = File('${directory.path}/catastro/18/1/1.png');
      await icgcTile.parent.create(recursive: true);
      await catastroTile.parent.create(recursive: true);
      await icgcTile.writeAsBytes(List<int>.filled(1200, 1));
      await catastroTile.writeAsBytes(List<int>.filled(872, 1));

      final totalBytes = await calculateCartographyStorageBytes(directory);

      expect(totalBytes, 2072);
      expect(formatStorageBytes(totalBytes), '2.0 KB');
    } finally {
      await directory.delete(recursive: true);
    }
  });

  test('local cartography is only used for the exact downloaded zoom', () {
    final downloadedKeys = {
      FieldPhotoCartographyDownloadStore.keyFor(layer: 'Catastro', zoom: 18),
    };

    expect(
      shouldUseLocalCartographyLayer(
        downloadedKeys: downloadedKeys,
        layer: 'Catastro',
        zoom: 18,
        hasCartographyDirectory: true,
      ),
      isTrue,
    );
    expect(
      shouldUseLocalCartographyLayer(
        downloadedKeys: downloadedKeys,
        layer: 'Catastro',
        zoom: 20,
        hasCartographyDirectory: true,
      ),
      isFalse,
    );
  });

  test('cartography navigation cache stores and reads tiles by url', () async {
    final directory = await Directory.systemTemp.createTemp(
      'dvfoto_navigation_cache_test_',
    );
    var changeCount = 0;
    try {
      final provider = CartographyNavigationCacheProvider(
        baseDirectory: directory,
        namespace: 'catastro',
        onChanged: () async {
          changeCount += 1;
        },
      );
      const url = 'https://example.test/catastro?z=20&x=1&y=1';
      final metadata = CachedMapTileMetadata(
        staleAt: DateTime.now().add(const Duration(days: 1)),
        lastModified: null,
        etag: 'tile-v1',
      );

      await provider.putTile(
        url: url,
        metadata: metadata,
        bytes: Uint8List.fromList([1, 2, 3]),
      );
      await Future<void>.delayed(Duration.zero);

      final cachedTile = await provider.getTile(url);

      expect(cachedTile?.bytes, [1, 2, 3]);
      expect(cachedTile?.metadata.etag, 'tile-v1');
      expect(changeCount, 1);
    } finally {
      await directory.delete(recursive: true);
    }
  });

  test('local photo export names zip from municipality user and photo count', () {
    expect(
      buildLocalPhotoExportZipName(
        municipalityName: 'Alcala de Guadaira',
        username: 'ana@dvfoto.es',
        photoCount: 12,
      ),
      'fotos-alcala_de_guadaira-ana-12.zip',
    );
  });

  test('local photo export directory uses configured path', () async {
    final directory = await resolveLocalPhotoExportDirectory(
      'C:\\Exports\\DVFoto',
    );

    expect(directory.path, 'C:\\Exports\\DVFoto');
  });

  test('local photo export directory defaults to private app documents', () async {
    final previousPathProvider = PathProviderPlatform.instance;
    PathProviderPlatform.instance = _FakePathProviderPlatform(
      documentsPath: 'C:\\AppPrivate\\Documents',
      downloadsPath: 'C:\\Users\\Downloads',
    );
    addTearDown(() {
      PathProviderPlatform.instance = previousPathProvider;
    });

    final directory = await resolveLocalPhotoExportDirectory(null);

    expect(directory.path, 'C:\\AppPrivate\\Documents\\DVFoto');
  });

  test('android public relative export path removes storage root', () {
    expect(
      androidPublicRelativePath('/storage/emulated/0/Download/DVFoto'),
      'Download/DVFoto',
    );
    expect(
      androidPublicRelativePath('/sdcard/Download/DVFoto'),
      'Download/DVFoto',
    );
  });

  test('field notes csv only includes photos with notes', () {
    final photos = [
      const LocalFacadePhoto(
        id: '1',
        parcelId: 'REFCAT_1',
        refcat: 'REFCAT_1',
        name: 'fachada',
        localFilePath: 'fachada.jpg',
        thumbnailFilePath: null,
        createdBy: 'ana',
        fieldNote: 'Nota uno',
      ),
      const LocalFacadePhoto(
        id: '2',
        parcelId: 'REFCAT_2',
        refcat: 'REFCAT_2',
        name: 'fachada 2',
        localFilePath: 'fachada2.jpg',
        thumbnailFilePath: null,
        createdBy: 'ana',
      ),
      const LocalFacadePhoto(
        id: '3',
        parcelId: 'REFCAT_3',
        refcat: 'REFCAT_3',
        name: 'fachada 3',
        localFilePath: 'fachada3.jpg',
        thumbnailFilePath: null,
        createdBy: 'ana',
        fieldNote: 'Nota "especial"',
      ),
    ];

    expect(countFieldNotes(photos), 2);
    expect(buildFieldNotesCsvName(countFieldNotes(photos)), 'nota_campo-2.csv');
    expect(
      buildFieldNotesCsv(photos),
      'refcat,nota\n'
      '"REFCAT_1","Nota uno"\n'
      '"REFCAT_3","Nota ""especial"""\n',
    );
  });

  test('local photo export creates a zip with photos and notes csv', () async {
    final directory = await Directory.systemTemp.createTemp(
      'dvfoto_export_zip_test_',
    );
    try {
      final photoFile = File('${directory.path}/photo.jpg');
      await photoFile.writeAsBytes([1, 2, 3, 4]);

      final zipFile = File('${directory.path}/export.zip');
      await exportLocalPhotosZip(
        outputFile: zipFile,
        municipalityName: 'Alcala de Guadaira',
        photos: [
          LocalFacadePhoto(
            id: '1',
            parcelId: '1234567TG4413S',
            refcat: '1234567TG4413S',
            name: 'FACHADA',
            localFilePath: photoFile.path,
            thumbnailFilePath: null,
            createdBy: 'ana',
            fieldNote: 'Revisar puerta',
          ),
        ],
      );

      final zipText = String.fromCharCodes(await zipFile.readAsBytes());

      expect(zipText, contains('fotos/alcala_de_guadaira/1234567tg4413s/fachada.jpg'));
      expect(zipText, contains('nota_campo-1.csv'));
      expect(zipText, contains('"1234567TG4413S","Revisar puerta"'));
    } finally {
      await directory.delete(recursive: true);
    }
  });

  testWidgets('share exported zip sends the file path to the platform channel', (
    WidgetTester tester,
  ) async {
    const channel = MethodChannel('com.example.dvfoto_app/local_export');
    final calls = <MethodCall>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          calls.add(call);
          return null;
        });
    addTearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    });

    final file = File('C:\\Downloads\\DVFoto\\fotos.zip');

    await shareExportedZip(file);

    expect(calls, hasLength(1));
    expect(calls.single.method, 'shareZip');
    expect(calls.single.arguments, {'path': file.path});
  });

  testWidgets('save zip to android public directory uses the platform channel', (
    WidgetTester tester,
  ) async {
    const channel = MethodChannel('com.example.dvfoto_app/local_export');
    final calls = <MethodCall>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          calls.add(call);
          return null;
        });
    addTearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    });

    final bytes = Uint8List.fromList([1, 2, 3]);

    await saveZipToAndroidPublicDirectory(
      fileName: 'fotos.zip',
      relativeDirectoryPath: 'Download/DVFoto',
      bytes: bytes,
    );

    expect(calls, hasLength(1));
    expect(calls.single.method, 'saveZipToPublicDirectory');
    expect(calls.single.arguments, {
      'fileName': 'fotos.zip',
      'relativeDirectoryPath': 'Download/DVFoto',
      'bytes': bytes,
    });
  });
}

class _FakePathProviderPlatform extends PathProviderPlatform {
  _FakePathProviderPlatform({
    required this.documentsPath,
    required this.downloadsPath,
  });

  final String documentsPath;
  final String downloadsPath;

  @override
  Future<String?> getApplicationDocumentsPath() async {
    return documentsPath;
  }

  @override
  Future<String?> getDownloadsPath() async {
    return downloadsPath;
  }
}
