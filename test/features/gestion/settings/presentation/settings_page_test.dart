import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:dvfoto_app/features/gestion/settings/data/app_settings_store.dart';
import 'package:dvfoto_app/features/gestion/settings/presentation/settings_page.dart';

import '../../../../helpers/test_app.dart';

void main() {
  setUpTestDatabase();

  testWidgets('settings show local export section and selected directory', (
    WidgetTester tester,
  ) async {
    const store = AppSettingsStore();
    await store.saveLocalExportDirectoryPath('C:\\Exports\\DVFoto');

    await tester.pumpWidget(const MaterialApp(home: SettingsPage()));
    await tester.pumpAndSettle();

    expect(find.text('Exportación local'), findsOneWidget);
    expect(find.text('Carpeta de exportación'), findsOneWidget);
    expect(find.text('C:\\Exports\\DVFoto'), findsOneWidget);
    expect(find.text('Fotos usuario'), findsOneWidget);

    await tester.drag(find.byType(ListView), const Offset(0, -300));
    await tester.pumpAndSettle();

    expect(find.text('Fotos Google Drive'), findsOneWidget);
    expect(find.text('Parcelas sin Foto CSV'), findsOneWidget);
    expect(find.text('Elegir lugar'), findsWidgets);
    expect(find.text('Usar Descargas'), findsWidgets);
  });

  test('local zip listing returns zip files newest first', () async {
    final directory = await Directory.systemTemp.createTemp(
      'dvfoto_zip_listing_test_',
    );
    addTearDown(() async {
      if (await directory.exists()) {
        await directory.delete(recursive: true);
      }
    });
    final oldZip = File('${directory.path}/old.zip');
    final newZip = File('${directory.path}/new.zip');
    await oldZip.writeAsBytes([1], flush: true);
    await Future<void>.delayed(const Duration(milliseconds: 5));
    await newZip.writeAsBytes([1, 2], flush: true);
    await File('${directory.path}/ignored.txt').writeAsString('ignored');

    final zipFiles = await listLocalExportZipFiles(directory.path);

    expect(zipFiles.map((zipFile) => zipFile.name), ['new.zip', 'old.zip']);
    expect(zipFiles.first.sizeBytes, 2);
  });

  testWidgets('delete local zip confirmation asks before deleting', (
    WidgetTester tester,
  ) async {
    bool? confirmed;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) {
              return FilledButton(
                onPressed: () async {
                  confirmed = await showDeleteLocalZipConfirmationDialog(
                    context: context,
                    fileName: 'fotos.zip',
                  );
                },
                child: const Text('Abrir'),
              );
            },
          ),
        ),
      ),
    );

    await tester.tap(find.text('Abrir'));
    await tester.pumpAndSettle();

    expect(find.text('Eliminar ZIP'), findsOneWidget);
    expect(find.textContaining('fotos.zip'), findsOneWidget);

    await tester.tap(find.byKey(const Key('confirm-delete-local-zip-button')));
    await tester.pumpAndSettle();

    expect(confirmed, isTrue);
  });

  testWidgets('settings show and save user display name', (
    WidgetTester tester,
  ) async {
    const store = AppSettingsStore();

    await tester.pumpWidget(
      const MaterialApp(
        home: SettingsPage(username: 'ana@dvfoto.es', settingsStore: store),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Usuario'), findsOneWidget);
    expect(find.text('ana'), findsOneWidget);

    await tester.enterText(
      find.byKey(const Key('user-display-name-field')),
      'Ana Maria',
    );
    await tester.tap(find.byKey(const Key('save-user-display-name-button')));
    await tester.pumpAndSettle();

    expect(find.text('Nombre guardado'), findsOneWidget);
    final userStore = AppSettingsStore(username: 'ana@dvfoto.es');
    expect((await userStore.loadSettings()).userDisplayName, 'Ana Maria');
  });

  test('export directory access type detects public and private paths', () {
    expect(
      exportDirectoryAccessType('/storage/emulated/0/Download/DVFoto'),
      ExportDirectoryAccessType.public,
    );
    expect(
      exportDirectoryAccessType('/data/user/0/com.example.dvfoto_app/files'),
      ExportDirectoryAccessType.private,
    );
    expect(
      exportDirectoryAccessType(
        '/storage/emulated/0/Android/data/com.example.dvfoto_app/files',
      ),
      ExportDirectoryAccessType.private,
    );
  });

  testWidgets('local export confirmation explains public folders', (
    WidgetTester tester,
  ) async {
    bool? confirmed;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) {
              return FilledButton(
                onPressed: () async {
                  confirmed = await showLocalExportDirectoryConfirmationDialog(
                    context: context,
                    directoryPath: '/storage/emulated/0/Download/DVFoto',
                  );
                },
                child: const Text('Abrir'),
              );
            },
          ),
        ),
      ),
    );

    await tester.tap(find.text('Abrir'));
    await tester.pumpAndSettle();

    expect(find.text('Carpeta pública'), findsOneWidget);
    expect(find.textContaining('Podrás ver el ZIP'), findsOneWidget);

    await tester.tap(find.text('Usar carpeta'));
    await tester.pumpAndSettle();

    expect(confirmed, isTrue);
  });

  testWidgets('local export confirmation explains private folders', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) {
              return FilledButton(
                onPressed: () {
                  showLocalExportDirectoryConfirmationDialog(
                    context: context,
                    directoryPath: '/data/user/0/com.example.dvfoto_app/files',
                  );
                },
                child: const Text('Abrir'),
              );
            },
          ),
        ),
      ),
    );

    await tester.tap(find.text('Abrir'));
    await tester.pumpAndSettle();

    expect(find.text('Carpeta privada'), findsOneWidget);
    expect(find.textContaining('puede no verse'), findsOneWidget);
  });
}
