import '../models/email_account.dart';
import 'duplicate_guard.dart';
import 'gmail_send_service.dart';
import 'mime_utils.dart';
import 'package:mailer/mailer.dart' show PersistentConnection;
import 'smtp_send_service.dart';

/// Point d'entrée unique pour envoyer un e-mail, quel que soit le
/// fournisseur du compte (Gmail via OAuth, ou tout autre fournisseur
/// via SMTP + mot de passe d'application).
class EmailDispatchService {
  final _gmailService = GmailSendService();
  final _smtpService = SmtpSendService();

  Future<PersistentConnection> openSmtpConnection(EmailAccount account) =>
      _smtpService.openConnection(account);

  /// Envoie un e-mail. Règle absolue : une même adresse ne reçoit jamais deux fois le même message
  /// dans la même journée, quel que soit le compte expéditeur (lève [DuplicateSendException]).
  /// [isTest] : message de test, hors règle.
  Future<void> sendEmail({
    required EmailAccount account,
    required String to,
    required String subject,
    required String body,
    String? htmlBody,
    String? cc,
    String? bcc,
    List<String> attachmentPaths = const [],
    List<MimeAttachment>? preloadedAttachments,
    List<MimeAttachment> inlineImages = const [],
    PersistentConnection? smtpConnection,
    Map<String, String> extraHeaders = const {},
    String? messageId,
    bool isTest = false,
  }) async {
    SendTicket? ticket;
    if (!isTest) {
      ticket = await DuplicateGuard.instance.acquire(to: to, cc: cc, bcc: bcc, subject: subject, body: body);
    }
    try {
      await _dispatch(
        account: account,
        to: to,
        subject: subject,
        body: body,
        htmlBody: htmlBody,
        cc: cc,
        bcc: bcc,
        attachmentPaths: attachmentPaths,
        preloadedAttachments: preloadedAttachments,
        inlineImages: inlineImages,
        smtpConnection: smtpConnection,
        extraHeaders: extraHeaders,
        messageId: messageId,
        bodyHash: isTest ? null : bodyFingerprint(body),
      );
      ticket?.confirm();
    } catch (_) {
      ticket?.release();
      rethrow;
    }
  }

  Future<void> _dispatch({
    required EmailAccount account,
    required String to,
    required String subject,
    required String body,
    String? htmlBody,
    String? cc,
    String? bcc,
    List<String> attachmentPaths = const [],
    List<MimeAttachment>? preloadedAttachments,
    List<MimeAttachment> inlineImages = const [],
    PersistentConnection? smtpConnection,
    Map<String, String> extraHeaders = const {},
    String? messageId,
    String? bodyHash,
  }) {
    if (account.provider == 'gmail') {
      return _gmailService.sendEmail(
        account: account,
        to: to,
        subject: subject,
        body: body,
        htmlBody: htmlBody,
        cc: cc,
        bcc: bcc,
        attachmentPaths: attachmentPaths,
        preloadedAttachments: preloadedAttachments,
        inlineImages: inlineImages,
        extraHeaders: extraHeaders,
        messageId: messageId,
        bodyHash: bodyHash,
      );
    }
    return _smtpService.sendEmail(
      account: account,
      to: to,
      subject: subject,
      body: body,
      htmlBody: htmlBody,
      cc: cc,
      bcc: bcc,
      attachmentPaths: attachmentPaths,
      preloadedAttachments: preloadedAttachments,
      inlineImages: inlineImages,
      connection: smtpConnection,
      extraHeaders: extraHeaders,
      messageId: messageId,
      bodyHash: bodyHash,
    );
  }
}
