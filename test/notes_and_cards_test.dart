import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:logiciel_emailing_pro/services/note_storage.dart';
import 'package:logiciel_emailing_pro/widgets/settings_card.dart';

void main() {
  test('notes : titre affiché, recherche et tri (épinglées d\'abord)', () {
    final a = Note(id: '1', title: '', body: 'Appeler Marie\nDemain', updatedAt: DateTime(2026, 1, 1));
    final b = Note(id: '2', title: 'Idées', body: 'x', pinned: true, updatedAt: DateTime(2025, 1, 1));
    final c = Note(id: '3', title: 'Récente', body: 'y', updatedAt: DateTime(2026, 6, 1));
    expect(a.displayTitle, 'Appeler Marie');
    expect(Note(id: '4').displayTitle, 'Note vide');
    expect(a.matches('demain'), isTrue);
    expect(a.matches('zzz'), isFalse);
    final sorted = [a, b, c]..sort(Note.compare);
    expect(sorted.map((n) => n.id), ['2', '3', '1']);
  });

  test('notes : aller-retour JSON', () {
    final n = Note(id: 'z', title: 't', body: 'b', pinned: true);
    final back = Note.fromJson(n.toJson());
    expect(back.id, 'z');
    expect(back.pinned, isTrue);
    expect(back.body, 'b');
  });

  testWidgets('CardGrid : deux colonnes en grand écran, une seule en petit', (tester) async {
    Future<void> pump(double w) async {
      tester.view.physicalSize = Size(w, 900);
      tester.view.devicePixelRatio = 1.0;
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: CardGrid(children: [
              for (var i = 0; i < 4; i++) SizedBox(key: ValueKey('c$i'), height: 80, child: Text('carte $i')),
            ]),
          ),
        ),
      ));
    }

    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await pump(1300);
    expect(tester.getTopLeft(find.byKey(const ValueKey('c1'))).dx, greaterThan(300));
    expect(tester.getTopLeft(find.byKey(const ValueKey('c1'))).dy, tester.getTopLeft(find.byKey(const ValueKey('c0'))).dy);

    await pump(500);
    expect(tester.getTopLeft(find.byKey(const ValueKey('c1'))).dx, tester.getTopLeft(find.byKey(const ValueKey('c0'))).dx);
  });
}
