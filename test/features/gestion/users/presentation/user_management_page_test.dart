import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:dvfoto_app/features/gestion/users/presentation/user_management_page.dart';

import '../../../../helpers/test_app.dart';

void main() {
  setUpTestDatabase();

  testWidgets('users can be created from gestion', (WidgetTester tester) async {
    await tester.pumpWidget(const MaterialApp(home: UserManagementPage()));
    await tester.pumpAndSettle();

    expect(find.text('Gestión de usuarios'), findsOneWidget);
    expect(find.text('Todavía no hay usuarios creados'), findsOneWidget);
    expect(find.byKey(const Key('create-user-button')), findsOneWidget);

    await tester.tap(find.byKey(const Key('create-user-button')));
    await tester.pump();

    expect(find.text('Introduce el email'), findsOneWidget);
    expect(find.text('Introduce la contraseña'), findsOneWidget);

    await tester.enterText(find.byType(TextFormField).at(0), 'admin@dvfoto.es');
    await tester.enterText(find.byType(TextFormField).at(1), '123456');
    await tester.tap(find.byKey(const Key('create-user-button')));
    await tester.pump();

    expect(find.text('admin@dvfoto.es'), findsOneWidget);
    expect(find.text('Usuario creado'), findsOneWidget);
  });
}
