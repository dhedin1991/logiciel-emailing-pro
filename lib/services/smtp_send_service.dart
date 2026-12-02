import 'dart:convert';
import 'dart:io';
import 'package:mailer/mailer.dart';
import 'package:mailer/smtp_server.dart';
import 'package:uuid/uuid.dart';
import '../models/email_account.dart';
import '../models/sent_email_log.dart';
import 'history_storage.dart';
import 'mime_utils.dart';

/// Fournisseurs SMTP courants pré-configurés (hôte + port).
class SmtpPreset {
  final String label;
  final String host;
  final int port;
  const SmtpPreset(this.label, this.host, this.port);
}

const smtpPresets = [
  SmtpPreset('GMX (gratuit — mot de passe normal)', 'mail.gmx.com', 587),
  SmtpPreset('Yahoo Mail (gratuit — mot de passe d\'application)', 'smtp.mail.yahoo.com', 465),
  SmtpPreset('AOL Mail (gratuit — mot de passe d\'application)', 'smtp.aol.com', 587),
  SmtpPreset('Zoho Mail (nécessite un plan payant, 1\$/mois)', 'smtp.zoho.com', 465),
  SmtpPreset('Autre (personnalisé)', '', 587),
];

class SmtpSendService {
  final _historyStorage = HistoryStorage();
  final _uuid = const Uuid();

  static SmtpServer _serverFor(EmailAccount account) => SmtpServer(
        account.smtpHost!,
        port: account.smtpPort ?? 587,
        username: account.email,
        password: account.smtpPassword,
        ssl: account.smtpPort == 465,
      );

  /// Ouvre UNE connexion SMTP réutilisable pendant toute une campagne
  /// (au lieu d'une nouvelle connexion + authentification par e-mail).
  Future<PersistentConnection> openConnection(EmailAccount account) async =>
      PersistentConnection(_serverFor(account), timeout: const Duration(seconds: 60));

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
    PersistentConnection? connection,
    Map<String, String> extraHeaders = const {},
    String? messageId,
    String? bodyHash,
  }) async {
    try {
      final toList = MimeUtils.parseAddresses(to, field: 'Destinataire');
      if (toList.isEmpty) throw const FormatException('Aucun destinataire.');
      final ccList = MimeUtils.parseAddresses(cc, field: 'Cc');
      final bccList = MimeUtils.parseAddresses(bcc, field: 'Cci');

      final message = Message()
        ..from = Address(MimeUtils.cleanHeader(account.email),
            MimeUtils.cleanHeader(account.displayName ?? account.email))
        ..recipients.addAll(toList)
        ..ccRecipients.addAll(ccList)
        ..bccRecipients.addAll(bccList)
        ..subject = MimeUtils.cleanHeader(subject)
        ..text = body;
      if (htmlBody != null) message.html = htmlBody;
      extraHeaders.forEach((k, v) => message.headers[k] = MimeUtils.cleanHeader(v));
      for (final path in attachmentPaths) {
        message.attachments.add(FileAttachment(File(path)));
      }
      if (htmlBody != null) {
        // Images intégrées au message : référencées dans le HTML par « cid:identifiant ».
        for (final img in inlineImages) {
          final bytes = base64.decode(img.base64Content.replaceAll(RegExp(r'\s'), ''));
          message.attachments.add(StreamAttachment(Stream<List<int>>.value(bytes), img.mimeType, fileName: img.asciiName)
            ..location = Location.inline
            ..cid = '<${img.contentId}>');
        }
      }

      if (connection != null) {
        await connection.send(message).timeout(const Duration(seconds: 90));
      } else {
        await send(message, _serverFor(account), timeout: const Duration(seconds: 60));
      }
    } catch (e) {
      await _historyStorage.add(SentEmailLog(
        id: _uuid.v4(),
        accountEmail: account.email,
        to: to,
        subject: subject,
        sentAt: DateTime.now(),
        success: false,
        errorMessage: e.toString(),
        messageId: messageId,
        cc: _copies(cc, bcc),
        bodyHash: bodyHash,
      ));
      rethrow;
    }

    await _historyStorage.add(SentEmailLog(
      id: _uuid.v4(),
      accountEmail: account.email,
      to: to,
      subject: subject,
      sentAt: DateTime.now(),
      success: true,
      messageId: messageId,
      cc: _copies(cc, bcc),
      bodyHash: bodyHash,
    ));
  }

  static String? _copies(String? cc, String? bcc) {
    final all = [cc, bcc].where((e) => e != null && e.trim().isNotEmpty).join(', ');
    return all.isEmpty ? null : all;
  }
}
