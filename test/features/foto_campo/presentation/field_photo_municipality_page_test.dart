import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:dvfoto_app/app/dv_foto_app.dart';
import 'package:dvfoto_app/features/gestion/municipalities/data/municipality_local_store.dart';
import 'package:dvfoto_app/features/gestion/municipalities/domain/municipality.dart';

import '../../../helpers/test_app.dart';

void main() {
  setUpTestDatabase();

  testWidgets('field photo shows saved municipality names', (
    WidgetTester tester,
  ) async {
    const store = MunicipalityLocalStore();
    await store.saveMunicipalities([
      const Municipality(
        name: 'Alcala de Guadaira',
        geoJsonFileName: 'parcelas.geojson',
        geoJsonPath: 'C:\\datos\\parcelas.geojson',
        parcelCount: 27,
      ),
      const Municipality(
        name: 'Dos Hermanas',
        geoJsonFileName: 'dos-hermanas.geojson',
      ),
      const Municipality(
        name: 'Municipio eliminado',
        geoJsonFileName: 'eliminado.geojson',
        isDeleted: true,
      ),
    ]);

    await tester.pumpWidget(const DvFotoApp());
    await login(tester);

    await tester.tap(find.text('Foto de Campo'));
    await tester.pumpAndSettle();

    expect(find.text('Foto de Campo'), findsOneWidget);
    expect(find.text('Alcala de Guadaira'), findsOneWidget);
    expect(find.text('Dos Hermanas'), findsOneWidget);
    expect(find.text('Municipio eliminado'), findsNothing);
    expect(find.text('parcelas.geojson'), findsNothing);
    expect(find.text('dos-hermanas.geojson'), findsNothing);
  });

  testWidgets('field photo municipality opens map with drawer', (
    WidgetTester tester,
  ) async {
    const store = MunicipalityLocalStore();
    await store.saveMunicipalities([
      const Municipality(
        name: 'Alcala de Guadaira',
        geoJsonFileName: 'parcelas.geojson',
        parcelCount: 27,
      ),
    ]);

    await tester.pumpWidget(const DvFotoApp());
    await login(tester);

    await tester.tap(find.text('Foto de Campo'));
    await tester.pumpAndSettle();

    await tester.tap(find.byType(ListTile));
    await pumpUntilFound(tester, find.byTooltip('Open navigation menu'));

    expect(find.text('Alcala de Guadaira'), findsWidgets);

    await tester.tap(find.byTooltip('Open navigation menu').first);
    await tester.pump(const Duration(milliseconds: 500));

    expect(find.text('Municipio: Alcala de Guadaira'), findsNothing);
    expect(find.text('Total parcelas: 27'), findsOneWidget);
  });
}
