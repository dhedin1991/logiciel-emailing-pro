import '../widgets/load_guard.dart';
import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';
import '../services/reminder_storage.dart';
import '../widgets/empty_state.dart';
import '../widgets/screen_header.dart';

/// Rappels : notes et dates clés (anniversaire, échéance, « rappeler jeudi »), éventuellement
/// liées à l'adresse d'un contact. Les rappels échus sont signalés au démarrage.
class RemindersScreen extends StatefulWidget {
  const RemindersScreen({super.key});

  @override
  State<RemindersScreen> createState() => _RemindersScreenState();
}

class _RemindersScreenState extends State<RemindersScreen> with LoadGuard<RemindersScreen> {
  final _storage = ReminderStorage();
  List<Reminder> _items = [];
  bool _loading = true;
  bool _showDone = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() => guardedLoad(_doLoad, stillLoading: () => _loading);

  Future<void> _doLoad() async {
    final items = await _storage.loadAll();
    if (!mounted) return;
    setState(() {
      _items = items;
      _loading = false;
    });
  }

  Future<void> _persist() => _storage.saveAll(_items);

  String _date(DateTime d) => '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';

  List<Reminder> get _visible {
    final list = _items.where((r) => _showDone ? true : !r.done).toList();
    list.sort((a, b) {
      if (a.due == null && b.due == null) return a.title.compareTo(b.title);
      if (a.due == null) return 1;
      if (b.due == null) return -1;
      return a.due!.compareTo(b.due!);
    });
    return list;
  }

  Future<void> _edit({Reminder? existing}) async {
    final title = TextEditingController(text: existing?.title ?? '');
    final note = TextEditingController(text: existing?.note ?? '');
    final email = TextEditingController(text: existing?.contactEmail ?? '');
    DateTime? due = existing?.due;
    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: Text(existing == null ? 'Nouveau rappel' : 'Modifier le rappel'),
          content: SizedBox(
            width: 420,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(controller: title, decoration: const InputDecoration(labelText: 'Titre (ex. Rappeler M. Dossou)')),
                  const SizedBox(height: 8),
                  TextField(controller: note, maxLines: 3, decoration: const InputDecoration(labelText: 'Note (facultatif)')),
                  const SizedBox(height: 8),
                  TextField(controller: email, decoration: const InputDecoration(labelText: 'Adresse e-mail du contact (facultatif)')),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(child: Text(due == null ? 'Sans date' : 'Pour le ${_date(due!)}')),
                      TextButton(
                        onPressed: () async {
                          final now = DateTime.now();
                          final picked = await showDatePicker(
                            context: ctx,
                            initialDate: due ?? now,
                            firstDate: DateTime(now.year - 1),
                            lastDate: DateTime(now.year + 10),
                          );
                          if (picked != null) setLocal(() => due = picked);
                        },
                        child: const Text('Choisir une date'),
                      ),
                      if (due != null) TextButton(onPressed: () => setLocal(() => due = null), child: const Text('Effacer')),
                    ],
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Annuler')),
            FilledButton(
              onPressed: () {
                if (title.text.trim().isEmpty) return;
                Navigator.pop(ctx, true);
              },
              child: const Text('Enregistrer'),
            ),
          ],
        ),
      ),
    );
    if (saved != true) return;
    setState(() {
      if (existing == null) {
        _items.add(Reminder(
          id: const Uuid().v4(),
          title: title.text.trim(),
          note: note.text.trim(),
          due: due,
          contactEmail: email.text.trim(),
        ));
      } else {
        final i = _items.indexWhere((r) => r.id == existing.id);
        if (i >= 0) {
          _items[i] = existing.copyWith(
            title: title.text.trim(),
            note: note.text.trim(),
            due: due,
            clearDue: due == null,
            contactEmail: email.text.trim(),
          );
        }
      }
    });
    await _persist();
  }

  Future<void> _toggle(Reminder r) async {
    setState(() {
      final i = _items.indexWhere((x) => x.id == r.id);
      if (i >= 0) _items[i] = r.copyWith(done: !r.done);
    });
    await _persist();
  }

  Future<void> _delete(Reminder r) async {
    setState(() => _items.removeWhere((x) => x.id == r.id));
    await _persist();
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final today = DateTime.now();
    final startOfToday = DateTime(today.year, today.month, today.day);
    final visible = _visible;
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ScreenHeader(
            title: 'Rappels (${_items.where((r) => !r.done).length})',
            actions: [
              FilterChip(
                label: const Text('Afficher les terminés'),
                selected: _showDone,
                onSelected: (v) => setState(() => _showDone = v),
              ),
              FilledButton.icon(onPressed: () => _edit(), icon: const Icon(Icons.add), label: const Text('Nouveau rappel')),
            ],
          ),
          const SizedBox(height: 12),
          Expanded(
            child: _loading && loadError != null
                ? loadErrorView(_load)
                : _loading
                ? const Center(child: CircularProgressIndicator())
                : visible.isEmpty
                    ? const EmptyState(
                        icon: Icons.event_note_outlined,
                        title: 'Aucun rappel',
                        subtitle: 'Notez une date clé ou une chose à faire : elle vous sera signalée au démarrage.',
                      )
                    : ListView.builder(
                        itemCount: visible.length,
                        itemBuilder: (context, i) {
                          final r = visible[i];
                          final late = !r.done && r.due != null && r.due!.isBefore(startOfToday);
                          final subtitle = [
                            if (r.due != null) (late ? 'En retard : ' : 'Pour le ') + _date(r.due!),
                            if (r.contactEmail.isNotEmpty) r.contactEmail,
                            if (r.note.isNotEmpty) r.note,
                          ].join(' · ');
                          return Card(
                            child: ListTile(
                              leading: Checkbox(value: r.done, onChanged: (_) => _toggle(r)),
                              title: Text(
                                r.title,
                                style: TextStyle(decoration: r.done ? TextDecoration.lineThrough : null),
                              ),
                              subtitle: subtitle.isEmpty
                                  ? null
                                  : Text(subtitle, style: TextStyle(color: late ? cs.error : cs.onSurfaceVariant)),
                              onTap: () => _edit(existing: r),
                              trailing: IconButton(
                                icon: const Icon(Icons.delete_outline),
                                tooltip: 'Supprimer',
                                onPressed: () => _delete(r),
                              ),
                            ),
                          );
                        },
                      ),
          ),
        ],
      ),
    );
  }
}
