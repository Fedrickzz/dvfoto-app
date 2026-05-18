import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:dvfoto_app/features/foto_campo/presentation/field_photo_map_page.dart';

void main() {
  testWidgets('field note dialog saves text without framework errors', (
    WidgetTester tester,
  ) async {
    String? savedNote;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) {
              return FilledButton(
                onPressed: () async {
                  savedNote = await showDialog<String>(
                    context: context,
                    builder: (_) => const FieldNoteDialog(initialNote: null),
                  );
                },
                child: const Text('Abrir nota'),
              );
            },
          ),
        ),
      ),
    );

    await tester.tap(find.text('Abrir nota'));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), 'Nota de prueba');
    await tester.tap(find.text('Guardar'));
    await tester.pumpAndSettle();

    expect(savedNote, 'Nota de prueba');
    expect(tester.takeException(), isNull);
  });

  testWidgets('field note dialog keeps the text area usable in landscape', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(
            size: Size(800, 320),
            viewInsets: EdgeInsets.only(bottom: 170),
          ),
          child: Scaffold(
            body: FieldNoteDialog(initialNote: null),
          ),
        ),
      ),
    );

    await tester.enterText(
      find.byType(TextField),
      'Texto visible con el movil horizontal',
    );
    await tester.pump();

    expect(find.text('Texto visible con el movil horizontal'), findsOneWidget);
    expect(find.text('Guardar'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
