import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import '../services/attachment_library.dart';
import '../services/compose_prefill.dart';
import '../widgets/empty_state.dart';
import '../widgets/screen_header.dart';
import '../widgets/toast.dart';

/// Bibliothèque de pièces jointes : fichiers gardés une fois pour toutes (catalogue, tarifs…)
/// et joints à un message en un clic.
class AttachmentsScreen extends StatefulWidget {
  final void Function(int index) onNavigate;
  const AttachmentsScreen({super.key, required this.onNavigate});

  @override
  State<AttachmentsScreen> createState() => _AttachmentsScreenState();
}

class _AttachmentsScreenState extends State<AttachmentsScreen> {
  final _library = AttachmentLibrary();
  List<LibraryFile> _items = [];
  final Set<String> _selected = {};
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final items = await _library.loadAll();
    if (!mounted) return;
    setState(() {
      _items = items;
      _selected.removeWhere((id) => !items.any((e) => e.id == id));
      _loading = false;
    });
  }

  String _size(int bytes) {
    if (bytes < 1024) return '$bytes o';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(0)} Ko';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} Mo';
  }

  Future<void> _add() async {
    final result = await FilePicker.platform.pickFiles(allowMultiple: true);
    if (result == null) return;
    var added = 0;
    String? error;
    for (final f in result.files) {
      if (f.path == null) continue;
      try {
        await _library.add(f.path!, f.name);
        added++;
      } catch (e) {
        error = '${f.name} : $e';
      }
    }
    await _load();
    if (!mounted) return;
    if (error != null) showToast(context, 'Fichier non ajouté. $error', error: true);
    if (added > 0) showToast(context, '$added fichier(s) ajouté(s) à la bibliothèque.');
  }

  Future<void> _delete(LibraryFile item) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Retirer ce fichier ?'),
        content: Text('« ${item.name} » sera retiré de la bibliothèque. Les messages déjà envoyés ne sont pas touchés.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Annuler')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Retirer')),
        ],
      ),
    );
    if (ok != true) return;
    await _library.remove(item.id);
    await _load();
  }

  void _attach() {
    final chosen = _items.where((e) => _selected.contains(e.id)).map((e) => e.path).toList();
    if (chosen.isEmpty) return;
    ComposePrefill.instance.pendingAttachments = chosen;
    widget.onNavigate(3); // Rédaction
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ScreenHeader(
            title: 'Pièces jointes (${_items.length})',
            actions: [
              TextButton.icon(
                onPressed: _selected.isEmpty ? null : _attach,
                icon: const Icon(Icons.attach_file),
                label: Text(_selected.isEmpty ? 'Joindre à un message' : 'Joindre ${_selected.length} fichier(s) à un message'),
              ),
              FilledButton.icon(onPressed: _add, icon: const Icon(Icons.add), label: const Text('Ajouter des fichiers')),
            ],
          ),
          const SizedBox(height: 12),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _items.isEmpty
                    ? const EmptyState(
                        icon: Icons.attach_file,
                        title: 'Aucun fichier dans la bibliothèque',
                        subtitle: 'Ajoutez vos catalogues et tarifs une fois, puis joignez-les en un clic.',
                      )
                    : ListView.builder(
                        itemCount: _items.length,
                        itemBuilder: (context, i) {
                          final it = _items[i];
                          final d = it.addedAt;
                          return Card(
                            child: CheckboxListTile(
                              value: _selected.contains(it.id),
                              onChanged: (v) => setState(() {
                                if (v == true) {
                                  _selected.add(it.id);
                                } else {
                                  _selected.remove(it.id);
                                }
                              }),
                              controlAffinity: ListTileControlAffinity.leading,
                              title: Text(it.name, overflow: TextOverflow.ellipsis),
                              subtitle: Text(
                                '${_size(it.size)} · ajouté le ${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}',
                                style: TextStyle(color: cs.onSurfaceVariant),
                              ),
                              secondary: IconButton(
                                icon: const Icon(Icons.delete_outline),
                                tooltip: 'Retirer de la bibliothèque',
                                onPressed: () => _delete(it),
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
