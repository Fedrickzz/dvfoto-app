import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:dvfoto_app/app/dv_foto_app.dart';
import 'package:dvfoto_app/features/gestion/municipalities/domain/municipality_repository.dart';
import 'package:dvfoto_app/features/gestion/presentation/gestion_page.dart';
import 'package:dvfoto_app/features/gestion/municipalities/data/municipality_local_store.dart';
import 'package:dvfoto_app/features/gestion/municipalities/domain/municipality.dart';
import 'package:dvfoto_app/features/gestion/municipalities/presentation/municipality_management_page.dart';

import '../../../../helpers/test_app.dart';

void main() {
  setUpTestDatabase();

  testWidgets('municipality screen opens from gestion', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(const DvFotoApp());
    await login(tester);

    await tester.tap(find.text('Gestión'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Municipios'));
    await tester.pumpAndSettle();

    expect(find.text('Gestión de municipios'), findsOneWidget);
    expect(find.text('Crear nuevo municipio'), findsOneWidget);
    expect(find.text('Seleccionar .geojson'), findsNothing);
  });

  testWidgets('municipalities can be created with geojson file', (
    WidgetTester tester,
  ) async {
    final municipalities = <Municipality>[];

    await tester.pumpWidget(
      MaterialApp(
        home: MunicipalityManagementPage(
          municipalities: municipalities,
          onMunicipalityCreated: (municipality) async {
            final savedMunicipality = municipality.copyWith(
              syncStatus: 'synced',
            );
            municipalities.add(savedMunicipality);
            return savedMunicipality;
          },
          onMunicipalityUpdated: (municipality) async {},
          pickGeoJsonFile: () async => const SelectedGeoJsonFile(
            name: 'parcelas.geojson',
            path: 'C:\\datos\\parcelas.geojson',
            content: '{"type":"FeatureCollection","features":[]}',
            parcelCount: 42,
          ),
        ),
      ),
    );

    await tester.tap(
      find.byKey(const Key('show-create-municipality-form-button')),
    );
    await tester.pump();

    await tester.tap(find.byKey(const Key('create-municipality-button')));
    await tester.pump();

    expect(find.text('Introduce el nombre'), findsOneWidget);
    expect(find.text('Selecciona un archivo .geojson'), findsNothing);

    await tester.enterText(find.byType(TextFormField), 'Alcala de Guadaira');
    await tester.tap(find.byKey(const Key('select-geojson-button')));
    await tester.pump();

    expect(find.text('parcelas.geojson'), findsOneWidget);

    await tester.tap(find.byKey(const Key('create-municipality-button')));
    await tester.pumpAndSettle();

    expect(find.text('Alcala de Guadaira'), findsOneWidget);
    expect(find.text('Municipio creado'), findsOneWidget);
    expect(find.text('Todavía no hay municipios creados'), findsNothing);
    expect(municipalities.single.parcelCount, 42);
    expect(municipalities.single.geoJsonContent, contains('FeatureCollection'));
  });

  testWidgets('municipality can be hidden from field photo list', (
    WidgetTester tester,
  ) async {
    const store = MunicipalityLocalStore();
    await store.saveMunicipalities([
      const Municipality(
        name: 'Alcala de Guadaira',
        geoJsonFileName: 'parcelas.geojson',
      ),
    ]);

    await tester.pumpWidget(const DvFotoApp());
    await login(tester);

    await tester.tap(find.text('Gestión'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Municipios'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Alcala de Guadaira'));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('delete-municipality-button')));
    await tester.pumpAndSettle();

    expect(find.text('Eliminar municipio'), findsWidgets);

    await tester.tap(
      find.byKey(const Key('confirm-delete-municipality-button')),
    );
    await tester.pumpAndSettle();

    expect(find.text('Municipios eliminados'), findsOneWidget);
    expect(find.text('Alcala de Guadaira'), findsOneWidget);

    final savedMunicipalities = await store.loadMunicipalities();
    expect(savedMunicipalities.single.isDeleted, isTrue);

    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.pageBack();
    await tester.pumpAndSettle();

    await tester.tap(find.text('Foto de Campo'));
    await tester.pumpAndSettle();

    expect(find.text('Alcala de Guadaira'), findsNothing);
    expect(find.text('No hay municipios disponibles'), findsOneWidget);
  });

  testWidgets('deleted municipality can be restored', (
    WidgetTester tester,
  ) async {
    const store = MunicipalityLocalStore();
    await store.saveMunicipalities([
      const Municipality(
        name: 'Alcala de Guadaira',
        geoJsonFileName: 'parcelas.geojson',
        isDeleted: true,
      ),
    ]);

    await tester.pumpWidget(const DvFotoApp());
    await login(tester);

    await tester.tap(find.text('Gestión'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Municipios'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Alcala de Guadaira'));
    await tester.pumpAndSettle();

    expect(find.text('Municipio eliminado'), findsOneWidget);

    await tester.tap(find.byKey(const Key('restore-municipality-button')));
    await tester.pumpAndSettle();

    expect(find.text('Municipio actualizado'), findsOneWidget);

    final savedMunicipalities = await store.loadMunicipalities();
    expect(savedMunicipalities.single.isDeleted, isFalse);
  });

  testWidgets('deleted municipality can be permanently deleted', (
    WidgetTester tester,
  ) async {
    final repository = _FakeMunicipalityRepository([
      const Municipality(
        id: 'alcala',
        name: 'Alcala de Guadaira',
        geoJsonFileName: 'parcelas.geojson',
        isDeleted: true,
      ),
    ]);

    await tester.pumpWidget(
      MaterialApp(home: GestionPage(municipalityRepository: repository)),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Municipios'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Alcala de Guadaira'));
    await tester.pumpAndSettle();

    await tester.tap(
      find.byKey(const Key('permanent-delete-municipality-button')),
    );
    await tester.pumpAndSettle();

    expect(find.text('Borrar definitivamente'), findsWidgets);

    await tester.tap(
      find.byKey(const Key('confirm-permanent-delete-municipality-button')),
    );
    await pumpUntilFound(tester, find.text('No hay municipios eliminados'));

    expect(find.text('No hay municipios eliminados'), findsOneWidget);
    expect(repository.municipalities, isEmpty);
  });

  testWidgets('created municipality name can be edited from gestion', (
    WidgetTester tester,
  ) async {
    const store = MunicipalityLocalStore();
    await store.saveMunicipalities([
      const Municipality(
        name: 'Alcala de Guadaira',
        geoJsonFileName: 'parcelas.geojson',
      ),
    ]);

    await tester.pumpWidget(const DvFotoApp());
    await login(tester);

    await tester.tap(find.text('Gestión'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Municipios'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Alcala de Guadaira'));
    await tester.pumpAndSettle();

    expect(find.text('Editar municipio'), findsOneWidget);

    await tester.enterText(find.byType(TextFormField), 'Sevilla');
    await tester.tap(find.byKey(const Key('save-municipality-button')));
    await tester.pumpAndSettle();

    expect(find.text('Sevilla'), findsOneWidget);
    expect(find.text('Alcala de Guadaira'), findsNothing);
    expect(find.text('Municipio actualizado'), findsOneWidget);

    final savedMunicipalities = await store.loadMunicipalities();
    expect(savedMunicipalities.single.name, 'Sevilla');
  });

  testWidgets(
    'renamed municipality keeps its id after reusing a deleted name',
    (WidgetTester tester) async {
      final repository = _FakeMunicipalityRepository([
        const Municipality(
          id: 'old-blanes',
          name: 'Blanes',
          geoJsonFileName: 'old.geojson',
          isDeleted: true,
        ),
        const Municipality(
          id: 'new-blanes',
          name: 'Blanesy',
          geoJsonFileName: 'new.geojson',
        ),
      ]);

      await tester.pumpWidget(
        MaterialApp(home: GestionPage(municipalityRepository: repository)),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Municipios'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Blanesy'));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextFormField), 'Blanes');
      await tester.tap(find.byKey(const Key('save-municipality-button')));
      await tester.pumpAndSettle();

      await tester.pageBack();
      await tester.pumpAndSettle();

      await tester.tap(find.text('Municipios'));
      await tester.pumpAndSettle();

      expect(find.text('Blanesy'), findsNothing);
      expect(
        repository.municipalities.singleWhere((municipality) {
          return municipality.id == 'new-blanes';
        }).name,
        'Blanes',
      );
      expect(
        repository.municipalities.singleWhere((municipality) {
          return municipality.id == 'old-blanes';
        }).isDeleted,
        isTrue,
      );
    },
  );
}

class _FakeMunicipalityRepository implements MunicipalityRepository {
  _FakeMunicipalityRepository(this.municipalities);

  final List<Municipality> municipalities;

  @override
  Future<Municipality> createMunicipality(Municipality municipality) async {
    municipalities.add(municipality);
    return municipality;
  }

  @override
  Future<void> deleteMunicipalityPermanently(String municipalityId) async {
    municipalities.removeWhere((municipality) {
      return municipality.id == municipalityId;
    });
  }

  @override
  Future<List<Municipality>> loadActiveMunicipalities() async {
    return municipalities
        .where((municipality) {
          return !municipality.isDeleted;
        })
        .toList(growable: false);
  }

  @override
  Stream<List<Municipality>> watchActiveMunicipalities() {
    return Stream.value(
      municipalities
          .where((municipality) {
            return !municipality.isDeleted;
          })
          .toList(growable: false),
    );
  }

  @override
  Future<List<Municipality>> loadMunicipalities() async {
    return [...municipalities];
  }

  @override
  Stream<List<Municipality>> watchMunicipalities() {
    return Stream.value([...municipalities]);
  }

  @override
  Future<void> saveMunicipalities(List<Municipality> municipalities) async {
    this.municipalities
      ..clear()
      ..addAll(municipalities);
  }

  @override
  Future<void> updateMunicipality({
    required String municipalityId,
    required Municipality updatedMunicipality,
  }) async {
    final index = municipalities.indexWhere((municipality) {
      return municipality.id == municipalityId;
    });
    if (index != -1) {
      municipalities[index] = updatedMunicipality;
    }
  }
}
