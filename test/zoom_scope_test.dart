import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:logiciel_emailing_pro/widgets/zoom_scope.dart';

Future<void> _pump(WidgetTester tester, double zoom, VoidCallback onTap) async {
  tester.view.physicalSize = const Size(1000, 800);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(MaterialApp(
    builder: (context, child) => ZoomScope(zoom: zoom, child: child!),
    home: Scaffold(
      body: Align(
        alignment: Alignment.bottomRight,
        child: ElevatedButton(onPressed: onTap, child: const Text('BOUTON')),
      ),
    ),
  ));
}

void main() {
  for (final zoom in [0.75, 0.9, 1.25, 1.5]) {
    testWidgets('un bouton en bas à droite répond au clic avec un zoom de ${(zoom * 100).round()} %', (tester) async {
      var taps = 0;
      await _pump(tester, zoom, () => taps++);
      await tester.tap(find.text('BOUTON'));
      await tester.pump();
      expect(taps, 1);
    });
  }

  testWidgets('le contenu occupe toute la fenêtre avec un zoom réduit', (tester) async {
    await _pump(tester, 0.75, () {});
    final logical = tester.getSize(find.byType(Scaffold));
    expect(logical.width, closeTo(1000 / 0.75, 0.5)); // taille logique agrandie…
    final button = tester.getRect(find.byType(ElevatedButton));
    expect(button.right, lessThanOrEqualTo(1000.5)); // …mais rendue dans la fenêtre
    expect(button.bottom, lessThanOrEqualTo(800.5));
  });
}
