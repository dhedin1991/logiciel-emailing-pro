import 'dart:async';
import '../models/contact.dart';
import '../models/queue_email_item.dart';
import 'account_storage.dart';
import 'bulk_send_queue_service.dart';
import 'campaign_recovery_service.dart';
import 'contact_storage.dart';
import 'history_storage.dart';
import 'message_archive.dart';
import 'mime_utils.dart';
import 'send_jobs_manager.dart';
import 'signature_renderer.dart';
import 'signature_storage.dart';
import 'custom_fields.dart';

class CampaignLaunchException implements Exception {
  final String message;
  CampaignLaunchException(this.message);
  @override
  String toString() => message;
}

String _personalizeText(String text, QueueEmailItem item) => applyCustomFields(
    text
        .replaceAll('{{nom}}', item.name)
        .replaceAll('{{email}}', item.email)
        .replaceAll('{{entreprise}}', item.company),
    item.custom);

String _personalizeHtml(String text, QueueEmailItem item) => applyCustomFields(
    text
        .replaceAll('{{nom}}', escapeHtml(item.name))
        .replaceAll('{{email}}', escapeHtml(item.email))
        .replaceAll('{{entreprise}}', escapeHtml(item.company)),
    item.custom,
    html: true);

/// Lance une campagne à partir de son état sauvegardé (reprise après arrêt ou
/// campagne programmée). Aucune fenêtre n'est ouverte : l'appelant décide.
Future<BulkSendQueueService> launchCampaign(CampaignState state, {bool skipAlreadySent = false}) async {
  final accounts = await AccountStorage().loadAccounts();
  final account = accounts.where((a) => a.email == state.accountEmail).firstOrNull;
  if (account == null) {
    throw CampaignLaunchException('Le compte ${state.accountEmail} n\'existe plus.');
  }

  final allContacts = await ContactStorage().loadContacts();
  final byId = {for (final c in allContacts) c.id: c};
  bool unsubscribed(Contact c) => c.status == 'Ne plus contacter' || c.tags.contains('Ne plus contacter');
  final recipients = state.remainingContactIds
      .map((id) => byId[id])
      .whereType<Contact>()
      .where((c) => !unsubscribed(c))
      .toList();

  if (skipAlreadySent) {
    // Sécurité anti-doublon : jamais de nouvel envoi à une adresse déjà servie depuis le début de cette campagne.
    final history = await HistoryStorage().loadAll();
    final already = history
        .where((e) => e.success && e.accountEmail == account.email && e.sentAt.isAfter(state.startedAt))
        .map((e) => e.to.toLowerCase())
        .toSet();
    recipients.removeWhere((c) => already.contains(c.email.toLowerCase()));
  }

  if (recipients.isEmpty) {
    throw CampaignLaunchException('Plus aucun destinataire à traiter (déjà envoyés, supprimés ou « Ne plus contacter »).');
  }

  final signatures = await SignatureStorage().loadSignatures();
  final signature = signatures.where((s) => s.id == state.signatureId).firstOrNull;

  final messageId = await MessageArchive().add(
    subject: state.subjectTemplate,
    body: state.bodyTemplate,
    accountEmail: account.email,
    recipientCount: recipients.length,
  );
  final queue = BulkSendQueueService();
  queue.configure(
    contacts: recipients,
    minDelayMs: state.minDelayMs,
    maxDelayMs: state.maxDelayMs,
    maxRetries: state.maxRetries,
    maxPerHour: state.maxPerHour,
  );

  await CampaignRecoveryService.save(state.withRemaining(recipients.map((c) => c.id).toList()));

  SendJobsManager.instance.addJob(SendJob(
    id: DateTime.now().microsecondsSinceEpoch.toString(),
    label: '${account.email} — ${recipients.length} destinataire(s)',
    queue: queue,
    startedAt: DateTime.now(),
  ));

  unawaited(queue
      .start(
        account: account,
        subjectTemplate: state.subjectTemplate,
        bodyTemplate: state.bodyTemplate,
        signatureGetter: () => signature,
        personalize: _personalizeText,
        attachmentPaths: state.attachmentPaths,
        htmlBodyTemplate: state.htmlBodyTemplate,
        inlineImages: [
          for (final m in state.inlineImages)
            MimeAttachment(name: m['name'] ?? 'image', mimeType: m['mime'] ?? 'image/png', base64Content: m['b64'] ?? '', contentId: m['cid']),
        ],
        personalizeHtml: _personalizeHtml,
        onProgress: CampaignRecoveryService.updateProgress,
        messageId: messageId,
      )
      .whenComplete(CampaignRecoveryService.clear));

  return queue;
}
