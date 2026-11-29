import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:logiciel_emailing_pro/screens/settings_screen.dart';

void main() {
  testWidgets('téléphone : les rubriques s\'affichent et s\'ouvrent', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: SettingsScreen())));
    await tester.pumpAndSettle();

    expect(find.text('Règles d\'envoi'), findsOneWidget);
    expect(find.text('Mise en forme des messages'), findsOneWidget);

    await tester.tap(find.text('Règles d\'envoi'));
    await tester.pumpAndSettle();
    expect(find.text('RÈGLES TOUJOURS APPLIQUÉES'), findsOneWidget);
  });

  testWidgets('la recherche filtre les rubriques', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: SettingsScreen())));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'doublon');
    await tester.pumpAndSettle();
    expect(find.text('Règles d\'envoi'), findsOneWidget);
    expect(find.text('Journal et tests'), findsNothing);
  });
}
