import '../models/email_account.dart';
import 'gmail_api.dart';

class UnsubscribeRequest {
  final String email;
  final String subject;
  final String snippet;
  final DateTime date;
  const UnsubscribeRequest({required this.email, required this.subject, required this.snippet, required this.date});
}

/// Repère dans la boîte Gmail les réponses de personnes qui demandent à ne plus
/// recevoir de messages (mot « désinscription », « stop », « unsubscribe »...).
class UnsubscribeService {
  static const _terms = '(subject:desinscription OR subject:désinscription OR subject:unsubscribe OR subject:stop '
      'OR "me désinscrire" OR "désinscription" OR unsubscribe OR "ne plus recevoir" '
      'OR "ne plus me contacter" OR "me désabonner" OR "retirez-moi")';

  Future<List<UnsubscribeRequest>> scan(EmailAccount account, {required DateTime since}) async {
    final h = await GmailApi.headers(account);
    final epoch = since.toUtc().millisecondsSinceEpoch ~/ 1000;
    final ids = await GmailApi.listMessageIds(h, 'in:inbox -from:me after:$epoch $_terms', max: 200);
    final messages = await GmailApi.metadataBatch(h, ids);
    final own = account.email.toLowerCase();
    final byEmail = <String, UnsubscribeRequest>{};
    for (final m in messages) {
      final email = GmailApi.extractEmail(GmailApi.headerValue(m, 'From'));
      if (email == null || email == own) continue;
      if (email.contains('mailer-daemon') || email.contains('postmaster')) continue;
      final ts = int.tryParse('${m['internalDate']}') ?? 0;
      final req = UnsubscribeRequest(
        email: email,
        subject: GmailApi.headerValue(m, 'Subject') ?? '',
        snippet: (m['snippet'] as String?) ?? '',
        date: DateTime.fromMillisecondsSinceEpoch(ts),
      );
      final existing = byEmail[email];
      if (existing == null || req.date.isAfter(existing.date)) byEmail[email] = req;
    }
    final list = byEmail.values.toList()..sort((a, b) => b.date.compareTo(a.date));
    return list;
  }
}
