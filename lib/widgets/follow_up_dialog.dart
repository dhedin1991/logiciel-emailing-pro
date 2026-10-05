import 'package:flutter/material.dart';
import '../models/email_account.dart';
import '../models/sent_email_log.dart';
import '../services/contact_storage.dart';
import '../services/deliverability_service.dart';
import '../services/history_storage.dart';
import '../services/reply_service.dart';

class FollowUpResult {
  final String subject;
  final List<String> contactIds;
  const FollowUpResult(this.subject, this.contactIds);
}

/// Prépare une relance : choisit une campagne passée, retire ceux qui ont répondu,
/// dont l'adresse a refusé ou qui se sont désinscrits, et renvoie les contacts à relancer.
Future<FollowUpResult?> showFollowUp(BuildContext context, EmailAccount account) {
  return showDialog<FollowUpResult>(context: context, builder: (context) => _FollowUpDialog(account: account));
}

class _Campaign {
  final String subject;
  final DateTime day;
  final List<SentEmailLog> entries;
  _Campaign(this.subject, this.day, this.entries);
}

class _FollowUpDialog extends StatefulWidget {
  final EmailAccount account;
  const _FollowUpDialog({required this.account});

  @override
  State<_FollowUpDialog> createState() => _FollowUpDialogState();
}

class _FollowUpDialogState extends State<_FollowUpDialog> {
  bool _loading = true;
  bool _computing = false;
  String? _error;
  List<_Campaign> _campaigns = [];
  _Campaign? _chosen;
  FollowUpResult? _result;
  String _summary = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final history = await HistoryStorage().loadAll();
    final limit = DateTime.now().subtract(const Duration(days: 60));
    final groups = <String, _Campaign>{};
    for (final e in history) {
      if (!e.success || e.accountEmail != widget.account.email || e.sentAt.isBefore(limit)) continue;
      final key = '${e.subject}|${e.sentAt.year}-${e.sentAt.month}-${e.sentAt.day}';
      groups.putIfAbsent(key, () => _Campaign(e.subject, DateTime(e.sentAt.year, e.sentAt.month, e.sentAt.day), [])).entries.add(e);
    }
    final list = groups.values.where((g) => g.entries.length >= 2).toList()..sort((a, b) => b.day.compareTo(a.day));
    if (mounted) {
      setState(() {
        _campaigns = list;
        _loading = false;
      });
    }
  }

  Future<void> _compute(_Campaign c) async {
    setState(() {
      _chosen = c;
      _computing = true;
      _error = null;
      _result = null;
    });
    try {
      final since = c.entries.map((e) => e.sentAt).reduce((a, b) => a.isBefore(b) ? a : b).subtract(const Duration(minutes: 1));
      final recipients = c.entries.map((e) => e.to.toLowerCase()).toSet();
      final repliers = await ReplyService().findRepliers(widget.account, since: since);
      final bounces = (await DeliverabilityService().findBounces(widget.account, since: since)).map((b) => b.address.toLowerCase()).toSet();
      final contacts = await ContactStorage().loadContacts();
      final byEmail = {for (final x in contacts) x.email.toLowerCase(): x};

      var replied = 0, bounced = 0, unsub = 0, unknown = 0;
      final keep = <String>[];
      for (final email in recipients) {
        final contact = byEmail[email];
        if (repliers.contains(email)) {
          replied++;
        } else if (bounces.contains(email)) {
          bounced++;
        } else if (contact == null) {
          unknown++;
        } else if (contact.status == 'Ne plus contacter' || contact.tags.contains('Ne plus contacter')) {
          unsub++;
        } else {
          keep.add(contact.id);
        }
      }
      _summary = '${recipients.length} destinataires de cette campagne : $replied ont répondu, $bounced adresse(s) refusée(s), '
          '$unsub désinscrit(s)${unknown > 0 ? ', $unknown absent(s) de vos contacts' : ''}.\n'
          '${keep.length} à relancer.';
      final subject = c.subject.toLowerCase().startsWith('relance') ? c.subject : 'Relance : ${c.subject}';
      _result = FollowUpResult(subject, keep);
    } catch (e) {
      _error = e.toString();
    }
    if (mounted) setState(() => _computing = false);
  }

  String _date(DateTime d) => '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Relancer les non-répondants'),
      content: SizedBox(
        width: 560,
        child: _loading
            ? const SizedBox(height: 120, child: Center(child: CircularProgressIndicator()))
            : _campaigns.isEmpty
                ? const Text('Aucune campagne récente (60 jours) avec ce compte. Lancez d\'abord un envoi en masse.')
                : SingleChildScrollView(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('Choisissez la campagne à relancer :'),
                        const SizedBox(height: 6),
                        for (final c in _campaigns)
                          RadioListTile<_Campaign>(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            value: c,
                            groupValue: _chosen,
                            onChanged: _computing
                                ? null
                                : (v) {
                                    if (v != null) _compute(v);
                                  },
                            title: Text(c.subject.isEmpty ? '(sans objet)' : c.subject, maxLines: 1, overflow: TextOverflow.ellipsis),
                            subtitle: Text('${_date(c.day)} — ${c.entries.length} destinataires'),
                          ),
                        if (_computing)
                          const Padding(
                            padding: EdgeInsets.all(12),
                            child: Row(children: [
                              SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
                              SizedBox(width: 10),
                              Expanded(child: Text('Lecture de votre boîte de réception…')),
                            ]),
                          ),
                        if (_error != null) Text('Impossible : $_error', style: const TextStyle(color: Colors.red)),
                        if (_result != null) ...[
                          const SizedBox(height: 10),
                          Text(_summary, style: const TextStyle(fontWeight: FontWeight.w600)),
                          const SizedBox(height: 6),
                          const Text(
                            'Les contacts à relancer seront sélectionnés dans la rédaction. Rédigez un message court '
                            'et différent du premier : une relance identique ressemble à du spam.',
                            style: TextStyle(fontSize: 12, color: Colors.grey),
                          ),
                        ],
                      ],
                    ),
                  ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Annuler')),
        if (_result != null && _result!.contactIds.isNotEmpty)
          FilledButton(
            onPressed: () => Navigator.pop(context, _result),
            child: Text('Préparer la relance (${_result!.contactIds.length})'),
          ),
      ],
    );
  }
}
