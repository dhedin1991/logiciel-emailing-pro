import '../widgets/load_guard.dart';
import 'package:flutter/material.dart';
import '../services/custom_fields.dart';
import '../widgets/empty_state.dart';
import '../widgets/screen_header.dart';
import '../widgets/toast.dart';

/// Champs personnalisés : on crée ici un champ (ville, secteur…), on renseigne sa valeur dans
/// la fiche de chaque contact (Contacts › Modifier), et on l'écrit dans le message avec {{champ}}.
class CustomFieldsScreen extends StatefulWidget {
  const CustomFieldsScreen({super.key});

  @override
  State<CustomFieldsScreen> createState() => _CustomFieldsScreenState();
}

class _CustomFieldsScreenState extends State<CustomFieldsScreen> with LoadGuard<CustomFieldsScreen> {
  final _service = CustomFields();
  List<String> _names = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() => guardedLoad(_doLoad, stillLoading: () => _loading);

  Future<void> _doLoad() async {
    final names = await _service.load();
    if (!mounted) return;
    setState(() {
      _names = names;
      _loading = false;
    });
  }

  Future<void> _add() async {
    final controller = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Nouveau champ'),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(labelText: 'Nom du champ (ex. ville)'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Annuler')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Créer')),
        ],
      ),
    );
    final raw = controller.text;
    controller.dispose();
    if (ok != true) return;
    final error = await _service.add(raw);
    if (!mounted) return;
    if (error != null) {
      showToast(context, error, error: true);
    } else {
      await _load();
    }
  }

  Future<void> _remove(String name) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Supprimer ce champ ?'),
        content: Text('Le champ « $name » ne sera plus proposé. Les valeurs déjà saisies chez vos contacts sont conservées mais ne seront plus utilisées dans les messages.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Annuler')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Supprimer')),
        ],
      ),
    );
    if (ok != true) return;
    await _service.remove(name);
    await _load();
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
            title: 'Champs personnalisés (${_names.length})',
            actions: [
              FilledButton.icon(onPressed: _add, icon: const Icon(Icons.add), label: const Text('Nouveau champ')),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            'Créez un champ, renseignez-le dans la fiche de chaque contact (Contacts › Modifier), '
            'puis écrivez-le dans votre message entre doubles accolades, par exemple {{ville}}.',
            style: TextStyle(color: cs.onSurfaceVariant),
          ),
          const SizedBox(height: 12),
          Expanded(
            child: _loading && loadError != null
                ? loadErrorView(_load)
                : _loading
                ? const Center(child: CircularProgressIndicator())
                : _names.isEmpty
                    ? const EmptyState(
                        icon: Icons.tune,
                        title: 'Aucun champ personnalisé',
                        subtitle: 'Exemples : ville, secteur, produit.',
                      )
                    : ListView.builder(
                        itemCount: _names.length,
                        itemBuilder: (context, i) {
                          final n = _names[i];
                          return Card(
                            child: ListTile(
                              leading: const Icon(Icons.tune),
                              title: Text(n),
                              subtitle: Text('À écrire dans le message : {{$n}}'),
                              trailing: IconButton(
                                icon: const Icon(Icons.delete_outline),
                                tooltip: 'Supprimer le champ',
                                onPressed: () => _remove(n),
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
