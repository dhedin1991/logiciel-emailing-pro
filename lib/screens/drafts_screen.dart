import '../widgets/load_guard.dart';
import 'package:flutter/material.dart';
import '../models/studio_doc.dart';
import '../services/studio_storage.dart';
import 'package:uuid/uuid.dart';
import '../models/email_draft.dart';
import '../services/compose_prefill.dart';
import '../services/draft_storage.dart';
import '../widgets/confirm_delete.dart';

/// Page "Brouillons" : tous les messages enregistrés (manuellement ou
/// automatiquement pendant la rédaction). Disponible sur Windows et Android.
class DraftsScreen extends StatefulWidget {
  final void Function(int index) onNavigate;
  const DraftsScreen({super.key, required this.onNavigate});

  @override
  State<DraftsScreen> createState() => _DraftsScreenState();
}

class _DraftsScreenState extends State<DraftsScreen> with LoadGuard<DraftsScreen> {
  final _storage = DraftStorage();
  List<EmailDraft> _drafts = [];
  List<StudioDoc> _studioDocs = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() => guardedLoad(_doLoad, stillLoading: () => _loading);

  Future<void> _doLoad() async {
    final drafts = await _storage.loadDrafts();
    List<StudioDoc> studio = [];
    try {
      studio = await StudioStorage().loadAll();
    } catch (_) {}
    if (!mounted) return;
    setState(() {
      _drafts = drafts;
      _studioDocs = studio;
      _loading = false;
    });
  }

  String _date(DateTime d) =>
      '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year} '
      '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

  String _preview(String body) {
    final flat = body.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (flat.isEmpty) return '(message vide)';
    return flat.length > 120 ? '${flat.substring(0, 120)}…' : flat;
  }

  void _open(EmailDraft draft) {
    ComposePrefill.instance.pendingDraft = draft;
    widget.onNavigate(3); // section Rédaction
  }

  Future<void> _duplicate(EmailDraft draft) async {
    await _storage.upsertDraft(EmailDraft(
      id: const Uuid().v4(),
      subject: draft.subject.isEmpty ? '' : '${draft.subject} (copie)',
      body: draft.body,
      savedAt: DateTime.now(),
      deltaJson: draft.deltaJson,
    ));
    await _load();
  }

  Future<void> _delete(EmailDraft draft) async {
    await deleteWithUndo(
      context: context,
      itemLabel: draft.subject.isEmpty ? '(sans objet)' : draft.subject,
      onDelete: () => _storage.removeDraft(draft.id),
    );
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    return Column(children: [
      if (_studioDocs.isNotEmpty) _studioStrip(context),
      Expanded(child: _buildDrafts(context)),
    ]);
  }

  Widget _studioStrip(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
      child: Wrap(spacing: 8, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
        Icon(Icons.auto_awesome_mosaic_outlined, size: 18, color: cs.primary),
        const Text('Studio E-mail :', style: TextStyle(fontWeight: FontWeight.w700)),
        for (final d in _studioDocs.take(8))
          ActionChip(
            label: Text(d.name, overflow: TextOverflow.ellipsis),
            onPressed: () {
              ComposePrefill.instance.pendingStudioDocId = d.id;
              widget.onNavigate(13);
            },
          ),
      ]),
    );
  }

  Widget _buildDrafts(BuildContext context) {
    if (_loading && loadError != null) return loadErrorView(_load);
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_drafts.isEmpty) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text(
            'Aucun brouillon.\nVos messages en cours de rédaction sont enregistrés ici automatiquement.',
            textAlign: TextAlign.center,
          ),
        ),
      );
    }
    if (MediaQuery.of(context).size.width >= 820) {
      final cs = Theme.of(context).colorScheme;
      const note = Color(0xFFFFC107);
      return GridView.builder(
        padding: const EdgeInsets.all(16),
        gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
          maxCrossAxisExtent: 320,
          mainAxisExtent: 190,
          crossAxisSpacing: 14,
          mainAxisSpacing: 14,
        ),
        itemCount: _drafts.length,
        itemBuilder: (context, index) {
          final d = _drafts[index];
          return InkWell(
            borderRadius: BorderRadius.circular(4),
            onTap: () => _open(d),
            child: Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: Color.alphaBlend(note.withValues(alpha: 0.13), cs.surfaceContainerLow),
                border: Border(top: const BorderSide(color: note, width: 5), bottom: BorderSide(color: cs.outlineVariant)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(d.subject.isEmpty ? '(sans objet)' : d.subject,
                      maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14)),
                  const SizedBox(height: 2),
                  Text(_date(d.savedAt), style: TextStyle(fontSize: 11.5, color: cs.onSurfaceVariant)),
                  const SizedBox(height: 8),
                  Expanded(
                    child: Text(_preview(d.body), maxLines: 5, overflow: TextOverflow.ellipsis, style: TextStyle(color: cs.onSurface.withValues(alpha: 0.85))),
                  ),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      IconButton(
                        icon: const Icon(Icons.copy_outlined, size: 18),
                        tooltip: 'Dupliquer',
                        visualDensity: VisualDensity.compact,
                        onPressed: () => _duplicate(d),
                      ),
                      IconButton(
                        icon: const Icon(Icons.delete_outline, size: 18),
                        tooltip: 'Supprimer',
                        visualDensity: VisualDensity.compact,
                        onPressed: () => _delete(d),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          );
        },
      );
    }
    return ListView.separated(
      padding: const EdgeInsets.all(16),
      itemCount: _drafts.length,
      separatorBuilder: (_, __) => const SizedBox(height: 8),
      itemBuilder: (context, index) {
        final d = _drafts[index];
        return Dismissible(
          key: ValueKey(d.id),
          direction: DismissDirection.endToStart,
          background: Container(
            alignment: Alignment.centerRight,
            padding: const EdgeInsets.only(right: 20),
            color: Colors.red.shade400,
            child: const Icon(Icons.delete_outline, color: Colors.white),
          ),
          onDismissed: (_) => _delete(d),
          child: Card(
            margin: EdgeInsets.zero,
            child: ListTile(
              onTap: () => _open(d),
              title: Text(d.subject.isEmpty ? '(sans objet)' : d.subject,
                  maxLines: 1, overflow: TextOverflow.ellipsis),
              subtitle: Text('${_date(d.savedAt)}\n${_preview(d.body)}', maxLines: 3, overflow: TextOverflow.ellipsis),
              isThreeLine: true,
              trailing: PopupMenuButton<String>(
                onSelected: (v) {
                  if (v == 'open') _open(d);
                  if (v == 'duplicate') _duplicate(d);
                  if (v == 'delete') _delete(d);
                },
                itemBuilder: (_) => const [
                  PopupMenuItem(value: 'open', child: Text('Ouvrir / modifier')),
                  PopupMenuItem(value: 'duplicate', child: Text('Dupliquer')),
                  PopupMenuItem(value: 'delete', child: Text('Supprimer')),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
