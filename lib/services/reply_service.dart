import '../models/email_account.dart';
import 'gmail_api.dart';

/// Détecte qui a répondu depuis une date donnée (adresses expéditrices de la boîte de réception).
/// Les réponses automatiques (absence) comptent comme réponses : on ne relance pas ces personnes.
class ReplyService {
  Future<Set<String>> findRepliers(EmailAccount account, {required DateTime since}) async {
    final h = await GmailApi.headers(account);
    final epoch = since.toUtc().millisecondsSinceEpoch ~/ 1000;
    final ids = await GmailApi.listMessageIds(h, 'in:inbox -from:me after:$epoch', max: 400);
    final messages = await GmailApi.metadataBatch(h, ids, wanted: const ['From']);
    final own = account.email.toLowerCase();
    final result = <String>{};
    for (final m in messages) {
      final email = GmailApi.extractEmail(GmailApi.headerValue(m, 'From'));
      if (email != null && email != own) result.add(email);
    }
    return result;
  }
}
