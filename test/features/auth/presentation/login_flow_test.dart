import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:dvfoto_app/app/dv_foto_app.dart';

import '../../../helpers/test_app.dart';

void main() {
  setUpTestDatabase();

  testWidgets('login shows the main menu and logout returns to login', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(const DvFotoApp());
    await tester.pumpAndSettle();

    expect(find.text('Iniciar sesión'), findsOneWidget);
    expect(find.text('Gestión'), findsNothing);

    await tester.tap(find.text('Entrar'));
    await tester.pumpAndSettle();

    expect(find.text('Introduce el usuario'), findsOneWidget);
    expect(find.text('Introduce la contraseña'), findsOneWidget);

    await login(tester);

    expect(find.text('Menú principal'), findsOneWidget);
    expect(find.text('Gestión'), findsOneWidget);
    expect(find.text('Foto de Campo'), findsOneWidget);
    expect(find.text('Cerrar sesión'), findsOneWidget);

    await tester.tap(find.text('Cerrar sesión'));
    await tester.pump();

    expect(find.text('¿Seguro que quieres cerrar sesión?'), findsOneWidget);

    await tester.tap(find.text('Cerrar sesión').last);
    await tester.pump();

    expect(find.text('Iniciar sesión'), findsOneWidget);
  });

  testWidgets('saved session opens the main menu without logging in again', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(const DvFotoApp());
    await login(tester);

    expect(find.text('Foto de Campo'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpWidget(const DvFotoApp());
    await tester.pumpAndSettle();

    expect(find.text('Foto de Campo'), findsOneWidget);
    expect(find.text('Entrar'), findsNothing);
  });
}
