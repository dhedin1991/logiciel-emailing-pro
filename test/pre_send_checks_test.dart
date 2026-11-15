import 'package:flutter_test/flutter_test.dart';
import 'package:logiciel_emailing_pro/models/contact.dart';
import 'package:logiciel_emailing_pro/services/pre_send_checks.dart';

Contact _c(String id, String name, {String company = ''}) =>
    Contact(id: id, name: name, email: '$id@x.fr', company: company);

void main() {
  test('variable inconnue ou à une accolade : bloquant', () async {
    final a = await PreSendChecks.run(subject: 'Bonjour', body: 'Cher {{prenom}}, voici une offre intéressante pour vous.', attachmentPaths: [], recipients: []);
    expect(a.any((i) => i.blocking && i.message.contains('{{prenom}}')), isTrue);
    final b = await PreSendChecks.run(subject: 'Bonjour', body: 'Cher {nom}, voici une offre intéressante pour vous.', attachmentPaths: [], recipients: []);
    expect(b.any((i) => i.blocking), isTrue);
  });

  test('pièce jointe annoncée mais absente', () async {
    final r = await PreSendChecks.run(subject: 'Devis', body: 'Veuillez trouver ci-joint notre devis détaillé pour votre projet.', attachmentPaths: [], recipients: []);
    expect(r.any((i) => i.message.contains('pièce jointe')), isTrue);
  });

  test('contacts sans nom avec {{nom}}', () async {
    final r = await PreSendChecks.run(
      subject: 'Salut', body: 'Bonjour {{nom}}, ceci est un message assez long pour passer.',
      attachmentPaths: [], recipients: [_c('1', 'Anna'), _c('2', '')]);
    expect(r.any((i) => i.message.contains('1 contact(s) n\'ont pas de nom')), isTrue);
  });

  test('objet en majuscules et message correct sans alerte inutile', () async {
    final loud = await PreSendChecks.run(subject: 'OFFRE EXCEPTIONNELLE', body: 'Un message suffisamment long pour être correct.', attachmentPaths: [], recipients: []);
    expect(loud.any((i) => i.message.contains('MAJUSCULES')), isTrue);
    final fine = await PreSendChecks.run(subject: 'Votre rendez-vous', body: 'Bonjour {{nom}}, voici le récapitulatif de notre échange.', attachmentPaths: [], recipients: [_c('1', 'Anna')]);
    expect(fine, isEmpty);
  });

  test('faute probable dans le domaine d\'une adresse', () async {
    final r = await PreSendChecks.run(
      subject: 'Salut', body: 'Un message suffisamment long pour être correct.',
      attachmentPaths: [],
      recipients: [Contact(id: '1', name: 'A', email: 'a@gmial.com', company: ''), _c('2', 'B')]);
    expect(r.any((i) => i.message.contains('a@gmial.com') && i.message.contains('gmail.com')), isTrue);
    expect(r.any((i) => i.message.contains('2@x.fr')), isFalse);
  });
}
