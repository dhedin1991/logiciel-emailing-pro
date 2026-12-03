import 'package:flutter/material.dart';
import '../models/contact.dart';
import '../models/email_draft.dart';
import '../models/message_template.dart';
import '../models/sent_email_log.dart';
import '../models/studio_doc.dart';
import '../services/studio_storage.dart';
import '../services/compose_prefill.dart';
import '../services/contact_storage.dart';
import '../services/draft_storage.dart';
import '../services/history_storage.dart';
import '../services/message_archive.dart';
import '../services/template_storage.dart';

/// Numéros des sections de l'application (voir main.dart).
const int _secTemplates = 2;
const int _secCompose = 3;
const int _secHistory = 4;
const int _secStudio = 13;

/// Recherche globale (Ctrl+K) : contacts, modèles, brouillons et envois.
Future<void> showGlobalSearch(BuildContext context, {required void Function(int section) open}) {
  return showDialog<void>(context: context, builder: (_) => _GlobalSearchDialog(open: open));
}

class _GlobalSearchDialog extends StatefulWidget {
  final void Function(int section) open;
  const _GlobalSearchDialog({required this.open});

  @override
  State<_GlobalSearchDialog> createState() => _GlobalSearchDialogState();
}

class _GlobalSearchDialogState extends State<_GlobalSearchDialog> {
  final _controller = TextEditingController();
  List<Contact> _contacts = [];
  List<MessageTemplate> _templates = [];
  List<EmailDraft> _drafts = [];
  List<SentEmailLog> _history = [];
  List<StudioDoc> _studio = [];
  bool _loading = true;
  String _q = '';
  Map<String, ArchivedMessage> _archive = {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final contacts = await ContactStorage().loadContacts();
      final templates = await TemplateStorage().loadTemplates();
      final drafts = await DraftStorage().loadDrafts();
      final history = await HistoryStorage().loadAll();
      final archive = await MessageArchive().loadMap();
      List<StudioDoc> studio = [];
      try {
        studio = await StudioStorage().loadAll();
      } catch (_) {}
      if (!mounted) return;
      setState(() {
        _archive = archive;
        _contacts = contacts;
        _templates = templates;
        _drafts = drafts;
        _history = history;
        _studio = studio;
        _loading = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  bool _match(Iterable<String> fields) {
    if (_q.isEmpty) return false;
    final q = _q.toLowerCase();
    return fields.any((f) => f.toLowerCase().contains(q));
  }

  void _go(VoidCallback action) {
    Navigator.pop(context);
    action();
  }

  Widget _group(String title, List<Widget> items) {
    if (items.isEmpty) return const SizedBox.shrink();
    final cs = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
          child: Text(title, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: 0.6, color: cs.primary)),
        ),
        ...items,
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final contacts = _contacts.where((c) => _match([c.name, c.email, c.company, c.phone, ...c.tags])).take(6).toList();
    final templates = _templates.where((t) => _match([t.name, t.subject, t.folder])).take(6).toList();
    final drafts = _drafts.where((d) => _match([d.subject, d.body])).take(6).toList();
    final history = _history.where((h) => _match([h.to, h.subject, if (h.messageId != null && _archive[h.messageId] != null) _archive[h.messageId]!.body])).take(6).toList();
    final studio = _studio.where((d) => _match([d.name, d.subject, d.preheader, ...d.blocks.map((b) => b.get('text')), ...d.blocks.map((b) => b.get('label'))])).take(6).toList();
    final none = _q.isNotEmpty && studio.isEmpty && contacts.isEmpty && templates.isEmpty && drafts.isEmpty && history.isEmpty;

    return Dialog(
      alignment: Alignment.topCenter,
      insetPadding: const EdgeInsets.fromLTRB(16, 70, 16, 16),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 640, maxHeight: 560),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.all(12),
              child: TextField(
                controller: _controller,
                autofocus: true,
                onChanged: (v) => setState(() => _q = v.trim()),
                decoration: InputDecoration(
                  hintText: 'Rechercher un contact, un modèle, un brouillon, un envoi…',
                  prefixIcon: const Icon(Icons.search),
                  border: const OutlineInputBorder(),
                  suffixText: 'Échap pour fermer',
                  suffixStyle: TextStyle(fontSize: 11, color: Theme.of(context).colorScheme.onSurfaceVariant),
                ),
              ),
            ),
            if (_loading)
              const Padding(padding: EdgeInsets.all(24), child: CircularProgressIndicator())
            else
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    if (_q.isEmpty)
                      const Padding(
                        padding: EdgeInsets.all(20),
                        child: Text('Tapez pour chercher dans tout le logiciel. Cliquer sur un contact prépare un message pour lui.'),
                      ),
                    if (none)
                      const Padding(padding: EdgeInsets.all(20), child: Text('Aucun résultat.')),
                    _group('CONTACTS', [
                      for (final c in contacts)
                        ListTile(
                          dense: true,
                          leading: const Icon(Icons.person_outline),
                          title: Text(c.name.isEmpty ? c.email : c.name),
                          subtitle: Text([c.email, c.company].where((e) => e.isNotEmpty).join(' · ')),
                          trailing: const Text('Écrire'),
                          onTap: () => _go(() {
                            ComposePrefill.instance.pendingContacts = [c];
                            widget.open(_secCompose);
                          }),
                        ),
                    ]),
                    _group('MODÈLES', [
                      for (final t in templates)
                        ListTile(
                          dense: true,
                          leading: const Icon(Icons.description_outlined),
                          title: Text(t.name),
                          subtitle: Text(t.subject, maxLines: 1, overflow: TextOverflow.ellipsis),
                          onTap: () => _go(() => widget.open(_secTemplates)),
                        ),
                    ]),
                    _group('BROUILLONS', [
                      for (final d in drafts)
                        ListTile(
                          dense: true,
                          leading: const Icon(Icons.drafts_outlined),
                          title: Text(d.subject.isEmpty ? '(sans objet)' : d.subject),
                          trailing: const Text('Ouvrir'),
                          onTap: () => _go(() {
                            ComposePrefill.instance.pendingDraft = d;
                            widget.open(_secCompose);
                          }),
                        ),
                    ]),
                    _group('STUDIO E-MAIL', [
                      for (final d in studio)
                        ListTile(
                          dense: true,
                          leading: const Icon(Icons.auto_awesome_mosaic_outlined),
                          title: Text(d.name),
                          subtitle: Text(d.subject.isEmpty ? 'Sans objet' : d.subject, maxLines: 1, overflow: TextOverflow.ellipsis),
                          trailing: const Text('Ouvrir'),
                          onTap: () => _go(() {
                            ComposePrefill.instance.pendingStudioDocId = d.id;
                            widget.open(_secStudio);
                          }),
                        ),
                    ]),
                    _group('HISTORIQUE', [
                      for (final h in history)
                        ListTile(
                          dense: true,
                          leading: Icon(h.success ? Icons.check_circle_outline : Icons.error_outline,
                              color: h.success ? const Color(0xFF26C6A0) : const Color(0xFFF23645)),
                          title: Text(h.to),
                          subtitle: Text(h.subject, maxLines: 1, overflow: TextOverflow.ellipsis),
                          onTap: () => _go(() => widget.open(_secHistory)),
                        ),
                    ]),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}
