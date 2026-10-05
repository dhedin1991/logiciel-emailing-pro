import 'package:flutter/material.dart';
import '../models/contact.dart';
import '../models/email_account.dart';
import '../services/contact_storage.dart';
import '../services/unsubscribe_service.dart';

/// Cherche dans la boîte Gmail les demandes de désinscription et propose de passer
/// les contacts concernés en « Ne plus contacter ».
Future<void> showUnsubscribeScan(BuildContext context, EmailAccount account) {
  return showDialog<void>(context: context, builder: (context) => _UnsubscribeDialog(account: account));
}

class _UnsubscribeDialog extends StatefulWidget {
  final EmailAccount account;
  const _UnsubscribeDialog({required this.account});

  @override
  State<_UnsubscribeDialog> createState() => _UnsubscribeDialogState();
}

class _UnsubscribeDialogState extends State<_UnsubscribeDialog> {
  bool _loading = true;
  String? _error;
  final List<(UnsubscribeRequest, Contact)> _matches = [];
  int _unmatched = 0;
  int _alreadyMarked = 0;
  final Set<String> _selected = {};
  bool _applying = false;

  @override
  void initState() {
    super.initState();
    _scan();
  }

  Future<void> _scan() async {
    try {
      final requests = await UnsubscribeService().scan(
        widget.account,
        since: DateTime.now().subtract(const Duration(days: 90)),
      );
      final contacts = await ContactStorage().loadContacts();
      final byEmail = {for (final c in contacts) c.email.toLowerCase(): c};
      for (final r in requests) {
        final c = byEmail[r.email];
        if (c == null) {
          _unmatched++;
        } else if (c.status == 'Ne plus contacter') {
          _alreadyMarked++;
        } else {
          _matches.add((r, c));
          _selected.add(c.id);
        }
      }
    } catch (e) {
      _error = e.toString();
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _apply() async {
    setState(() => _applying = true);
    final storage = ContactStorage();
    var n = 0;
    for (final (_, c) in _matches) {
      if (_selected.contains(c.id)) {
        await storage.updateContact(c.copyWith(status: 'Ne plus contacter'));
        n++;
      }
    }
    if (!mounted) return;
    Navigator.pop(context);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('$n contact(s) passé(s) en « Ne plus contacter » : ils ne recevront plus d\'envoi en masse.')),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Demandes de désinscription'),
      content: SizedBox(
        width: 560,
        child: _loading
            ? const SizedBox(height: 120, child: Center(child: CircularProgressIndicator()))
            : _error != null
                ? Text('Recherche impossible : $_error')
                : SingleChildScrollView(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _matches.isEmpty
                              ? 'Aucune nouvelle demande trouvée dans les 90 derniers jours.'
                              : '${_matches.length} contact(s) demandent à ne plus être sollicités :',
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        const SizedBox(height: 8),
                        for (final (r, c) in _matches)
                          CheckboxListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            value: _selected.contains(c.id),
                            onChanged: (v) => setState(() => v == true ? _selected.add(c.id) : _selected.remove(c.id)),
                            title: Text(c.name.isEmpty ? c.email : '${c.name} — ${c.email}'),
                            subtitle: Text(
                              '${r.subject.isEmpty ? '(sans objet)' : r.subject}\n${r.snippet}',
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 12),
                            ),
                          ),
                        if (_alreadyMarked > 0 || _unmatched > 0)
                          Padding(
                            padding: const EdgeInsets.only(top: 8),
                            child: Text(
                              '${_alreadyMarked > 0 ? '$_alreadyMarked déjà marqué(s). ' : ''}'
                              '${_unmatched > 0 ? '$_unmatched expéditeur(s) absent(s) de vos contacts (ignorés).' : ''}',
                              style: const TextStyle(fontSize: 12, color: Colors.grey),
                            ),
                          ),
                        const SizedBox(height: 8),
                        const Text(
                          'Vérifiez les messages avant de valider : un mot comme « stop » peut apparaître dans une phrase sans être une désinscription.',
                          style: TextStyle(fontSize: 12, color: Colors.grey),
                        ),
                      ],
                    ),
                  ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Fermer')),
        if (_matches.isNotEmpty)
          FilledButton(
            onPressed: _applying || _selected.isEmpty ? null : _apply,
            child: Text('Marquer ${_selected.length} contact(s)'),
          ),
      ],
    );
  }
}
