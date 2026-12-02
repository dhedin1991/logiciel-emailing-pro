import 'dart:async';
import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:mailer/mailer.dart' show PersistentConnection;
import '../models/contact.dart';
import '../models/email_account.dart';
import '../models/queue_email_item.dart';
import '../models/signature.dart';
import 'duplicate_guard.dart';
import 'email_dispatch_service.dart';
import 'gmail_auth_service.dart';
import 'history_storage.dart';
import 'log_service.dart';
import 'send_settings.dart';
import 'mime_utils.dart';
import 'signature_renderer.dart';

/// File d'attente d'envoi strictement séquentielle : un seul e-mail est
/// traité à la fois (lecture -> génération -> connexion -> envoi ->
/// vérification -> journalisation -> passage au suivant). Ne remplace
/// aucun service existant : EmailDispatchService reste le seul point
/// d'envoi réel, ce module l'orchestre simplement un destinataire à la fois.
/// Ajoute un pied de page à la fin du HTML ; dans un document complet (Studio E-mail), avant </body>.
String _appendHtmlFooter(String html, String footer) {
  final i = html.toLowerCase().lastIndexOf('</body>');
  return i < 0 ? '$html$footer' : '${html.substring(0, i)}$footer${html.substring(i)}';
}

/// Message tel qu'il part réellement (signature + pied de page de désinscription).
/// Partagé avec l'aperçu pour que la vérification des doublons voie exactement le même texte.
ComposedBody composeFinalBody(String personalizedBody, Signature? signature, String? personalizedHtml) {
  final baseComposed = composeBody(personalizedBody, signature, bodyHtml: personalizedHtml);
  final optOut = SendSettings.instance;
  return optOut.optOutFooter
      ? ComposedBody(
          '${baseComposed.text}\n\n--\n${optOut.optOutText}',
          baseComposed.html == null
              ? null
              : _appendHtmlFooter(baseComposed.html!,
                  '<p style="font-family:Arial,Helvetica,sans-serif;font-size:12px;color:#6b7280;">${escapeHtml(optOut.optOutText)}</p>'),
        )
      : baseComposed;
}

class BulkSendQueueService extends ChangeNotifier {
  final EmailDispatchService _dispatchService;
  BulkSendQueueService({EmailDispatchService? dispatchService})
      : _dispatchService = dispatchService ?? EmailDispatchService();

  final List<QueueEmailItem> items = [];
  final List<QueueLogEntry> logs = [];

  bool isRunning = false;
  bool isPaused = false;
  bool isCancelled = false;
  String? abortReason;

  /// Identifiant du message d'origine dans l'archive (lié à chaque ligne d'historique).
  String? archiveMessageId;
  DateTime? _startedAt;

  int minDelayMs = 1500;
  int maxDelayMs = 1500;
  int maxRetries = 1;

  /// Nombre maximum d'e-mails par heure pour un même compte (0 = illimité).
  /// Protège la réputation du compte : un rythme trop rapide fait classer les messages en spam.
  int maxPerHour = 0;
  DateTime? quotaWaitUntil;
  static final Map<String, List<DateTime>> _hourlySends = {};

  Future<void> _waitForQuota(String accountEmail) async {
    if (maxPerHour <= 0) return;
    final list = _hourlySends.putIfAbsent(accountEmail, () => []);
    while (!isCancelled) {
      final cutoff = DateTime.now().subtract(const Duration(hours: 1));
      list.removeWhere((t) => t.isBefore(cutoff));
      if (list.length < maxPerHour) break;
      quotaWaitUntil = list.first.add(const Duration(hours: 1));
      notifyListeners();
      await Future.delayed(const Duration(seconds: 5));
    }
    if (quotaWaitUntil != null) {
      quotaWaitUntil = null;
      notifyListeners();
    }
  }

  PersistentConnection? _smtpConnection;

  Future<void> _closeSmtp() async {
    final c = _smtpConnection;
    _smtpConnection = null;
    try {
      await c?.close();
    } catch (_) {}
  }

  EmailAccount? _lastAccount;
  String? _lastSubjectTemplate;
  String? _lastBodyTemplate;
  Signature? Function()? _lastSignatureGetter;
  String Function(String template, QueueEmailItem item)? _lastPersonalize;
  List<String>? _lastAttachmentPaths;
  String? _lastHtmlBodyTemplate;
  List<MimeAttachment> _lastInlineImages = const [];
  String Function(String template, QueueEmailItem item)? _lastPersonalizeHtml;

  // Rafraîchissement d'écran limité : au plus ~5 fois par seconde, au lieu
  // d'environ 6 fois PAR e-mail (cause de ralentissements en masse).
  DateTime _lastNotify = DateTime.fromMillisecondsSinceEpoch(0);
  static const _maxLogs = 300;

  void _notifyThrottled() {
    final now = DateTime.now();
    if (now.difference(_lastNotify).inMilliseconds < 200) return;
    _lastNotify = now;
    notifyListeners();
  }

  EmailAccount? get lastAccount => _lastAccount;
  DateTime? get startedAt => _startedAt;

  int get totalCount => items.length;
  int get sentCount => items.where((i) => i.status == QueueItemStatus.sent).length;
  int get duplicateCount => items.where((i) => i.status == QueueItemStatus.skipped && (i.lastError ?? '').contains('déjà reçu')).length;
  int get failedCount => items.where((i) => i.status == QueueItemStatus.failed).length;
  int get remainingCount => items
      .where((i) => i.status == QueueItemStatus.waiting || i.status == QueueItemStatus.retrying)
      .length;

  Duration get elapsed => _startedAt == null ? Duration.zero : DateTime.now().difference(_startedAt!);

  Duration get estimatedRemaining {
    final done = sentCount + failedCount;
    if (done == 0 || _startedAt == null) return Duration.zero;
    final avgMs = elapsed.inMilliseconds / done;
    return Duration(milliseconds: (avgMs * remainingCount).round());
  }

  void configure({required List<Contact> contacts, int minDelayMs = 1500, int maxDelayMs = 1500, int maxRetries = 1, int maxPerHour = 0}) {
    items
      ..clear()
      ..addAll(contacts.map((c) => QueueEmailItem(contactId: c.id, name: c.name, email: c.email, company: c.company, custom: c.custom)));
    logs.clear();
    this.minDelayMs = minDelayMs;
    this.maxDelayMs = maxDelayMs.clamp(minDelayMs, 1 << 30);
    this.maxRetries = maxRetries;
    this.maxPerHour = maxPerHour;
    quotaWaitUntil = null;
    isCancelled = false;
    isPaused = false;
    isRunning = false;
    abortReason = null;
    notifyListeners();
  }

  Future<void> start({
    required EmailAccount account,
    required String subjectTemplate,
    required String bodyTemplate,
    required Signature? Function() signatureGetter,
    required String Function(String template, QueueEmailItem item) personalize,
    required List<String> attachmentPaths,
    String? htmlBodyTemplate,
    List<MimeAttachment> inlineImages = const [],
    String Function(String template, QueueEmailItem item)? personalizeHtml,
    Future<void> Function(List<QueueEmailItem> items)? onProgress,
    String? messageId,
  }) async {
    if (messageId != null) archiveMessageId = messageId;
    _lastHtmlBodyTemplate = htmlBodyTemplate;
    _lastInlineImages = inlineImages;
    _lastPersonalizeHtml = personalizeHtml;
    _lastAccount = account;
    _lastSubjectTemplate = subjectTemplate;
    _lastBodyTemplate = bodyTemplate;
    _lastSignatureGetter = signatureGetter;
    _lastPersonalize = personalize;
    _lastAttachmentPaths = attachmentPaths;

    isRunning = true;
    isCancelled = false;
    isPaused = false;
    _startedAt = DateTime.now();
    notifyListeners();

    // Pièces jointes lues et encodées UNE seule fois pour toute la campagne.
    List<MimeAttachment>? preloaded;
    if (account.provider == 'gmail' && attachmentPaths.isNotEmpty) {
      try {
        preloaded = await MimeUtils.loadAttachments(attachmentPaths);
      } catch (e) {
        abortReason = 'Pièce jointe illisible : $e';
        isRunning = false;
        notifyListeners();
        return;
      }
    }

    // Limite quotidienne du compte : la campagne s'arrête d'elle-même avant que le fournisseur ne bloque le compte.
    final dailyLimit = SendSettings.instance.dailyLimitFor(account.provider);
    final stopAt = dailyLimit <= 0 ? 0 : (dailyLimit * SendSettings.instance.stopPercent / 100).floor();
    var alreadyToday = 0;
    if (stopAt > 0) {
      try {
        alreadyToday = await HistoryStorage().countSuccessToday(account.email);
      } catch (e) {
        // Par prudence : sans l'historique du jour, on ne sait pas combien ce compte a déjà envoyé.
        abortReason = 'Envoi non lancé : l\'historique du jour est illisible, la limite quotidienne de '
            '${account.email} ne peut pas être vérifiée. Rien n\'est parti. Réessayez dans un instant ($e).';
        isRunning = false;
        notifyListeners();
        return;
      }
    }
    var processed = 0;
    var failStreak = 0;

    try {
    for (final item in items) {
      if (isCancelled) break;
      final streakLimit = SendSettings.instance.failStreakStop;
      if (streakLimit > 0 && failStreak >= streakLimit) {
        abortReason = 'Campagne arrêtée : $failStreak envois ont échoué d\'affilée. Vérifiez le compte, la connexion '
            'et les adresses, puis utilisez « Réessayer les échecs » ou relancez les adresses restantes.';
        break;
      }
      if (stopAt > 0 && alreadyToday + sentCount >= stopAt) {
        abortReason = 'Limite quotidienne atteinte pour ${account.email} ($stopAt mails sur $dailyLimit). '
            'Reprenez demain : les adresses restantes n\'ont pas été envoyées.';
        break;
      }

      while (isPaused && !isCancelled) {
        await Future.delayed(const Duration(milliseconds: 200));
      }
      if (isCancelled) break;
      if (item.status == QueueItemStatus.sent) continue;

      await _waitForQuota(account.email);
      if (isCancelled) break;

      var attempt = 0;
      var success = false;
      var duplicateSkipped = false;

      while (attempt <= maxRetries && !success && !isCancelled) {
        attempt++;
        item.attempts = attempt;
        item.status = attempt == 1 ? QueueItemStatus.preparing : QueueItemStatus.retrying;
        _notifyThrottled();

        final personalizedSubject = personalize(subjectTemplate, item);
        final personalizedBody = personalize(bodyTemplate, item);
        final personalizedHtml = htmlBodyTemplate == null
            ? null
            : (personalizeHtml ?? personalize)(htmlBodyTemplate, item);
        final composed = composeFinalBody(personalizedBody, signatureGetter(), personalizedHtml);

        item.status = QueueItemStatus.connectingSmtp;
        _notifyThrottled();
        final stopwatch = Stopwatch()..start();

        try {
          item.status = QueueItemStatus.sending;
          _notifyThrottled();

          if (account.provider != 'gmail' && _smtpConnection == null) {
            _smtpConnection = await _dispatchService.openSmtpConnection(account);
          }
          // Filet de sécurité : si un envoi ne répond jamais, la campagne n'est pas figée.
          await _dispatchService.sendEmail(
            account: account,
            to: item.email,
            subject: personalizedSubject,
            body: composed.text,
            htmlBody: composed.html,
            attachmentPaths: attachmentPaths,
            preloadedAttachments: preloaded,
            inlineImages: inlineImages,
            smtpConnection: _smtpConnection,
            // Lien « se désinscrire » natif des messageries (améliore la délivrabilité) :
            // la demande arrive par e-mail sur le compte expéditeur.
            extraHeaders: {
              'List-Unsubscribe': '<mailto:${account.email}?subject=Desinscription>',
            },
            messageId: archiveMessageId,
          ).timeout(const Duration(minutes: 3));

          item.status = QueueItemStatus.verifying;
          _notifyThrottled();
          stopwatch.stop();

          if (maxPerHour > 0) _hourlySends.putIfAbsent(account.email, () => []).add(DateTime.now());
          item.status = QueueItemStatus.sent;
          item.sentAt = DateTime.now();
          item.durationMs = stopwatch.elapsedMilliseconds;
          success = true;

          logs.insert(0, QueueLogEntry(
            time: DateTime.now(),
            email: item.email,
            smtpServer: account.provider == 'gmail' ? 'Gmail API' : (account.smtpHost ?? '-'),
            success: true,
            durationMs: stopwatch.elapsedMilliseconds,
          ));
          if (logs.length > _maxLogs) logs.removeRange(_maxLogs, logs.length);
        } on DuplicateSendException catch (e) {
          // Règle « même message, même adresse, même jour » : pas un échec, pas de nouvel essai.
          stopwatch.stop();
          item.status = QueueItemStatus.skipped;
          item.lastError = e.toString();
          logs.insert(0, QueueLogEntry(
            time: DateTime.now(),
            email: item.email,
            smtpServer: 'Ignoré (déjà reçu aujourd\'hui)',
            success: false,
            durationMs: 0,
            errorMessage: e.toString(),
          ));
          if (logs.length > _maxLogs) logs.removeRange(_maxLogs, logs.length);
          duplicateSkipped = true;
          break;
        } catch (e) {
          stopwatch.stop();
          item.lastError = e.toString();
          logs.insert(0, QueueLogEntry(
            time: DateTime.now(),
            email: item.email,
            smtpServer: account.provider == 'gmail' ? 'Gmail API' : (account.smtpHost ?? '-'),
            success: false,
            durationMs: stopwatch.elapsedMilliseconds,
            errorMessage: e.toString(),
          ));
          if (logs.length > _maxLogs) logs.removeRange(_maxLogs, logs.length);
          // La connexion SMTP a peut-être été coupée : on en rouvre une au prochain essai.
          await _closeSmtp();

          // Une connexion expirée/révoquée touche TOUT le compte, pas ce seul
          // destinataire : inutile (et très long) de retenter sur chacun des
          // suivants — on arrête la campagne immédiatement.
          if (e is GmailReauthRequiredException) {
            item.status = QueueItemStatus.failed;
            abortReason = e.toString();
            for (final remaining in items) {
              if (remaining.status == QueueItemStatus.waiting) {
                remaining.status = QueueItemStatus.skipped;
              }
            }
            isCancelled = true;
            notifyListeners();
            isRunning = false;
            notifyListeners();
            return;
          }

          if (attempt > maxRetries) {
            item.status = QueueItemStatus.failed;
          }
        }
        _notifyThrottled();
      }

      if (duplicateSkipped) {
        try {
          await onProgress?.call(items);
        } catch (_) {}
        continue; // aucun envoi : pas de délai à attendre
      }

      if (isCancelled) {
        item.status = QueueItemStatus.cancelled;
        notifyListeners();
        break;
      }

      if (item.status == QueueItemStatus.failed) {
        failStreak++;
      } else if (item.status == QueueItemStatus.sent) {
        failStreak = 0;
      }

      // Progression sauvegardée (reprise possible si l'application s'arrête).
      try {
        await onProgress?.call(items);
      } catch (_) {}

      // Délai configurable (fixe ou aléatoire dans une plage) avant le suivant.
      final delay = minDelayMs == maxDelayMs
          ? minDelayMs
          : minDelayMs + Random().nextInt(maxDelayMs - minDelayMs + 1);
      await Future.delayed(Duration(milliseconds: delay));

      // Pause plus longue toutes les N adresses (réglée dans Paramètres › Envoi).
      processed++;
      final cfg = SendSettings.instance;
      if (cfg.pauseEvery > 0 && processed % cfg.pauseEvery == 0 && item != items.last) {
        quotaWaitUntil = DateTime.now().add(Duration(seconds: cfg.pauseSeconds));
        notifyListeners();
        for (var s = 0; s < cfg.pauseSeconds && !isCancelled; s++) {
          await Future.delayed(const Duration(seconds: 1));
        }
        quotaWaitUntil = null;
        notifyListeners();
      }
    }

    } finally {
      await _closeSmtp();
    }

    isRunning = false;
    notifyListeners();
    await LogService().log(
        'Envoi en masse terminé : $sentCount envoyé(s), $failedCount échec(s), $duplicateCount ignoré(s) (déjà reçu aujourd\'hui) sur $totalCount, compte ${_lastAccount?.email ?? '?'}');
  }

  bool get canRetryFailed => !isRunning && failedCount > 0 && _lastAccount != null;

  /// Relance uniquement les envois échoués, avec les mêmes réglages que la
  /// dernière campagne (compte, message, pièces jointes, personnalisation).
  Future<void> retryFailed() async {
    if (!canRetryFailed) return;
    for (final item in items) {
      if (item.status == QueueItemStatus.failed) {
        item.status = QueueItemStatus.waiting;
        item.lastError = null;
      }
    }
    notifyListeners();
    await start(
      account: _lastAccount!,
      subjectTemplate: _lastSubjectTemplate!,
      bodyTemplate: _lastBodyTemplate!,
      signatureGetter: _lastSignatureGetter!,
      personalize: _lastPersonalize!,
      attachmentPaths: _lastAttachmentPaths!,
      htmlBodyTemplate: _lastHtmlBodyTemplate,
      inlineImages: _lastInlineImages,
      personalizeHtml: _lastPersonalizeHtml,
    );
  }

  void pause() {
    isPaused = true;
    notifyListeners();
  }

  void resume() {
    isPaused = false;
    notifyListeners();
  }

  void cancel() {
    isCancelled = true;
    isPaused = false;
    notifyListeners();
  }
}
