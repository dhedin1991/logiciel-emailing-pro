import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:logiciel_emailing_pro/screens/settings_screen.dart';

void main() {
  windowsLayoutTests();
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

void windowsLayoutTests() {
  testWidgets('grand écran (Windows) : menu à gauche, en-tête, ouverture et recherche', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: SettingsScreen())));
    await tester.pumpAndSettle();
    // Rubrique ouverte par défaut : son titre et sa description sont dans l'en-tête.
    expect(find.text('Thème, couleurs, zoom, police, logos'), findsOneWidget);

    await tester.tap(find.text('Règles d\'envoi'));
    await tester.pumpAndSettle();
    expect(find.text('RÈGLES TOUJOURS APPLIQUÉES'), findsOneWidget);
    expect(find.text('Anti-doublon et protections'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'gras');
    await tester.pumpAndSettle();
    expect(find.text('Mise en forme des messages'), findsWidgets);
    expect(find.text('Journal et tests'), findsNothing);
  });
}
