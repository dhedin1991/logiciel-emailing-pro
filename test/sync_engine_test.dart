import 'package:flutter_test/flutter_test.dart';
import 'package:logiciel_emailing_pro/services/sync_engine.dart';
import 'package:logiciel_emailing_pro/services/backup_crypto.dart';

Map<String, dynamic> c(String id, String name) => {'id': id, 'name': name};
String idOf(Map<String, dynamic> m) => m['id'] as String;
Map<String, String> baseOf(List<Map<String, dynamic>> l) => SyncMerge.baseOf(l, idOf);

void main() {
  dedupeTests();
  test('première synchro : réunion sans aucune suppression', () {
    final r = SyncMerge.merge(
      local: [c('1', 'A'), c('2', 'B')],
      remote: [c('2', 'B'), c('3', 'C')],
      base: null,
      idOf: idOf,
    );
    expect(r.items.map(idOf).toSet(), {'1', '2', '3'});
    expect(r.added, 1);
    expect(r.removed, 0);
  });

  test('un contact ajouté sur l\'autre appareil arrive ici', () {
    final base = baseOf([c('1', 'A')]);
    final r = SyncMerge.merge(
      local: [c('1', 'A')],
      remote: [c('1', 'A'), c('2', 'B')],
      base: base,
      idOf: idOf,
    );
    expect(r.items.map(idOf).toSet(), {'1', '2'});
    expect(r.added, 1);
  });

  test('une modification distante est reprise, une modification locale est gardée', () {
    final base = baseOf([c('1', 'A'), c('2', 'B')]);
    final r = SyncMerge.merge(
      local: [c('1', 'A'), c('2', 'B-local')],
      remote: [c('1', 'A-distant'), c('2', 'B')],
      base: base,
      idOf: idOf,
    );
    final byId = {for (final i in r.items) idOf(i): i['name']};
    expect(byId['1'], 'A-distant');
    expect(byId['2'], 'B-local');
  });

  test('une suppression distante est appliquée ici', () {
    final base = baseOf([c('1', 'A'), c('2', 'B')]);
    final r = SyncMerge.merge(local: [c('1', 'A'), c('2', 'B')], remote: [c('1', 'A')], base: base, idOf: idOf);
    expect(r.items.map(idOf), ['1']);
    expect(r.removed, 1);
  });

  test('une suppression locale est envoyée au cloud (pas de résurrection)', () {
    final base = baseOf([c('1', 'A'), c('2', 'B')]);
    final r = SyncMerge.merge(local: [c('1', 'A')], remote: [c('1', 'A'), c('2', 'B')], base: base, idOf: idOf);
    expect(r.items.map(idOf), ['1']);
    expect(r.removedRemote, 1);
  });

  test('modifié ici et supprimé là-bas : l\'élément modifié est conservé', () {
    final base = baseOf([c('1', 'A')]);
    final r = SyncMerge.merge(local: [c('1', 'A-modifié')], remote: [], base: base, idOf: idOf);
    expect(r.items.single['name'], 'A-modifié');
  });

  test('cloud sans données : rien n\'est supprimé', () {
    final base = baseOf([c('1', 'A')]);
    final r = SyncMerge.merge(local: [c('1', 'A')], remote: null, base: base, idOf: idOf);
    expect(r.items.map(idOf), ['1']);
    expect(r.removed, 0);
  });

  test('garde-fou : cloud vidé par erreur n\'efface pas cet appareil', () {
    final many = [for (var i = 0; i < 40; i++) c('$i', 'N$i')];
    final r = SyncMerge.merge(local: many, remote: [], base: baseOf(many), idOf: idOf);
    expect(r.warning, isNotNull);
    expect(r.items.length, 40);
  });

  test('chiffrement de synchro : aller-retour et mauvais code refusé', () async {
    final enc = await BackupCrypto.encryptSync('[{"email":"a@b.fr","smtpPassword":"secret"}]', 'code-de-synchro-1234567890');
    expect(enc.contains('secret'), isFalse);
    expect(await BackupCrypto.decryptSync(enc, 'code-de-synchro-1234567890'), contains('smtpPassword'));
    expect(() => BackupCrypto.decryptSync(enc, 'autre-code-0000000000000000'), throwsA(isA<BackupWrongPassphrase>()));
  });
}

void dedupeTests() {
  test('doublons de contacts par adresse : un seul survivant, listes remappées', () {
    final items = [
      {'id': 'b', 'email': 'A@x.fr', 'name': '', 'phone': '01', 'tags': ['x']},
      {'id': 'a', 'email': 'a@x.fr', 'name': 'Anna', 'phone': '', 'tags': ['y']},
      {'id': 'c', 'email': 'c@x.fr', 'name': 'Carl', 'phone': '', 'tags': <String>[]},
    ];
    final r = dedupeContactsByEmail(items);
    expect(r.items.length, 2);
    final survivor = r.items.firstWhere((i) => i['id'] == 'a');
    expect(survivor['name'], 'Anna');
    expect(survivor['phone'], '01');
    expect((survivor['tags'] as List).toSet(), {'x', 'y'});
    expect(r.idMap, {'b': 'a'});
    final lists = remapListContactIds([
      {'id': 'L', 'contactIds': ['b', 'c']}
    ], r.idMap);
    expect(lists.single['contactIds'], ['a', 'c']);
  });
}
