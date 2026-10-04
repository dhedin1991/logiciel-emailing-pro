import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:logiciel_emailing_pro/services/contact_import_service.dart';

Future<String> _write(String name, List<int> bytes) async {
  final dir = await Directory.systemTemp.createTemp('import_test');
  final file = File('${dir.path}/$name');
  await file.writeAsBytes(bytes);
  return file.path;
}

void main() {
  final service = ContactImportService();

  test('CSV français avec point-virgule et fins de ligne Windows', () async {
    final path = await _write('a.csv', utf8.encode('Nom;Email;Entreprise\r\nDupont;d@x.fr;Acme\r\nMarie;m@y.com;Beta\r\n'));
    final r = await service.importFromFileDetailed(path);
    expect(r.contacts.length, 2);
    expect(r.contacts.first.email, 'd@x.fr');
    expect(r.contacts.first.name, 'Dupont');
    expect(r.contacts.first.company, 'Acme');
  });

  test('CSV avec virgules classiques', () async {
    final path = await _write('b.csv', utf8.encode('name,email\nPaul,p@z.org\n'));
    final r = await service.importFromFileDetailed(path);
    expect(r.contacts.single.email, 'p@z.org');
  });

  test('fichier enregistré en ANSI (accents) lu correctement', () async {
    final path = await _write('c.csv', latin1.encode('Nom;Email\nÉlodie;e@x.fr\n'));
    final r = await service.importFromFileDetailed(path);
    expect(r.contacts.single.name, 'Élodie');
  });

  test('adresses invalides et doublons sont rejetés avec la raison', () async {
    final path = await _write('d.csv', utf8.encode('Nom;Email\nA;a@x.fr\nB;pas-une-adresse\nC;A@X.fr\nD;\n'));
    final r = await service.importFromFileDetailed(path);
    expect(r.contacts.length, 1);
    expect(r.rejected.length, 3);
    expect(r.duplicatesInFile, 1);
  });

  test('colonne e-mail détectée sans en-tête reconnu', () async {
    final path = await _write('e.csv', utf8.encode('Col1;Col2\nJean;j@x.fr\nAnna;a@y.fr\n'));
    final r = await service.importFromFileDetailed(path);
    expect(r.contacts.map((c) => c.email), ['j@x.fr', 'a@y.fr']);
  });

  test('fichier texte : une adresse par ligne ou « Nom, adresse »', () async {
    final path = await _write('f.txt', utf8.encode('x@y.fr\nLuc, l@z.com\nrien ici\n'));
    final r = await service.importFromFileDetailed(path);
    expect(r.contacts.length, 2);
    expect(r.rejected.length, 1);
  });
}
