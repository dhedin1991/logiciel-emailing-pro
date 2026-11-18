import 'package:flutter_test/flutter_test.dart';
import 'package:logiciel_emailing_pro/models/contact.dart';
import 'package:logiciel_emailing_pro/services/custom_fields.dart';

void main() {
  test('normalize : minuscules, sans accents ni espaces', () {
    expect(CustomFields.normalize('  Ville '), 'ville');
    expect(CustomFields.normalize('Secteur d\'activité'), 'secteur_d_activite');
    expect(CustomFields.normalize('!!!'), '');
  });

  test('applyCustomFields remplace les champs renseignés', () {
    expect(applyCustomFields('Bonjour de {{ville}} !', {'ville': 'Cotonou'}), 'Bonjour de Cotonou !');
    expect(applyCustomFields('Secteur : {{secteur}}', {'secteur': ''}), 'Secteur : ');
    expect(applyCustomFields('Rien à faire', {}), 'Rien à faire');
  });

  test('applyCustomFields échappe le HTML', () {
    expect(applyCustomFields('{{x}}', {'x': '<b>&'}, html: true), '&lt;b&gt;&amp;');
  });

  test('un contact garde ses champs après sauvegarde JSON', () {
    final c = Contact(id: '1', name: 'A', email: 'a@b.fr', custom: {'ville': 'Porto-Novo'});
    final back = Contact.fromJson(c.toJson());
    expect(back.custom['ville'], 'Porto-Novo');
    expect(Contact.fromJson(Contact(id: '2', name: 'B', email: 'b@b.fr').toJson()).custom, isEmpty);
    expect(c.copyWith(name: 'Z').custom['ville'], 'Porto-Novo');
  });
}
