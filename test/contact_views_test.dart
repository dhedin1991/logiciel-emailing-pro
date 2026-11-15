import 'package:flutter_test/flutter_test.dart';
import 'package:logiciel_emailing_pro/services/contact_views_storage.dart';

void main() {
  test('une vue enregistrée garde sa recherche, ses filtres et son tri', () {
    const v = ContactView(
      name: 'Clients actifs',
      query: 'dupont',
      status: 'Actif',
      country: 'France',
      sortField: 'email',
      ascending: false,
    );
    final back = ContactView.fromJson(v.toJson());
    expect(back.name, 'Clients actifs');
    expect(back.query, 'dupont');
    expect(back.status, 'Actif');
    expect(back.country, 'France');
    expect(back.tag, isNull);
    expect(back.sortField, 'email');
    expect(back.ascending, isFalse);
  });
}
