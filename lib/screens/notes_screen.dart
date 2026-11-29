import 'dart:async';
import 'package:flutter/material.dart';
import '../services/note_storage.dart';

/// Bloc-notes : notes libres, enregistrées automatiquement, avec recherche et épinglage.
class NotesScreen extends StatefulWidget {
  const NotesScreen({super.key});

  @override
  State<NotesScreen> createState() => _NotesScreenState();
}

class _NotesScreenState extends State<NotesScreen> {
  final _storage = NoteStorage();
  final _search = TextEditingController();
  List<Note> _notes = [];
  bool _loading = true;
  String? _selectedId;

  @override
  void initState() {
    super.initState();
    NoteStorage.changes.addListener(_reloadFromOutside);
    _load();
  }

  @override
  void dispose() {
    NoteStorage.changes.removeListener(_reloadFromOutside);
    _search.dispose();
    super.dispose();
  }

  /// Une synchronisation a pu modifier les notes : on recharge sauf pendant une saisie.
  void _reloadFromOutside() {
    if (mounted && !_saving) _load(keepSelection: true);
  }

  bool _saving = false;

  Future<void> _load({bool keepSelection = false}) async {
    final notes = await _storage.loadAll();
    if (!mounted) return;
    setState(() {
      _notes = notes;
      _loading = false;
      if (!keepSelection || !_notes.any((n) => n.id == _selectedId)) {
        _selectedId = _notes.isEmpty ? null : _notes.first.id;
      }
    });
  }

  Future<void> _persist(List<Note> notes) async {
    _saving = true;
    try {
      await _storage.saveAll(notes);
    } finally {
      _saving = false;
    }
  }

  Future<void> _create() async {
    final n = Note(id: DateTime.now().microsecondsSinceEpoch.toString());
    final all = [n, ..._notes]..sort(Note.compare);
    setState(() {
      _notes = all;
      _selectedId = n.id;
    });
    await _persist(all);
    if (mounted && !_wide(context)) _openPhone(n.id);
  }

  Future<void> _update(Note updated) async {
    final all = [for (final n in _notes) n.id == updated.id ? updated : n]..sort(Note.compare);
    setState(() => _notes = all);
    await _persist(all);
  }

  Future<void> _delete(Note note) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Supprimer cette note ?'),
        content: Text('« ${note.displayTitle} » sera supprimée définitivement.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Annuler')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Supprimer')),
        ],
      ),
    );
    if (ok != true) return;
    final all = _notes.where((n) => n.id != note.id).toList();
    setState(() {
      _notes = all;
      if (_selectedId == note.id) _selectedId = all.isEmpty ? null : all.first.id;
    });
    await _persist(all);
  }

  bool _wide(BuildContext context) => MediaQuery.of(context).size.width >= 760;

  void _openPhone(String id) {
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => Scaffold(
        appBar: AppBar(title: const Text('Note')),
        body: _NoteEditor(
          key: ValueKey(id),
          note: _notes.firstWhere((n) => n.id == id),
          onChanged: _update,
          onDelete: (n) async {
            await _delete(n);
            if (mounted && Navigator.of(context).canPop()) Navigator.of(context).pop();
          },
        ),
      ),
    ));
  }

  List<Note> get _visible => _notes.where((n) => n.matches(_search.text)).toList();

  Widget _list(ColorScheme cs, bool wide) {
    final visible = _visible;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 6),
          child: TextField(
            controller: _search,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              isDense: true,
              prefixIcon: const Icon(Icons.search, size: 18),
              hintText: 'Rechercher dans les notes…',
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
            ),
          ),
        ),
        Expanded(
          child: visible.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(
                      _notes.isEmpty ? 'Aucune note. Appuyez sur « Nouvelle note ».' : 'Aucune note ne correspond.',
                      textAlign: TextAlign.center,
                    ),
                  ),
                )
              : ListView.builder(
                  itemCount: visible.length,
                  itemBuilder: (context, i) {
                    final n = visible[i];
                    final on = wide && n.id == _selectedId;
                    return ListTile(
                      selected: on,
                      selectedTileColor: cs.primary.withValues(alpha: 0.12),
                      leading: Icon(n.pinned ? Icons.push_pin : Icons.sticky_note_2_outlined, size: 20),
                      title: Text(n.displayTitle, maxLines: 1, overflow: TextOverflow.ellipsis),
                      subtitle: Text(
                        n.body.trim().replaceAll('\n', ' '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      onTap: () {
                        setState(() => _selectedId = n.id);
                        if (!wide) _openPhone(n.id);
                      },
                    );
                  },
                ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    if (_loading) return const Center(child: CircularProgressIndicator());
    final wide = _wide(context);
    final selected = _notes.where((n) => n.id == _selectedId).toList();
    final fab = FilledButton.icon(onPressed: _create, icon: const Icon(Icons.add), label: const Text('Nouvelle note'));

    if (!wide) {
      return Stack(children: [
        _list(cs, false),
        Positioned(right: 16, bottom: 16, child: fab),
      ]);
    }
    return Row(
      children: [
        Container(
          width: 330,
          color: cs.surfaceContainerLow,
          child: Column(children: [
            Padding(padding: const EdgeInsets.fromLTRB(12, 12, 12, 0), child: SizedBox(width: double.infinity, child: fab)),
            Expanded(child: _list(cs, true)),
          ]),
        ),
        VerticalDivider(width: 1, color: cs.outlineVariant),
        Expanded(
          child: selected.isEmpty
              ? const Center(child: Text('Choisissez une note ou créez-en une.'))
              : _NoteEditor(
                  key: ValueKey(selected.first.id),
                  note: selected.first,
                  onChanged: _update,
                  onDelete: _delete,
                ),
        ),
      ],
    );
  }
}

class _NoteEditor extends StatefulWidget {
  final Note note;
  final Future<void> Function(Note) onChanged;
  final Future<void> Function(Note) onDelete;
  const _NoteEditor({super.key, required this.note, required this.onChanged, required this.onDelete});

  @override
  State<_NoteEditor> createState() => _NoteEditorState();
}

class _NoteEditorState extends State<_NoteEditor> {
  late final TextEditingController _title = TextEditingController(text: widget.note.title);
  late final TextEditingController _body = TextEditingController(text: widget.note.body);
  late Note _current = widget.note;
  Timer? _debounce;
  bool _dirty = false;

  @override
  void dispose() {
    _debounce?.cancel();
    if (_dirty) widget.onChanged(_current); // dernière saisie jamais perdue
    _title.dispose();
    _body.dispose();
    super.dispose();
  }

  void _edited() {
    _current = _current.copyWith(title: _title.text, body: _body.text);
    _dirty = true;
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 600), () {
      _dirty = false;
      widget.onChanged(_current);
    });
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Expanded(
              child: TextField(
                controller: _title,
                onChanged: (_) => _edited(),
                style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700),
                decoration: const InputDecoration(hintText: 'Titre', border: InputBorder.none),
              ),
            ),
            IconButton(
              tooltip: _current.pinned ? 'Désépingler' : 'Épingler en haut',
              icon: Icon(_current.pinned ? Icons.push_pin : Icons.push_pin_outlined),
              onPressed: () {
                setState(() => _current = _current.copyWith(pinned: !_current.pinned, title: _title.text, body: _body.text));
                _dirty = false;
                widget.onChanged(_current);
              },
            ),
            IconButton(
              tooltip: 'Supprimer',
              icon: const Icon(Icons.delete_outline),
              onPressed: () => widget.onDelete(_current),
            ),
          ]),
          const Divider(height: 1),
          Expanded(
            child: TextField(
              controller: _body,
              onChanged: (_) => _edited(),
              maxLines: null,
              expands: true,
              textAlignVertical: TextAlignVertical.top,
              style: const TextStyle(fontSize: 15.5, height: 1.45),
              decoration: const InputDecoration(hintText: 'Écrivez ici… tout est enregistré automatiquement.', border: InputBorder.none),
            ),
          ),
        ],
      ),
    );
  }
}
