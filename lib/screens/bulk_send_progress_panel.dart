import 'dart:convert';
import 'dart:io' show Platform;
import 'dart:typed_data';
import 'package:csv/csv.dart';
import 'package:flutter/material.dart';
import '../models/queue_email_item.dart';
import '../services/bulk_send_queue_service.dart';
import '../services/deliverability_service.dart';
import '../services/contact_storage.dart';
import '../services/file_save_util.dart';

String _statusIcon(QueueItemStatus status) {
  switch (status) {
    case QueueItemStatus.waiting:
      return '☐';
    case QueueItemStatus.preparing:
      return '⟳';
    case QueueItemStatus.connectingSmtp:
      return '🔌';
    case QueueItemStatus.sending:
      return '📤';
    case QueueItemStatus.verifying:
      return '🔎';
    case QueueItemStatus.sent:
      return '✔';
    case QueueItemStatus.failed:
      return '⚠';
    case QueueItemStatus.retrying:
      return '↻';
    case QueueItemStatus.skipped:
      return '⏭';
    case QueueItemStatus.cancelled:
      return '✖';
  }
}

String _statusLabel(QueueItemStatus status) {
  switch (status) {
    case QueueItemStatus.waiting:
      return 'En attente';
    case QueueItemStatus.preparing:
      return 'Préparation';
    case QueueItemStatus.connectingSmtp:
      return 'Connexion SMTP';
    case QueueItemStatus.sending:
      return 'Envoi';
    case QueueItemStatus.verifying:
      return 'Vérification';
    case QueueItemStatus.sent:
      return 'Accepté';
    case QueueItemStatus.failed:
      return 'Échec';
    case QueueItemStatus.retrying:
      return 'Nouvelle tentative';
    case QueueItemStatus.skipped:
      return 'Ignoré';
    case QueueItemStatus.cancelled:
      return 'Annulé';
  }
}

String _formatDuration(Duration d) {
  final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
  final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
  return '${d.inHours > 0 ? '${d.inHours}:' : ''}$m:$s';
}

class BulkSendProgressPanel extends StatefulWidget {
  final BulkSendQueueService queue;
  const BulkSendProgressPanel({super.key, required this.queue});

  @override
  State<BulkSendProgressPanel> createState() => _BulkSendProgressPanelState();
}

class _BulkSendProgressPanelState extends State<BulkSendProgressPanel> {
  bool _autoScheduled = false;
  String? _autoNote;
  bool _autoWarn = false;

  /// Un peu après la fin d'une campagne Gmail, cherche les refus renvoyés par les
  /// serveurs des destinataires (adresse inexistante, boîte pleine...) et les signale.
  Future<void> _autoCheckBounces(BulkSendQueueService q) async {
    await Future.delayed(const Duration(seconds: 60));
    if (!mounted) return;
    final account = q.lastAccount;
    final since = q.startedAt;
    if (account == null || since == null) return;
    try {
      final bounces = await DeliverabilityService()
          .findBounces(account, since: since.subtract(const Duration(minutes: 1)));
      final accepted = q.items
          .where((i) => i.status == QueueItemStatus.sent)
          .map((i) => i.email.toLowerCase())
          .toSet();
      final mine = bounces.map((b) => b.address.toLowerCase()).where(accepted.contains).toSet();
      if (!mounted) return;
      setState(() {
        if (mine.isEmpty) {
          _autoNote = 'Vérification automatique : aucun refus signalé pour l\'instant. '
              'D\'autres peuvent arriver plus tard ; un message non reçu est souvent classé en indésirable.';
          _autoWarn = false;
        } else {
          _autoNote = 'Vérification automatique : ${mine.length} adresse(s) ont refusé le message après envoi. '
              'Utilisez « Vérifier la réception » pour les voir et les marquer « Ne plus contacter ».';
          _autoWarn = true;
        }
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _autoNote = 'Vérification automatique impossible (connexion ou autorisation Gmail). '
            'Vous pouvez réessayer avec « Vérifier la réception ».';
        _autoWarn = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: widget.queue,
      builder: (context, _) {
        final q = widget.queue;
        if (!q.isRunning &&
            !_autoScheduled &&
            q.sentCount > 0 &&
            q.remainingCount == 0 &&
            q.lastAccount?.provider == 'gmail') {
          _autoScheduled = true;
          _autoCheckBounces(q);
        }
        final progress = q.totalCount == 0 ? 0.0 : (q.sentCount + q.failedCount) / q.totalCount;
        final current = q.items.firstWhere(
          (i) => i.status != QueueItemStatus.waiting &&
              i.status != QueueItemStatus.sent &&
              i.status != QueueItemStatus.failed &&
              i.status != QueueItemStatus.cancelled,
          orElse: () => QueueEmailItem(contactId: '', name: '-', email: '-'),
        );

        return AlertDialog(
          title: const Text('Envoi en cours'),
          content: SizedBox(
            width: 600,
            height: 550,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                LinearProgressIndicator(value: progress),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 16,
                  runSpacing: 4,
                  children: [
                    Text('Acceptés par le serveur : ${q.sentCount}/${q.totalCount}'),
                    Text('Restants : ${q.remainingCount}'),
                    Text('Échecs : ${q.failedCount}'),
                    Text('Écoulé : ${_formatDuration(q.elapsed)}'),
                    Text('Restant estimé : ${_formatDuration(q.estimatedRemaining)}'),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  q.isRunning ? 'En cours : ${current.email} (${_statusLabel(current.status)})' : 'Arrêté',
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                if (!q.isRunning && q.abortReason != null)
                  Container(
                    margin: const EdgeInsets.only(top: 8),
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: Colors.red.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Icon(Icons.error_outline, color: Colors.red, size: 20),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Campagne arrêtée : ${q.abortReason}',
                            style: const TextStyle(color: Colors.red),
                          ),
                        ),
                      ],
                    ),
                  ),
                if (_autoScheduled && !q.isRunning)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      _autoNote ?? 'Vérification automatique des refus dans 1 minute…',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: _autoNote == null ? Colors.grey.shade600 : (_autoWarn ? Colors.orange : Colors.green),
                      ),
                    ),
                  ),
                if (q.isRunning)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      Platform.isAndroid
                          ? 'Gardez l\'application ouverte et l\'écran allumé jusqu\'à la fin de l\'envoi.'
                          : 'Ne fermez pas le logiciel pendant l\'envoi : le PC reste éveillé tant qu\'il tourne.',
                      style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
                    ),
                  ),
                if (q.isRunning && q.quotaWaitUntil != null)
                  Container(
                    margin: const EdgeInsets.only(top: 8),
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: Colors.orange.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.pause_circle_outline, color: Colors.orange, size: 20),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Pause : maximum de ${q.maxPerHour} e-mails par heure atteint. '
                            'Reprise automatique vers '
                            '${q.quotaWaitUntil!.hour.toString().padLeft(2, '0')}:${q.quotaWaitUntil!.minute.toString().padLeft(2, '0')}.',
                          ),
                        ),
                      ],
                    ),
                  ),
                const SizedBox(height: 12),
                Expanded(
                  child: DefaultTabController(
                    length: 2,
                    child: Column(
                      children: [
                        const TabBar(tabs: [Tab(text: 'Destinataires'), Tab(text: 'Journal')]),
                        Expanded(
                          child: TabBarView(
                            children: [
                              ListView.builder(
                                itemCount: q.items.length,
                                itemBuilder: (context, index) {
                                  final item = q.items[index];
                                  return ListTile(
                                    dense: true,
                                    leading: Text(_statusIcon(item.status), style: const TextStyle(fontSize: 16)),
                                    title: Text(item.name),
                                    subtitle: Text('${item.email}${item.lastError != null ? ' — ${item.lastError}' : ''}'),
                                    trailing: Text(_statusLabel(item.status), style: const TextStyle(fontSize: 11)),
                                  );
                                },
                              ),
                              ListView.builder(
                                itemCount: q.logs.length,
                                itemBuilder: (context, index) {
                                  final log = q.logs[index];
                                  final h = log.time.hour.toString().padLeft(2, '0');
                                  final m = log.time.minute.toString().padLeft(2, '0');
                                  final s = log.time.second.toString().padLeft(2, '0');
                                  return ListTile(
                                    dense: true,
                                    leading: Icon(log.success ? Icons.check_circle : Icons.error,
                                        color: log.success ? Colors.green : Colors.red, size: 18),
                                    title: Text('$h:$m:$s — ${log.email}'),
                                    subtitle: Text(
                                      'Serveur : ${log.smtpServer}'
                                      '${log.durationMs != null ? ' • ${log.durationMs} ms' : ''}'
                                      '${log.errorMessage != null ? '\n${log.errorMessage}' : ''}',
                                    ),
                                    isThreeLine: log.errorMessage != null,
                                  );
                                },
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            if (q.isRunning && !q.isPaused)
              TextButton.icon(onPressed: q.pause, icon: const Icon(Icons.pause), label: const Text('Pause')),
            if (q.isRunning && q.isPaused)
              TextButton.icon(onPressed: q.resume, icon: const Icon(Icons.play_arrow), label: const Text('Reprendre')),
            if (q.isRunning)
              TextButton.icon(
                onPressed: q.cancel,
                icon: const Icon(Icons.stop),
                label: const Text('Annuler'),
                style: TextButton.styleFrom(foregroundColor: Colors.red),
              ),
            if (q.canRetryFailed)
              TextButton.icon(
                onPressed: q.retryFailed,
                icon: const Icon(Icons.replay),
                label: Text('Réessayer les échecs (${q.failedCount})'),
              ),
            if (!q.isRunning && q.totalCount > 0)
              TextButton.icon(
                onPressed: () => _exportCsv(context, q),
                icon: const Icon(Icons.download_outlined),
                label: const Text('Exporter le résultat (CSV)'),
              ),
            if (!q.isRunning && q.sentCount > 0 && q.lastAccount?.provider == 'gmail')
              TextButton.icon(
                onPressed: () => _checkDeliverability(context, q),
                icon: const Icon(Icons.mark_email_unread_outlined),
                label: const Text('Vérifier la réception'),
              ),
            FilledButton(onPressed: () => Navigator.pop(context), child: const Text('Fermer')),
          ],
        );
      },
    );
  }

  String _statusLabel(QueueItemStatus s) {
    switch (s) {
      case QueueItemStatus.sent:
        return 'Accepté';
      case QueueItemStatus.failed:
        return 'Échec';
      case QueueItemStatus.cancelled:
        return 'Annulé';
      case QueueItemStatus.waiting:
        return 'En attente';
      default:
        return 'En cours';
    }
  }

  Future<void> _exportCsv(BuildContext context, BulkSendQueueService q) async {
    final rows = <List<dynamic>>[
      ['Adresse', 'Nom', 'Statut', 'Tentatives', 'Erreur', 'Heure d\'envoi'],
      for (final i in q.items)
        [
          i.email,
          i.name,
          _statusLabel(i.status),
          i.attempts,
          i.lastError ?? '',
          i.sentAt == null ? '' : i.sentAt!.toIso8601String().replaceFirst('T', ' ').split('.').first,
        ],
    ];
    // Séparateur « ; » et BOM UTF-8 : s'ouvre correctement dans Excel en français.
    final text = const ListToCsvConverter(fieldDelimiter: ';', eol: '\r\n').convert(rows);
    final bytes = Uint8List.fromList([0xEF, 0xBB, 0xBF, ...utf8.encode(text)]);
    final now = DateTime.now();
    final name = 'resultat-campagne-${now.year}${now.month.toString().padLeft(2, '0')}${now.day.toString().padLeft(2, '0')}.csv';
    final path = await saveBytesWithPicker(
      dialogTitle: 'Enregistrer le résultat de la campagne',
      fileName: name,
      bytes: bytes,
      allowedExtensions: ['csv'],
    );
    if (path != null && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Résultat enregistré : $path')));
    }
  }

  Future<void> _checkDeliverability(BuildContext context, BulkSendQueueService q) async {
    final account = q.lastAccount;
    final since = q.startedAt;
    if (account == null || since == null) return;
    String message;
    List<BounceInfo> refused = const [];
    try {
      final bounces = await DeliverabilityService()
          .findBounces(account, since: since.subtract(const Duration(minutes: 1)));
      final sentEmails = q.items
          .where((i) => i.status == QueueItemStatus.sent)
          .map((i) => i.email.toLowerCase())
          .toSet();
      final mine = bounces.where((b) => sentEmails.contains(b.address.toLowerCase())).toList();
      if (mine.isEmpty) {
        message = 'Aucun retour d\'erreur trouvé : Gmail n\'a signalé aucun refus pour cette campagne.\n\n'
            'Si certains destinataires ne reçoivent rien, le message est probablement classé en courrier '
            'indésirable chez eux (rien ne revient à l\'expéditeur dans ce cas).';
      } else {
        refused = mine;
        message = '${mine.length} adresse(s) ont refusé le message après envoi :\n\n' +
            mine.map((b) => '• ${b.address}\n  ${b.reason}').join('\n\n');
      }
    } catch (e) {
      message = 'Vérification impossible : $e\n\nSi le message parle d\'autorisation, reconnectez le compte Gmail.';
    }
    if (!context.mounted) return;
    final markThem = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Réception des e-mails'),
        content: SingleChildScrollView(child: Text(message)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('OK')),
          if (refused.isNotEmpty)
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text('Marquer ces ${refused.length} adresses « Ne plus contacter »'),
            ),
        ],
      ),
    );
    if (markThem == true) {
      final storage = ContactStorage();
      final addresses = refused.map((b) => b.address.toLowerCase()).toSet();
      final contacts = await storage.loadContacts();
      var changed = 0;
      for (final c in contacts) {
        if (addresses.contains(c.email.toLowerCase()) && c.status != 'Ne plus contacter') {
          await storage.updateContact(c.copyWith(status: 'Ne plus contacter'));
          changed++;
        }
      }
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text('$changed contact(s) marqué(s) « Ne plus contacter » : ils ne recevront plus d\'envoi en masse.'),
        ));
      }
    }
  }
}
