import 'dart:convert';
import 'package:crypto/crypto.dart';
import '../models/sent_email_log.dart';
import 'history_storage.dart';

/// Levée quand un envoi est refusé parce que la même adresse a déjà reçu
/// le même message aujourd'hui (depuis n'importe quel compte).
class DuplicateSendException implements Exception {
  final List<String> addresses;
  DuplicateSendException(this.addresses);

  @override
  String toString() => addresses.length == 1
      ? 'Non envoyé : ${addresses.first} a déjà reçu ce message aujourd\'hui.'
      : 'Non envoyé : ${addresses.join(', ')} ont déjà reçu ce message aujourd\'hui.';
}

final _emailRe = RegExp(r"[A-Za-z0-9._%+\-']+@[A-Za-z0-9\-]+(?:\.[A-Za-z0-9\-]+)+");

/// Adresses contenues dans un champ (séparées par , ; espace, ou « Nom <a@b.c> »), normalisées.
List<String> extractAddresses(String? field) {
  if (field == null) return const [];
  return _emailRe.allMatches(field).map((m) => normalizeAddress(m.group(0)!)).toSet().toList();
}

/// Minuscules ; pour Gmail, les points et la partie « +étiquette » ne changent pas la boîte.
String normalizeAddress(String raw) {
  final a = raw.trim().toLowerCase();
  final at = a.lastIndexOf('@');
  if (at <= 0) return a;
  var local = a.substring(0, at);
  var domain = a.substring(at + 1);
  if (domain == 'gmail.com' || domain == 'googlemail.com') {
    domain = 'gmail.com';
    final plus = local.indexOf('+');
    if (plus >= 0) local = local.substring(0, plus);
    local = local.replaceAll('.', '');
  }
  return '$local@$domain';
}

String normalizeSubject(String s) {
  var t = s.trim();
  if (t.toUpperCase().startsWith('[TEST]')) t = t.substring(6);
  return t.toLowerCase().replaceAll(RegExp(r'\s+'), ' ').trim();
}

/// Empreinte stable du texte (espaces et casse ignorés).
String bodyFingerprint(String body) {
  final t = body.toLowerCase().replaceAll(RegExp(r'\s+'), ' ').trim();
  if (t.isEmpty) return '';
  return sha1.convert(utf8.encode(t)).toString().substring(0, 20);
}

bool _sameDay(DateTime a, DateTime b) => a.year == b.year && a.month == b.month && a.day == b.day;

bool isTestEntry(SentEmailLog e) => e.subject.trimLeft().toUpperCase().startsWith('[TEST]');

/// Adresses (parmi [addresses]) ayant déjà reçu AUJOURD'HUI ce message : même objet OU même texte,
/// quel que soit le compte expéditeur. Les envois de test sont ignorés. Fonction pure (testable).
Set<String> findDuplicateAddresses({
  required Iterable<SentEmailLog> history,
  required Iterable<String> addresses,
  required String subject,
  required String bodyHash,
  required DateTime now,
}) {
  final wanted = addresses.map(normalizeAddress).toSet();
  final subj = normalizeSubject(subject);
  final found = <String>{};
  for (final e in history) {
    if (!e.success || isTestEntry(e) || !_sameDay(e.sentAt, now)) continue;
    final sameSubject = subj.isNotEmpty && normalizeSubject(e.subject) == subj;
    final sameBody = bodyHash.isNotEmpty && e.bodyHash != null && e.bodyHash == bodyHash;
    if (!sameSubject && !sameBody) continue;
    for (final a in extractAddresses(e.to)) {
      if (wanted.contains(a)) found.add(a);
    }
    for (final a in extractAddresses(e.cc)) {
      if (wanted.contains(a)) found.add(a);
    }
  }
  return found;
}

/// Réservation d'un envoi en cours : empêche deux envois simultanés du même message
/// (deux campagnes en parallèle, relance pendant un envoi lent…).
class SendTicket {
  final List<String> _keys;
  final DuplicateGuard _guard;
  SendTicket._(this._keys, this._guard);

  /// L'envoi a réussi : la réservation reste (l'historique prend le relais).
  void confirm() {}

  /// L'envoi a échoué : l'adresse peut être retentée.
  void release() => _guard._reserved.removeAll(_keys);
}

class DuplicateGuard {
  DuplicateGuard._();
  static final DuplicateGuard instance = DuplicateGuard._();

  final Set<String> _reserved = {};

  static String _day(DateTime d) => '${d.year}-${d.month}-${d.day}';

  /// Vérifie puis réserve. Lève [DuplicateSendException] si une adresse a déjà reçu ce message aujourd'hui.
  Future<SendTicket> acquire({
    required String to,
    String? cc,
    String? bcc,
    required String subject,
    required String body,
    DateTime? now,
    Future<List<SentEmailLog>> Function()? loadHistory,
  }) async {
    final when = now ?? DateTime.now();
    final addresses = {...extractAddresses(to), ...extractAddresses(cc), ...extractAddresses(bcc)}.toList();
    final hash = bodyFingerprint(body);
    final subj = normalizeSubject(subject);

    // Historique : si on ne peut pas le lire, on refuse plutôt que de risquer un doublon.
    final history = await (loadHistory ?? HistoryStorage().loadToday)();

    // Section sans « await » : vérification + réservation indivisibles.
    final dup = findDuplicateAddresses(
      history: history,
      addresses: addresses,
      subject: subject,
      bodyHash: hash,
      now: when,
    ).toSet();
    final day = _day(when);
    final keys = <String>[];
    for (final a in addresses) {
      final k1 = subj.isEmpty ? null : '$day|$a|s|$subj';
      final k2 = hash.isEmpty ? null : '$day|$a|b|$hash';
      if ((k1 != null && _reserved.contains(k1)) || (k2 != null && _reserved.contains(k2))) dup.add(a);
    }
    if (dup.isNotEmpty) throw DuplicateSendException(dup.toList()..sort());
    for (final a in addresses) {
      if (subj.isNotEmpty) keys.add('$day|$a|s|$subj');
      if (hash.isNotEmpty) keys.add('$day|$a|b|$hash');
    }
    _reserved.addAll(keys);
    return SendTicket._(keys, this);
  }

  /// Pour les tests.
  void resetForTests() => _reserved.clear();
}
