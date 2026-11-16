import 'dart:io';
import 'package:path_provider/path_provider.dart';
import 'history_storage.dart';

/// Rappel de relance : repère la campagne récente (au moins 5 envois réussis, même objet,
/// même jour) envoyée il y a 3 à 10 jours, et ne la signale qu'une seule fois.
/// L'envoi lui-même reste manuel : le message de relance doit être relu avant de partir.
class FollowUpReminder {
  Future<File> _file() async {
    final dir = await getApplicationSupportDirectory();
    return File('${dir.path}/followup_seen.txt');
  }

  /// Texte du rappel à afficher, ou null s'il n'y a rien à signaler.
  Future<String?> check() async {
    try {
      final now = DateTime.now();
      final history = await HistoryStorage().loadAll();
      final groups = <String, List<DateTime>>{};
      final subjects = <String, String>{};
      for (final e in history) {
        if (!e.success) continue;
        final age = now.difference(e.sentAt).inDays;
        if (age < 3 || age > 10) continue;
        final key = '${e.subject}|${e.sentAt.year}-${e.sentAt.month}-${e.sentAt.day}';
        groups.putIfAbsent(key, () => []).add(e.sentAt);
        subjects[key] = e.subject;
      }
      final f = await _file();
      final seen = await f.exists() ? (await f.readAsLines()).toSet() : <String>{};
      for (final entry in groups.entries) {
        if (entry.value.length < 5 || seen.contains(entry.key)) continue;
        await f.writeAsString('${entry.key}\n', mode: FileMode.append);
        final days = now.difference(entry.value.reduce((a, b) => a.isAfter(b) ? a : b)).inDays;
        final subject = subjects[entry.key] ?? '';
        return 'Campagne « ${subject.isEmpty ? 'sans objet' : subject} » envoyée il y a $days jours : '
            'pensez à relancer les non-répondants (Rédaction › Relancer).';
      }
    } catch (_) {
      // Rappel facultatif : en cas de problème, on ne dit rien.
    }
    return null;
  }
}
