import '../widgets/load_guard.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../services/contact_list_storage.dart';
import '../models/contact_list.dart';
import 'package:uuid/uuid.dart';
import '../models/contact.dart';
import '../models/sent_email_log.dart';
import '../services/contact_import_service.dart';
import '../services/contact_storage.dart';
import '../services/contact_views_storage.dart';
import '../services/history_storage.dart';
import '../services/export_helper.dart';
import '../services/import_history_storage.dart';
import '../widgets/confirm_delete.dart';
import '../widgets/empty_state.dart';
import '../widgets/sort_menu_button.dart';
import '../services/compose_prefill.dart';
import '../widgets/screen_header.dart';
import '../widgets/skeleton_loader.dart';
import '../services/custom_fields.dart';

class ContactsScreen extends StatefulWidget {
  final ValueChanged<int>? onNavigate;
  const ContactsScreen({super.key, this.onNavigate});

  @override
  State<ContactsScreen> createState() => _ContactsScreenState();
}

class _ContactsScreenState extends State<ContactsScreen> with LoadGuard<ContactsScreen> {
  final _storage = ContactStorage();
  final _importService = ContactImportService();
  final _uuid = const Uuid();
  final _searchController = TextEditingController();

  List<Contact> _contacts = [];
  bool _loading = true;
  bool _importing = false;
  String? _statusMessage;
  bool _statusIsError = false;

  final Set<String> _selectedIds = {};
  String _searchQuery = '';
  String? _tagFilter;
  String? _statusFilter;
  String? _countryFilter;
  String? _dateFilter;
  String _sortField = 'name';
  bool _sortAscending = true;
  List<ContactView> _views = [];

  @override
  void initState() {
    super.initState();
    _loadContacts();
    ContactViewsStorage().load().then((v) {
      if (mounted) setState(() => _views = v);
    });
  }

  void _applyView(ContactView v) {
    setState(() {
      _searchQuery = v.query;
      _searchController.text = v.query;
      _tagFilter = v.tag;
      _statusFilter = v.status;
      _countryFilter = v.country;
      _dateFilter = v.date;
      _sortField = v.sortField;
      _sortAscending = v.ascending;
    });
  }

  Future<void> _saveCurrentView() async {
    final controller = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Enregistrer la vue'),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(labelText: 'Nom de la vue (ex. Clients actifs en France)'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Annuler')),
          FilledButton(onPressed: () => Navigator.pop(ctx, controller.text.trim()), child: const Text('Enregistrer')),
        ],
      ),
    );
    if (name == null || name.isEmpty) return;
    final view = ContactView(
      name: name,
      query: _searchQuery,
      tag: _tagFilter,
      status: _statusFilter,
      country: _countryFilter,
      date: _dateFilter,
      sortField: _sortField,
      ascending: _sortAscending,
    );
    final updated = [..._views.where((v) => v.name != name), view];
    await ContactViewsStorage().save(updated);
    if (mounted) setState(() => _views = updated);
  }

  Future<void> _deleteView(int index) async {
    final updated = [..._views]..removeAt(index);
    await ContactViewsStorage().save(updated);
    if (mounted) setState(() => _views = updated);
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _loadContacts() => guardedLoad(_loadContactsBody, stillLoading: () => _loading);

  Future<void> _loadContactsBody() async {
    final contacts = await _storage.loadContacts();
    if (!mounted) return;
    setState(() {
      _contacts = contacts;
      _selectedIds.removeWhere((id) => !contacts.any((c) => c.id == id));
      _loading = false;
    });
  }

  List<Contact> get _filteredContacts {
    final list = _contacts.where((c) {
      if (_searchQuery.isNotEmpty) {
        final q = _searchQuery.toLowerCase();
        final matches = c.name.toLowerCase().contains(q) ||
            c.email.toLowerCase().contains(q) ||
            c.domain.toLowerCase().contains(q) ||
            c.company.toLowerCase().contains(q);
        if (!matches) return false;
      }
      if (_tagFilter != null && !c.tags.contains(_tagFilter)) return false;
      if (_statusFilter != null && c.status != _statusFilter) return false;
      if (_countryFilter != null && c.country != _countryFilter) return false;
      if (_dateFilter != null) {
        final days = int.parse(_dateFilter!);
        if (DateTime.now().difference(c.createdAt).inDays > days) return false;
      }
      return true;
    }).toList();

    int compare(Contact a, Contact b) {
      switch (_sortField) {
        case 'email':
          return a.email.toLowerCase().compareTo(b.email.toLowerCase());
        case 'company':
          return a.company.toLowerCase().compareTo(b.company.toLowerCase());
        case 'status':
          return a.status.toLowerCase().compareTo(b.status.toLowerCase());
        case 'name':
        default:
          return a.name.toLowerCase().compareTo(b.name.toLowerCase());
      }
    }

    list.sort((a, b) => _sortAscending ? compare(a, b) : compare(b, a));
    return list;
  }

  void _setSort(String field) {
    setState(() {
      if (_sortField == field) {
        _sortAscending = !_sortAscending;
      } else {
        _sortField = field;
        _sortAscending = true;
      }
    });
  }

  Future<void> _exportContacts() async {
    final buffer = StringBuffer('Nom;Email;Entreprise;Telephone;Statut;Etiquettes;Note\n');
    for (final c in _filteredContacts) {
      buffer.writeln([
        csvField(c.name),
        csvField(c.email),
        csvField(c.company),
        csvField(c.phone),
        csvField(c.status),
        csvField(c.tags.join(', ')),
        csvField(c.note),
      ].join(';'));
    }
    try {
      final exported = await exportTextFile(content: buffer.toString(), suggestedFileName: 'contacts', extension: 'csv');
      if (!mounted || !exported) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Export terminé.')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Échec de l\'export : ${e.toString()}')),
      );
    }
  }

  Future<void> _exportContactsExcel() async {
    try {
      final exported = await exportExcelFile(
        headers: const ['Nom', 'Email', 'Entreprise', 'Téléphone', 'Statut', 'Étiquettes', 'Note'],
        rows: _filteredContacts
            .map((c) => [c.name, c.email, c.company, c.phone, c.status, c.tags.join(', '), c.note])
            .toList(),
        suggestedFileName: 'contacts',
      );
      if (!mounted || !exported) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Export terminé.')));
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Échec de l\'export : ${e.toString()}')));
    }
  }

  Future<void> _importFile() async {
    setState(() {
      _importing = true;
      _statusMessage = null;
    });
    try {
      // On peut choisir plusieurs fichiers d'un coup (ex. un par pays) : chaque fichier devient
      // une liste de contacts portant exactement son nom.
      final result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['csv', 'xlsx', 'txt'],
        allowMultiple: true,
      );
      final paths = (result?.files ?? []).map((f) => f.path).whereType<String>().toList();
      if (paths.isEmpty) {
        if (mounted) setState(() => _importing = false);
        return;
      }
      final files = <_ImportedFile>[];
      final unreadable = <String>[];
      for (final path in paths) {
        try {
          files.add(_ImportedFile(_listNameFromPath(path), await _importService.importFromFileDetailed(path)));
        } catch (e) {
          unreadable.add('${_listNameFromPath(path)} : $e');
        }
      }
      if (!mounted) return;
      if (files.isEmpty) {
        setState(() {
          _statusMessage = "Aucun fichier lisible. ${unreadable.join(' ; ')}";
          _statusIsError = true;
          _importing = false;
        });
        return;
      }
      final choice = await _confirmImportFiles(files, unreadable);
      if (choice == null) {
        if (mounted) setState(() => _importing = false);
        return;
      }

      var totalRead = 0;
      var totalAdded = 0;
      for (final f in files) {
        totalRead += f.report.contacts.length;
        totalAdded += await _storage.addContacts(f.report.contacts);
      }

      var listsTouched = 0;
      if (choice) {
        // Une liste par fichier, au nom du fichier. Les contacts déjà connus (même adresse) y sont rattachés.
        final all = await _storage.loadContacts();
        final idByEmail = {for (final c in all) c.email.toLowerCase(): c.id};
        final listStorage = ContactListStorage();
        final lists = await listStorage.loadAll();
        for (final f in files) {
          if (f.report.contacts.isEmpty || f.listName.isEmpty) continue;
          final ids = f.report.contacts.map((c) => idByEmail[c.email.toLowerCase()]).whereType<String>().toSet();
          final index = lists.indexWhere((l) => l.name.trim().toLowerCase() == f.listName.toLowerCase());
          if (index >= 0) {
            final merged = {...lists[index].contactIds, ...ids}.toList();
            lists[index] = ContactList(id: lists[index].id, name: lists[index].name, contactIds: merged);
          } else {
            lists.add(ContactList(id: _uuid.v4(), name: f.listName, contactIds: ids.toList()));
          }
          listsTouched++;
        }
        await listStorage.saveAll(lists);
      }

      await ImportHistoryStorage().add(ImportLogEntry(
        id: _uuid.v4(),
        type: 'contact_import',
        timestamp: DateTime.now(),
        summary: 'Import contacts : ${files.length} fichier(s), $totalRead lu(s), $totalAdded nouveau(x) ajouté(s)'
            '${choice ? ', $listsTouched liste(s) créée(s) ou complétée(s)' : ''}',
      ));
      await _loadContacts();
      if (!mounted) return;
      setState(() {
        _statusMessage = '$totalAdded contact(s) ajouté(s) (${totalRead - totalAdded} déjà existant(s) ignoré(s))'
            '${choice ? ' — $listsTouched liste(s) au nom des fichiers.' : '.'}'
            '${unreadable.isEmpty ? '' : ' Fichiers non lus : ${unreadable.join(' ; ')}'}';
        _statusIsError = unreadable.isNotEmpty;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _statusMessage = "Échec de l'import : ${e.toString()}";
        _statusIsError = true;
      });
    } finally {
      if (mounted) setState(() => _importing = false);
    }
  }

  /// Nom de liste = nom du fichier, sans l'extension.
  String _listNameFromPath(String path) {
    final base = path.split(RegExp(r'[\\/]')).last;
    final dot = base.lastIndexOf('.');
    return (dot > 0 ? base.substring(0, dot) : base).trim();
  }

  /// Aperçu avant import de un ou plusieurs fichiers. Retourne null si annulé,
  /// sinon true (créer une liste par fichier) ou false (contacts seuls).
  Future<bool?> _confirmImportFiles(List<_ImportedFile> files, List<String> unreadable) {
    var createLists = true;
    final totalValid = files.fold<int>(0, (n, f) => n + f.report.contacts.length);
    return showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Aperçu de l\'import'),
          content: SizedBox(
            width: 560,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('${files.length} fichier(s) — $totalValid adresse(s) valide(s) au total.',
                      style: const TextStyle(fontWeight: FontWeight.w600)),
                  const SizedBox(height: 8),
                  for (final f in files)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('${f.listName} : ${f.report.contacts.length} valide(s)'
                              '${f.report.rejected.isEmpty ? '' : ', ${f.report.rejected.length} refusée(s)'
                                  ' (dont ${f.report.duplicatesInFile} doublon(s))'}'),
                          for (final r in f.report.rejected.where((r) => !r.reason.startsWith('Doublon')).take(3))
                            Text('   ligne ${r.line} : ${r.value} — ${r.reason}', style: const TextStyle(fontSize: 12, color: Colors.grey)),
                        ],
                      ),
                    ),
                  if (unreadable.isNotEmpty)
                    Text('Fichiers illisibles : ${unreadable.join(' ; ')}', style: const TextStyle(fontSize: 12, color: Colors.red)),
                  const Divider(),
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    value: createLists,
                    onChanged: (v) => setDialogState(() => createLists = v ?? true),
                    title: const Text('Créer une liste par fichier, portant le nom du fichier'),
                    subtitle: const Text('Ex. « Bénin.csv » devient la liste « Bénin ». Une liste du même nom est complétée.'),
                  ),
                  const Text(
                    'Les adresses déjà présentes dans vos contacts ne sont pas dupliquées : elles sont simplement rattachées à la liste.',
                    style: TextStyle(fontSize: 12),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context), child: const Text('Annuler')),
            FilledButton(
              onPressed: totalValid == 0 ? null : () => Navigator.pop(context, createLists),
              child: Text('Importer $totalValid contact(s)'),
            ),
          ],
        ),
      ),
    );
  }

  /// Aperçu avant import : adresses valides, lignes refusées (avec la raison) et doublons.
  Future<bool?> _confirmImport(ImportResult report) {
    final shown = report.rejected.take(15).toList();
    return showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Aperçu de l\'import'),
        content: SizedBox(
          width: 520,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('${report.contacts.length} adresse(s) valide(s) sur ${report.totalRows} ligne(s).',
                    style: const TextStyle(fontWeight: FontWeight.w600)),
                if (report.rejected.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Text('${report.rejected.length} ligne(s) refusée(s) '
                      '(dont ${report.duplicatesInFile} doublon(s) dans le fichier) :'),
                  const SizedBox(height: 6),
                  for (final r in shown)
                    Text('• ligne ${r.line} : ${r.value}  —  ${r.reason}', style: const TextStyle(fontSize: 12)),
                  if (report.rejected.length > shown.length)
                    Text('… et ${report.rejected.length - shown.length} autre(s).', style: const TextStyle(fontSize: 12)),
                ],
                const SizedBox(height: 10),
                const Text(
                  'Les adresses déjà présentes dans vos contacts ne seront pas ajoutées une seconde fois.',
                  style: TextStyle(fontSize: 12),
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Annuler')),
          FilledButton(
            onPressed: report.contacts.isEmpty ? null : () => Navigator.pop(context, true),
            child: Text('Importer ${report.contacts.length} contact(s)'),
          ),
        ],
      ),
    );
  }

  /// Valeurs saisies pour les champs actuels, en gardant celles des champs supprimés depuis.
  Map<String, String> _customValues(
      List<String> names, Map<String, TextEditingController> controllers, Map<String, String> previous) {
    final out = <String, String>{...previous};
    for (final n in names) {
      final v = controllers[n]?.text.trim() ?? '';
      if (v.isEmpty) {
        out.remove(n);
      } else {
        out[n] = v;
      }
    }
    return out;
  }

  Future<void> _showContactDialog({Contact? existing}) async {
    final nameController = TextEditingController(text: existing?.name ?? '');
    final emailController = TextEditingController(text: existing?.email ?? '');
    final companyController = TextEditingController(text: existing?.company ?? '');
    final fieldNames = await CustomFields().load();
    final customControllers = {
      for (final f in fieldNames) f: TextEditingController(text: existing?.custom[f] ?? ''),
    };
    final noteController = TextEditingController(text: existing?.note ?? '');
    final tagInputController = TextEditingController();
    final selectedTags = <String>{...(existing?.tags ?? [])};
    var status = existing?.status ?? '';

    final saved = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: Text(existing == null ? 'Ajouter un contact' : 'Modifier le contact'),
          content: SizedBox(
            width: 480,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  TextField(controller: nameController, decoration: const InputDecoration(labelText: 'Nom')),
                  const SizedBox(height: 8),
                  TextField(controller: emailController, decoration: const InputDecoration(labelText: 'E-mail')),
                  const SizedBox(height: 8),
                  TextField(controller: companyController, decoration: const InputDecoration(labelText: 'Entreprise (facultatif)')),
                  const SizedBox(height: 8),
                  for (final f in fieldNames) ...[
                    TextField(controller: customControllers[f], decoration: InputDecoration(labelText: '$f (champ personnalisé)')),
                    const SizedBox(height: 8),
                  ],
                  DropdownButtonFormField<String>(
                    initialValue: status.isEmpty ? null : status,
                    decoration: const InputDecoration(labelText: 'Statut'),
                    items: const [
                      DropdownMenuItem(value: 'Actif', child: Text('Actif')),
                      DropdownMenuItem(value: 'Inactif', child: Text('Inactif')),
                      DropdownMenuItem(value: 'Ne plus contacter', child: Text('Ne plus contacter')),
                    ],
                    onChanged: (value) => setDialogState(() => status = value ?? ''),
                  ),
                  const SizedBox(height: 12),
                  const Text('Étiquettes', style: TextStyle(fontWeight: FontWeight.w600)),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: predefinedContactTags
                        .map((tag) => FilterChip(
                              label: Text(tag),
                              selected: selectedTags.contains(tag),
                              onSelected: (sel) => setDialogState(() {
                                if (sel) {
                                  selectedTags.add(tag);
                                } else {
                                  selectedTags.remove(tag);
                                }
                              }),
                            ))
                        .toList(),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: tagInputController,
                          decoration: const InputDecoration(labelText: 'Étiquette personnalisée'),
                          onSubmitted: (value) {
                            if (value.trim().isNotEmpty) {
                              setDialogState(() {
                                selectedTags.add(value.trim());
                                tagInputController.clear();
                              });
                            }
                          },
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.add),
                        tooltip: 'Ajouter l\'étiquette',
                        onPressed: () {
                          if (tagInputController.text.trim().isNotEmpty) {
                            setDialogState(() {
                              selectedTags.add(tagInputController.text.trim());
                              tagInputController.clear();
                            });
                          }
                        },
                      ),
                    ],
                  ),
                  if (selectedTags.any((t) => !predefinedContactTags.contains(t)))
                    Wrap(
                      spacing: 6,
                      children: selectedTags
                          .where((t) => !predefinedContactTags.contains(t))
                          .map((t) => Chip(
                                label: Text(t),
                                onDeleted: () => setDialogState(() => selectedTags.remove(t)),
                              ))
                          .toList(),
                    ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: noteController,
                    decoration: const InputDecoration(labelText: 'Note', border: OutlineInputBorder()),
                    maxLines: 3,
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Annuler')),
            FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Enregistrer')),
          ],
        ),
      ),
    );

    if (saved == true && emailController.text.trim().isNotEmpty) {
      if (existing == null) {
        await _storage.addContact(Contact(
          id: _uuid.v4(),
          name: nameController.text.trim().isEmpty ? emailController.text.trim() : nameController.text.trim(),
          email: emailController.text.trim(),
          company: companyController.text.trim(),
          tags: selectedTags.toList(),
          note: noteController.text.trim(),
          status: status,
          custom: _customValues(fieldNames, customControllers, const {}),
        ));
      } else {
        await _storage.updateContact(existing.copyWith(
          name: nameController.text.trim().isEmpty ? emailController.text.trim() : nameController.text.trim(),
          email: emailController.text.trim(),
          company: companyController.text.trim(),
          tags: selectedTags.toList(),
          note: noteController.text.trim(),
          status: status,
          custom: _customValues(fieldNames, customControllers, existing.custom),
        ));
      }
      await _loadContacts();
    }
    nameController.dispose();
    emailController.dispose();
    companyController.dispose();
    for (final c in customControllers.values) {
      c.dispose();
    }
    noteController.dispose();
    tagInputController.dispose();
  }

  Future<void> _showHistoryFor(Contact contact) async {
    final allHistory = await HistoryStorage().loadAll();
    final related = allHistory.where((e) => e.to.toLowerCase() == contact.email.toLowerCase()).toList();
    if (!mounted) return;
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Historique — ${contact.name}'),
        content: SizedBox(
          width: 450,
          height: 350,
          child: related.isEmpty
              ? const Center(child: Text('Aucun e-mail envoyé à ce contact pour le moment.'))
              : ListView.builder(
                  itemCount: related.length,
                  itemBuilder: (context, index) {
                    final SentEmailLog e = related[index];
                    return ListTile(
                      dense: true,
                      leading: Icon(e.success ? Icons.check_circle : Icons.error,
                          color: e.success ? Colors.green : Colors.red, size: 18),
                      title: Text(e.subject.isEmpty ? '(sans objet)' : e.subject),
                      subtitle: Text('${e.sentAt.day}/${e.sentAt.month}/${e.sentAt.year}'),
                    );
                  },
                ),
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Fermer'))],
      ),
    );
  }

  /// Regroupe les contacts partageant la même adresse e-mail (insensible
  /// à la casse) — typiquement des doublons créés par une faute de frappe
  /// sur le nom lors d'imports séparés.
  List<List<Contact>> get _duplicateGroups {
    final byEmail = <String, List<Contact>>{};
    for (final c in _contacts) {
      byEmail.putIfAbsent(c.email.trim().toLowerCase(), () => []).add(c);
    }
    return byEmail.values.where((g) => g.length > 1).toList();
  }

  Future<void> _mergeGroup(List<Contact> group) async {
    final kept = group.first;
    final others = group.skip(1).toList();
    final mergedTags = <String>{...kept.tags};
    var mergedNote = kept.note;
    var company = kept.company;
    var phone = kept.phone;
    var status = kept.status;
    final custom = Map<String, String>.of(kept.custom);
    for (final o in others) {
      mergedTags.addAll(o.tags);
      // Un refus de contact n'est JAMAIS perdu par une fusion.
      if (o.status == 'Ne plus contacter') status = o.status;
      if (status.isEmpty) status = o.status;
      o.custom.forEach((k, v) {
        if ((custom[k] ?? '').isEmpty) custom[k] = v;
      });
      if (mergedNote.isEmpty) mergedNote = o.note;
      if (company.isEmpty) company = o.company;
      if (phone.isEmpty) phone = o.phone;
    }
    await _storage.updateContact(kept.copyWith(tags: mergedTags.toList(), note: mergedNote, company: company, phone: phone, status: status, custom: custom));
    // Les listes qui contenaient un doublon contiennent désormais le contact conservé.
    final removedIds = others.map((o) => o.id).toSet();
    final listStorage = ContactListStorage();
    final lists = await listStorage.loadAll();
    var listsChanged = false;
    final newLists = <ContactList>[];
    for (final l in lists) {
      if (l.contactIds.any(removedIds.contains)) {
        final ids = <String>[];
        for (final id in l.contactIds) {
          final mapped = removedIds.contains(id) ? kept.id : id;
          if (!ids.contains(mapped)) ids.add(mapped);
        }
        newLists.add(ContactList(id: l.id, name: l.name, contactIds: ids));
        listsChanged = true;
      } else {
        newLists.add(l);
      }
    }
    if (listsChanged) await listStorage.saveAll(newLists);
    for (final o in others) {
      await _storage.removeContact(o.id);
    }
    await _loadContacts();
  }

  Future<void> _showMergeDuplicatesDialog() async {
    final groups = _duplicateGroups;
    if (groups.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Aucun doublon détecté.')));
      return;
    }
    await showDialog<void>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) {
          final remaining = _duplicateGroups;
          return AlertDialog(
            title: Text('Doublons détectés (${remaining.length})'),
            content: SizedBox(
              width: 480,
              child: remaining.isEmpty
                  ? const Text('Tous les doublons ont été fusionnés.')
                  : ListView.builder(
                      shrinkWrap: true,
                      itemCount: remaining.length,
                      itemBuilder: (context, index) {
                        final group = remaining[index];
                        return Card(
                          child: ListTile(
                            title: Text(group.first.email),
                            subtitle: Text('Noms : ${group.map((c) => c.name).join(', ')}'),
                            trailing: TextButton(
                              onPressed: () async {
                                await _mergeGroup(group);
                                setDialogState(() {});
                              },
                              child: const Text('Fusionner'),
                            ),
                          ),
                        );
                      },
                    ),
            ),
            actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Fermer'))],
          );
        },
      ),
    );
  }

  /// Menu du clic droit sur une ligne de contact (Windows).
  Future<void> _contextMenu(Offset position, Contact contact) async {
    final box = Overlay.of(context).context.findRenderObject() as RenderBox;
    final choice = await showMenu<String>(
      context: context,
      position: RelativeRect.fromRect(position & const Size(1, 1), Offset.zero & box.size),
      items: const [
        PopupMenuItem(value: 'write', child: Text('Écrire à ce contact')),
        PopupMenuItem(value: 'copy', child: Text('Copier l\'adresse e-mail')),
        PopupMenuItem(value: 'edit', child: Text('Modifier')),
        PopupMenuItem(value: 'history', child: Text('Voir l\'historique')),
        PopupMenuItem(value: 'delete', child: Text('Supprimer')),
      ],
    );
    if (!mounted || choice == null) return;
    switch (choice) {
      case 'write':
        ComposePrefill.instance.pendingContacts = [contact];
        widget.onNavigate?.call(3);
        break;
      case 'copy':
        await Clipboard.setData(ClipboardData(text: contact.email));
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Adresse copiée : ${contact.email}')));
        }
        break;
      case 'edit':
        await _showContactDialog(existing: contact);
        break;
      case 'history':
        await _showHistoryFor(contact);
        break;
      case 'delete':
        await _removeContact(contact.id);
        break;
    }
  }

  void _goToComposeWithSelection() {
    final selected = _contacts.where((c) => _selectedIds.contains(c.id)).toList();
    if (selected.isEmpty) return;
    ComposePrefill.instance.pendingContacts = selected;
    widget.onNavigate?.call(3);
  }

  void _goToStudioWithSelection() {
    final selected = _contacts.where((c) => _selectedIds.contains(c.id)).toList();
    if (selected.isEmpty) return;
    ComposePrefill.instance.pendingStudioContacts = selected;
    widget.onNavigate?.call(13);
  }

  Future<void> _removeContact(String id) async {
    final contact = _contacts.firstWhere((c) => c.id == id);
    await deleteWithUndo(
      context: context,
      itemLabel: contact.name,
      onDelete: () async {
        await _storage.removeContact(id);
        await _loadContacts();
      },
      onUndo: () async {
        await _storage.addContact(contact);
        await _loadContacts();
      },
    );
  }

  void _toggleSelectAll(bool? checked) {
    final visible = _filteredContacts;
    setState(() {
      if (checked == true) {
        _selectedIds.addAll(visible.map((c) => c.id));
      } else {
        _selectedIds.removeWhere((id) => visible.any((c) => c.id == id));
      }
    });
  }

  Future<void> _deleteSelection() async {
    if (_selectedIds.isEmpty) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Confirmer la suppression'),
        content: Text('Vous êtes sur le point de supprimer ${_selectedIds.length} contact(s). Voulez-vous continuer ?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Annuler')),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            child: const Text('Confirmer'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await _storage.removeContacts(_selectedIds);
    if (!mounted) return;
    setState(() => _selectedIds.clear());
    await _loadContacts();
  }

  Widget _statPill(ColorScheme cs, IconData icon, String label, int value, Color color) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: Color.alphaBlend(color.withValues(alpha: 0.12), cs.surfaceContainerLow),
          border: Border.all(color: color.withValues(alpha: 0.6)),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 16, color: color),
            const SizedBox(width: 8),
            Text('$label ', style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant)),
            Text('$value', style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800)),
          ],
        ),
      );

  Color _statusColor(String status) {
    switch (status) {
      case 'Actif':
        return const Color(0xFF26C6A0);
      case 'Ne plus contacter':
        return const Color(0xFFF23645);
      case 'Inactif':
        return const Color(0xFF90A4AE);
      default:
        return const Color(0xFFFF9800);
    }
  }

  Widget _wideHeader(ColorScheme cs) {
    TextStyle st() => TextStyle(fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: 0.5, color: cs.onSurfaceVariant);
    Widget sortable(String label, String field) => InkWell(
          onTap: () => _setSort(field),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(label, style: st()),
              if (_sortField == field)
                Icon(_sortAscending ? Icons.arrow_upward : Icons.arrow_downward, size: 12, color: cs.primary),
            ],
          ),
        );
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
      decoration: BoxDecoration(
        color: cs.surfaceContainerHigh,
        border: Border(bottom: BorderSide(color: cs.primary, width: 2)),
      ),
      child: Row(
        children: [
          const SizedBox(width: 40),
          Expanded(flex: 3, child: sortable('NOM', 'name')),
          Expanded(flex: 4, child: sortable('E-MAIL', 'email')),
          Expanded(flex: 3, child: sortable('ENTREPRISE', 'company')),
          Expanded(flex: 2, child: sortable('STATUT', 'status')),
          Expanded(flex: 3, child: Text('ÉTIQUETTES', style: st())),
          const SizedBox(width: 96),
        ],
      ),
    );
  }

  Widget _wideRow(ColorScheme cs, Contact contact, bool selected, int index) {
    final color = _statusColor(contact.status);
    return InkWell(
      onTap: () => _showContactDialog(existing: contact),
      onSecondaryTapDown: (d) => _contextMenu(d.globalPosition, contact),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
        decoration: BoxDecoration(
          color: selected
              ? cs.primary.withValues(alpha: 0.14)
              : (index.isEven ? Colors.transparent : cs.onSurface.withValues(alpha: 0.03)),
          border: Border(bottom: BorderSide(color: cs.outlineVariant.withValues(alpha: 0.5))),
        ),
        child: Row(
          children: [
            SizedBox(
              width: 40,
              child: Checkbox(
                value: selected,
                onChanged: (checked) => setState(() {
                  if (checked == true) {
                    _selectedIds.add(contact.id);
                  } else {
                    _selectedIds.remove(contact.id);
                  }
                }),
              ),
            ),
            Expanded(
              flex: 3,
              child: Text(contact.name, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600)),
            ),
            Expanded(
              flex: 4,
              child: Text(contact.email, overflow: TextOverflow.ellipsis, style: TextStyle(color: cs.onSurfaceVariant)),
            ),
            Expanded(
              flex: 3,
              child: Text(contact.company, overflow: TextOverflow.ellipsis, style: TextStyle(color: cs.onSurfaceVariant)),
            ),
            Expanded(
              flex: 2,
              child: Align(
                alignment: Alignment.centerLeft,
                child: contact.status.isEmpty
                    ? const SizedBox.shrink()
                    : Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                        decoration: BoxDecoration(
                          color: color.withValues(alpha: 0.18),
                          border: Border.all(color: color),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Text(contact.status,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: color)),
                      ),
              ),
            ),
            Expanded(
              flex: 3,
              child: Text(contact.tags.join(' · '), overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant)),
            ),
            SizedBox(
              width: 96,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  IconButton(
                    icon: const Icon(Icons.history, size: 18),
                    tooltip: 'Historique',
                    visualDensity: VisualDensity.compact,
                    onPressed: () => _showHistoryFor(contact),
                  ),
                  IconButton(
                    icon: const Icon(Icons.delete_outline, size: 18),
                    tooltip: 'Supprimer le contact',
                    visualDensity: VisualDensity.compact,
                    onPressed: () => _removeContact(contact.id),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_loading && loadError != null) return loadErrorView(_loadContacts);
    if (_loading) {
      return const SkeletonListLoader();
    }

    final visible = _filteredContacts;
    final allSelected = visible.isNotEmpty && visible.every((c) => _selectedIds.contains(c.id));
    final allTags = _contacts.expand((c) => c.tags).toSet().toList()..sort();
    final allCountries = _contacts.map((c) => c.country).whereType<String>().toSet().toList()..sort();
    final wide = MediaQuery.of(context).size.width >= 820;
    final cs = Theme.of(context).colorScheme;
    final activeCount = _contacts.where((c) => c.status == 'Actif').length;
    final blockedCount = _contacts.where((c) => c.status == 'Ne plus contacter').length;

    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ScreenHeader(
            title: 'Carnet d\'adresses (${_contacts.length})',
            actions: [
              OutlinedButton.icon(
                onPressed: _showMergeDuplicatesDialog,
                icon: const Icon(Icons.merge_type),
                label: const Text('Fusionner les doublons'),
              ),
              OutlinedButton.icon(
                onPressed: _contacts.isEmpty ? null : _exportContacts,
                icon: const Icon(Icons.download),
                label: const Text('Exporter CSV'),
              ),
              OutlinedButton.icon(
                onPressed: _contacts.isEmpty ? null : _exportContactsExcel,
                icon: const Icon(Icons.table_chart_outlined),
                label: const Text('Exporter Excel'),
              ),
              OutlinedButton.icon(
                onPressed: _importing ? null : _importFile,
                icon: _importing
                    ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.upload_file),
                label: Text(_importing ? 'Import…' : 'Importer Excel/CSV'),
              ),
              FilledButton.icon(
                onPressed: () => _showContactDialog(),
                icon: const Icon(Icons.person_add),
                label: const Text('Ajouter'),
              ),
            ],
          ),
          if (_statusMessage != null)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(_statusMessage!, style: TextStyle(color: _statusIsError ? Colors.red : Colors.green)),
            ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 10,
            runSpacing: 8,
            children: [
              _statPill(cs, Icons.people, 'Total', _contacts.length, const Color(0xFF26C6A0)),
              _statPill(cs, Icons.check_circle_outline, 'Actifs', activeCount, const Color(0xFF2962FF)),
              _statPill(cs, Icons.block, 'Ne plus contacter', blockedCount, const Color(0xFFF23645)),
              _statPill(cs, Icons.filter_alt_outlined, 'Affichés', visible.length, const Color(0xFFFF9800)),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _searchController,
                  decoration: const InputDecoration(
                    labelText: 'Rechercher (nom, e-mail, domaine, entreprise)',
                    prefixIcon: Icon(Icons.search),
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                  onChanged: (value) => setState(() => _searchQuery = value),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 12,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              DropdownButton<String?>(
                hint: const Text('Étiquette'),
                value: _tagFilter,
                items: [
                  const DropdownMenuItem(value: null, child: Text('Toutes les étiquettes')),
                  ...allTags.map((t) => DropdownMenuItem(value: t, child: Text(t))),
                ],
                onChanged: (value) => setState(() => _tagFilter = value),
              ),
              const SizedBox(width: 12),
              DropdownButton<String?>(
                hint: const Text('Statut'),
                value: _statusFilter,
                items: const [
                  DropdownMenuItem(value: null, child: Text('Tous les statuts')),
                  DropdownMenuItem(value: 'Actif', child: Text('Actif')),
                  DropdownMenuItem(value: 'Inactif', child: Text('Inactif')),
                  DropdownMenuItem(value: 'Ne plus contacter', child: Text('Ne plus contacter')),
                ],
                onChanged: (value) => setState(() => _statusFilter = value),
              ),
              DropdownButton<String?>(
                hint: const Text('Pays'),
                value: _countryFilter,
                items: [
                  const DropdownMenuItem(value: null, child: Text('Tous les pays')),
                  ...allCountries.map((c) => DropdownMenuItem(value: c, child: Text(c))),
                ],
                onChanged: (value) => setState(() => _countryFilter = value),
              ),
              DropdownButton<String?>(
                hint: const Text('Ajoutés'),
                value: _dateFilter,
                items: const [
                  DropdownMenuItem(value: null, child: Text('À tout moment')),
                  DropdownMenuItem(value: '7', child: Text('7 derniers jours')),
                  DropdownMenuItem(value: '30', child: Text('30 derniers jours')),
                  DropdownMenuItem(value: '90', child: Text('90 derniers jours')),
                ],
                onChanged: (value) => setState(() => _dateFilter = value),
              ),
              PopupMenuButton<String>(
                tooltip: 'Vues enregistrées',
                onSelected: (v) {
                  if (v == 'save') {
                    _saveCurrentView();
                  } else if (v.startsWith('apply:')) {
                    final i = int.tryParse(v.substring(6));
                    if (i != null && i < _views.length) _applyView(_views[i]);
                  } else if (v.startsWith('del:')) {
                    final i = int.tryParse(v.substring(4));
                    if (i != null && i < _views.length) _deleteView(i);
                  }
                },
                itemBuilder: (_) => [
                  for (var i = 0; i < _views.length; i++)
                    PopupMenuItem(value: 'apply:$i', child: Text(_views[i].name)),
                  if (_views.isNotEmpty) const PopupMenuDivider(),
                  const PopupMenuItem(value: 'save', child: Text('Enregistrer la vue actuelle…')),
                  for (var i = 0; i < _views.length; i++)
                    PopupMenuItem(value: 'del:$i', child: Text('Supprimer « ${_views[i].name} »')),
                ],
                child: const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [Icon(Icons.bookmarks_outlined, size: 18), SizedBox(width: 6), Text('Vues')],
                  ),
                ),
              ),
            ],
          ),
          if (visible.isNotEmpty) ...[
            const SizedBox(height: 12),
            Row(
              children: [
                Checkbox(value: allSelected, onChanged: _toggleSelectAll),
                const Text('Tout sélectionner'),
                const SizedBox(width: 16),
                if (_selectedIds.isNotEmpty) Text('${_selectedIds.length} sélectionné(s)'),
                const Spacer(),
                if (_selectedIds.isNotEmpty)
                  FilledButton.icon(
                    onPressed: _goToComposeWithSelection,
                    icon: const Icon(Icons.edit_outlined),
                    label: Text('Rédiger (${_selectedIds.length})'),
                  ),
                if (_selectedIds.isNotEmpty) const SizedBox(width: 8),
                if (_selectedIds.isNotEmpty)
                  OutlinedButton.icon(
                    onPressed: _goToStudioWithSelection,
                    icon: const Icon(Icons.auto_awesome_mosaic_outlined),
                    label: const Text('Studio'),
                  ),
                const SizedBox(width: 12),
                SortMenuButton(
                  currentField: _sortField,
                  ascending: _sortAscending,
                  options: const {
                    'name': 'Nom',
                    'email': 'E-mail',
                    'company': 'Entreprise',
                    'status': 'Statut',
                  },
                  onSelected: _setSort,
                ),
                const SizedBox(width: 12),
                TextButton.icon(
                  onPressed: _selectedIds.isEmpty ? null : _deleteSelection,
                  icon: const Icon(Icons.delete_sweep_outlined),
                  label: const Text('Supprimer la sélection'),
                  style: TextButton.styleFrom(foregroundColor: _selectedIds.isEmpty ? null : Colors.red),
                ),
              ],
            ),
          ],
          const SizedBox(height: 8),
          if (wide && visible.isNotEmpty) _wideHeader(cs),
          Expanded(
            child: visible.isEmpty
                ? const EmptyState(
                    icon: Icons.people_outline,
                    title: 'Aucun contact',
                    subtitle: 'Ajoutez un contact, importez un fichier, ou changez vos filtres.',
                  )
                : ListView.builder(
                    itemCount: visible.length,
                    itemBuilder: (context, index) {
                      final contact = visible[index];
                      final selected = _selectedIds.contains(contact.id);
                      if (wide) return _wideRow(cs, contact, selected, index);
                      return Card(
                        child: ListTile(
                          leading: Checkbox(
                            value: selected,
                            onChanged: (checked) => setState(() {
                              if (checked == true) {
                                _selectedIds.add(contact.id);
                              } else {
                                _selectedIds.remove(contact.id);
                              }
                            }),
                          ),
                          title: Text(contact.name),
                          subtitle: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(contact.email + (contact.company.isNotEmpty ? ' • ${contact.company}' : '')),
                              if (contact.tags.isNotEmpty || contact.status.isNotEmpty)
                                Padding(
                                  padding: const EdgeInsets.only(top: 4),
                                  child: Wrap(
                                    spacing: 4,
                                    children: [
                                      if (contact.status.isNotEmpty)
                                        Chip(
                                          label: Text(contact.status, style: const TextStyle(fontSize: 11)),
                                          visualDensity: VisualDensity.compact,
                                          materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                        ),
                                      ...contact.tags.map((t) => Chip(
                                            label: Text(t, style: const TextStyle(fontSize: 11)),
                                            visualDensity: VisualDensity.compact,
                                            materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                          )),
                                    ],
                                  ),
                                ),
                            ],
                          ),
                          isThreeLine: contact.tags.isNotEmpty || contact.status.isNotEmpty,
                          onTap: () => _showContactDialog(existing: contact),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              IconButton(
                                icon: const Icon(Icons.history),
                                tooltip: 'Historique',
                                onPressed: () => _showHistoryFor(contact),
                              ),
                              IconButton(
                                icon: const Icon(Icons.delete_outline),
                                tooltip: 'Supprimer le contact',
                                onPressed: () => _removeContact(contact.id),
                              ),
                            ],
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

class _ImportedFile {
  final String listName;
  final ImportResult report;
  _ImportedFile(this.listName, this.report);
}
