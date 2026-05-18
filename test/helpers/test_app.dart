import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:dvfoto_app/core/database/app_database.dart';

void setUpTestDatabase() {
  setUp(() {
    AppDatabase.debugInstance = AppDatabase.memory();
  });

  tearDown(() {
    AppDatabase.debugInstance = null;
  });
}

Future<void> login(WidgetTester tester) async {
  await tester.pumpAndSettle();
  await tester.enterText(find.byType(TextFormField).at(0), 'usuario');
  await tester.enterText(find.byType(TextFormField).at(1), '1234');
  await tester.tap(find.text('Entrar'));
  await tester.pumpAndSettle();
}

Future<void> pumpUntilFound(
  WidgetTester tester,
  Finder finder, {
  Duration timeout = const Duration(seconds: 5),
}) async {
  final end = tester.binding.clock.now().add(timeout);
  while (tester.binding.clock.now().isBefore(end)) {
    await tester.pump(const Duration(milliseconds: 100));
    if (finder.evaluate().isNotEmpty) {
      return;
    }
  }
}
