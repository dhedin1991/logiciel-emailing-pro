import 'package:flutter_test/flutter_test.dart';
import 'package:logiciel_emailing_pro/models/sent_email_log.dart';
import 'package:logiciel_emailing_pro/services/duplicate_guard.dart';

SentEmailLog _log(String to, String subject,
        {String account = 'a@x.fr', DateTime? at, bool ok = true, String? hash, String? cc}) =>
    SentEmailLog(
      id: '${to}_$subject',
      accountEmail: account,
      to: to,
      subject: subject,
      sentAt: at ?? DateTime(2026, 11, 18, 9),
      success: ok,
      bodyHash: hash,
      cc: cc,
    );

final _now = DateTime(2026, 11, 18, 15);

Set<String> _find(List<SentEmailLog> h, String to, String subject, {String body = ''}) =>
    findDuplicateAddresses(
        history: h, addresses: [to], subject: subject, bodyHash: bodyFingerprint(body), now: _now);

void main() {
  setUp(() => DuplicateGuard.instance.resetForTests());

  test('même objet, même adresse, autre compte expéditeur : doublon', () {
    final h = [_log('x@y.fr', 'Offre', account: 'autre@x.fr')];
    expect(_find(h, 'x@y.fr', 'Offre'), {'x@y.fr'});
  });

  test('majuscules, espaces et Re-écritures de l\'adresse ne contournent pas la règle', () {
    final h = [_log('X@Y.fr', '  OFFRE   spéciale ')];
    expect(_find(h, ' x@y.FR', 'offre spéciale'), {'x@y.fr'});
  });

  test('Gmail : points et +étiquette désignent la même boîte', () {
    final h = [_log('jean.dupont@gmail.com', 'Offre')];
    expect(_find(h, 'jeandupont+promo@gmail.com', 'Offre'), isNotEmpty);
    expect(_find(h, 'jeandupont@googlemail.com', 'Offre'), isNotEmpty);
  });

  test('autre objet mais même texte : doublon', () {
    final h = [_log('x@y.fr', 'Objet A', hash: bodyFingerprint('Bonjour Marie'))];
    expect(_find(h, 'x@y.fr', 'Objet B', body: 'bonjour   marie'), {'x@y.fr'});
  });

  test('autre objet et autre texte : autorisé', () {
    final h = [_log('x@y.fr', 'Objet A', hash: bodyFingerprint('Bonjour Marie'))];
    expect(_find(h, 'x@y.fr', 'Objet B', body: 'Tout autre message'), isEmpty);
  });

  test('autre adresse : autorisé', () {
    expect(_find([_log('x@y.fr', 'Offre')], 'z@y.fr', 'Offre'), isEmpty);
  });

  test('envoi d\'hier : autorisé', () {
    final h = [_log('x@y.fr', 'Offre', at: DateTime(2026, 11, 17, 23, 59))];
    expect(_find(h, 'x@y.fr', 'Offre'), isEmpty);
  });

  test('échec précédent : autorisé (rien n\'est parti)', () {
    expect(_find([_log('x@y.fr', 'Offre', ok: false)], 'x@y.fr', 'Offre'), isEmpty);
  });

  test('les tests [TEST] ne comptent jamais', () {
    expect(_find([_log('x@y.fr', '[TEST] Offre')], 'x@y.fr', 'Offre'), isEmpty);
    expect(_find([_log('x@y.fr', 'Offre')], 'x@y.fr', '[TEST] Offre'), {'x@y.fr'});
  });

  test('une adresse reçue en copie compte aussi', () {
    final h = [_log('a@b.fr', 'Offre', cc: 'x@y.fr, q@y.fr')];
    expect(_find(h, 'x@y.fr', 'Offre'), {'x@y.fr'});
  });

  test('plusieurs destinataires dans un champ', () {
    final h = [_log('Marie <m@y.fr>, p@y.fr; z@y.fr', 'Offre')];
    expect(_find(h, 'p@y.fr', 'Offre'), {'p@y.fr'});
  });

  test('objet vide : seul le texte compte', () {
    final h = [_log('x@y.fr', '')];
    expect(_find(h, 'x@y.fr', ''), isEmpty);
  });

  test('guard : un 2e envoi identique est refusé, même sans historique', () async {
    Future<List<SentEmailLog>> none() async => [];
    final t = await DuplicateGuard.instance
        .acquire(to: 'x@y.fr', subject: 'Offre', body: 'Texte', now: _now, loadHistory: none);
    t.confirm();
    expect(
      () => DuplicateGuard.instance
          .acquire(to: 'X@y.fr', subject: 'Offre', body: 'Autre', now: _now, loadHistory: none),
      throwsA(isA<DuplicateSendException>()),
    );
    expect(
      () => DuplicateGuard.instance
          .acquire(to: 'x@y.fr', subject: 'Autre objet', body: 'texte', now: _now, loadHistory: none),
      throwsA(isA<DuplicateSendException>()),
    );
  });

  test('guard : deux envois simultanés, un seul passe', () async {
    Future<List<SentEmailLog>> none() async => [];
    final results = await Future.wait([
      for (var i = 0; i < 5; i++)
        DuplicateGuard.instance
            .acquire(to: 'x@y.fr', subject: 'Offre', body: 'T', now: _now, loadHistory: none)
            .then((_) => true, onError: (_) => false),
    ]);
    expect(results.where((r) => r).length, 1);
  });

  test('guard : après un échec, l\'adresse peut être retentée', () async {
    Future<List<SentEmailLog>> none() async => [];
    final t = await DuplicateGuard.instance
        .acquire(to: 'x@y.fr', subject: 'Offre', body: 'T', now: _now, loadHistory: none);
    t.release();
    await DuplicateGuard.instance
        .acquire(to: 'x@y.fr', subject: 'Offre', body: 'T', now: _now, loadHistory: none);
  });

  test('guard : le lendemain, le même message repart', () async {
    Future<List<SentEmailLog>> none() async => [];
    await DuplicateGuard.instance
        .acquire(to: 'x@y.fr', subject: 'Offre', body: 'T', now: _now, loadHistory: none);
    await DuplicateGuard.instance.acquire(
        to: 'x@y.fr',
        subject: 'Offre',
        body: 'T',
        now: _now.add(const Duration(days: 1)),
        loadHistory: none);
  });

  test('journal : cc et empreinte survivent à l\'enregistrement', () {
    final e = SentEmailLog.fromJson(_log('x@y.fr', 'O', hash: 'abc', cc: 'c@y.fr').toJson());
    expect(e.bodyHash, 'abc');
    expect(e.cc, 'c@y.fr');
  });
}
