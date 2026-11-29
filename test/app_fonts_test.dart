import 'package:flutter_test/flutter_test.dart';
import 'package:logiciel_emailing_pro/services/app_fonts.dart';

void main() {
  test('Inter est la police par défaut et intégrée', () {
    expect(AppFonts.defaultId, 'inter');
    expect(AppFonts.byId('inter').isInter, isTrue);
  });

  test('un identifiant inconnu retombe sur Inter', () {
    expect(AppFonts.byId('nimporte quoi').id, 'inter');
    expect(AppFonts.isValid('nimporte quoi'), isFalse);
  });

  test('les identifiants sont uniques et chaque police système a un nom Windows et Android', () {
    final ids = AppFonts.choices.map((c) => c.id).toSet();
    expect(ids.length, AppFonts.choices.length);
    for (final c in AppFonts.choices.where((c) => !c.isInter)) {
      expect(c.windows, isNotNull, reason: c.id);
      expect(c.android, isNotNull, reason: c.id);
    }
  });
}
