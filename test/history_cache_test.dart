import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:logiciel_emailing_pro/models/sent_email_log.dart';
import 'package:logiciel_emailing_pro/services/history_storage.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';

class _FakePaths extends Fake with MockPlatformInterfaceMixin implements PathProviderPlatform {
  final String dir;
  _FakePaths(this.dir);
  @override
  Future<String?> getApplicationSupportPath() async => dir;
}

SentEmailLog _e(String id, DateTime at, {bool ok = true, String acc = 'a@x.fr'}) =>
    SentEmailLog(id: id, accountEmail: acc, to: '$id@y.fr', subject: 'S', sentAt: at, success: ok);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tmp;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('hist');
    PathProviderPlatform.instance = _FakePaths(tmp.path);
    HistoryStorage.resetCacheForTests();
    File('${tmp.path}/sent_email_history.jsonl.migre').writeAsStringSync('1'); // pas de coffre sécurisé en test
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  test('ajout, lecture, compteur du jour et ordre du plus récent au plus ancien', () async {
    final h = HistoryStorage();
    final now = DateTime.now();
    await h.add(_e('vieux', now.subtract(const Duration(days: 3))));
    await h.add(_e('a', now.subtract(const Duration(minutes: 5))));
    await h.add(_e('b', now, acc: 'autre@x.fr'));
    await h.add(_e('c', now, ok: false));
    final all = await h.loadAll();
    expect(all.length, 4);
    expect(all.last.id, 'vieux');
    expect((await h.loadToday()).length, 3);
    expect(await h.countSuccessToday('a@x.fr'), 1);
    expect(await h.countSuccessToday('autre@x.fr'), 1);
  });

  test('un redémarrage relit le fichier une fois, sans perdre d\'entrée', () async {
    final h = HistoryStorage();
    for (var i = 0; i < 50; i++) {
      await h.add(_e('m$i', DateTime.now().subtract(Duration(minutes: i))));
    }
    HistoryStorage.resetCacheForTests();
    File('${tmp.path}/sent_email_history.jsonl.migre').writeAsStringSync('1');
    final again = await HistoryStorage().loadAll();
    expect(again.length, 50);
    expect(again.first.id, 'm0');
  });

  test('un changement prévient les écrans', () async {
    final before = HistoryStorage.changes.value;
    await HistoryStorage().add(_e('x', DateTime.now()));
    expect(HistoryStorage.changes.value, greaterThan(before));
  });

  test('suppression : le cache est rechargé', () async {
    final h = HistoryStorage();
    await h.add(_e('x', DateTime.now()));
    await h.add(_e('y', DateTime.now()));
    await h.removeEntries({'x'});
    expect((await h.loadAll()).map((e) => e.id), ['y']);
  });

  test('une ligne abîmée est ignorée, le reste s\'affiche', () async {
    final f = File('${tmp.path}/sent_email_history.jsonl');
    f.writeAsStringSync('{pas du json\n');
    await HistoryStorage().add(_e('ok', DateTime.now()));
    expect((await HistoryStorage().loadAll()).map((e) => e.id), ['ok']);
  });
}
