import 'dart:async';
import '../widgets/load_error_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:uuid/uuid.dart';
import '../models/email_draft.dart';
import '../models/sent_email_log.dart';
import '../services/compose_prefill.dart';
import '../services/message_archive.dart';
import '../services/history_storage.dart';
import '../widgets/empty_state.dart';
import '../widgets/confirm_delete.dart';
import '../widgets/sort_menu_button.dart';
import '../services/export_helper.dart';
import '../widgets/screen_header.dart';
import '../widgets/skeleton_loader.dart';

class HistoryScreen extends StatefulWidget {
  final bool onlySuccess;
  final void Function(int index)? onNavigate;
  const HistoryScreen({super.key, required this.onlySuccess, this.onNavigate});

  @override
  State<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends State<HistoryScreen> {
  final _storage = HistoryStorage();
  bool _loading = true;
  List<SentEmailLog> _entries = [];
  final Set<String> _selectedIds = {};
  String _sortField = 'date';
  bool _sortAscending = false;
  String? _accountFilter;
  String _query = '';
  Map<String, ArchivedMessage> _archive = {};

  List<SentEmailLog> get _sortedEntries {
    final q = _query.trim().toLowerCase();
    bool matches(SentEmailLog e) {
      if (q.isEmpty) return true;
      if (e.to.toLowerCase().contains(q) || e.subject.toLowerCase().contains(q)) return true;
      final m = e.messageId == null ? null : _archive[e.messageId];
      return m != null && (m.body.toLowerCase().contains(q) || m.subject.toLowerCase().contains(q));
    }

    final list = _entries.where((e) => (_accountFilter == null || e.accountEmail == _accountFilter) && matches(e)).toList();
    int compare(SentEmailLog a, SentEmailLog b) {
      switch (_sortField) {
        case 'to':
          return a.to.toLowerCase().compareTo(b.to.toLowerCase());
        case 'subject':
          return a.subject.toLowerCase().compareTo(b.subject.toLowerCase());
        case 'date':
        default:
          return a.sentAt.compareTo(b.sentAt);
      }
    }

    list.sort((a, b) => _sortAscending ? compare(a, b) : compare(b, a));
    return list;
  }

  List<String> get _accountOptions => _entries.map((e) => e.accountEmail).toSet().toList()..sort();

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

  @override
  void initState() {
    super.initState();
    HistoryStorage.changes.addListener(_onHistoryChanged);
    _load();
  }

  String? _error;
  Timer? _debounce;

  /// Chargement protégé : une erreur ou un délai dépassé affiche un message avec « Réessayer » (jamais un écran vide).
  Future<void> _load() async {
    if (_error != null && mounted) setState(() => _error = null);
    try {
      await _doLoad().timeout(const Duration(seconds: 30));
    } catch (e) {
      if (mounted && _loading) setState(() => _error = e is TimeoutException ? 'Le chargement a pris trop de temps.' : '$e');
    }
  }

  void _onHistoryChanged() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 800), () {
      if (mounted) _load();
    });
  }

  @override
  void dispose() {
    HistoryStorage.changes.removeListener(_onHistoryChanged);
    _debounce?.cancel();
    super.dispose();
  }

  Future<void> _doLoad() async {
    final all = await _storage.loadAll();
    final filtered = all.where((e) => e.success == widget.onlySuccess).toList();
    Map<String, ArchivedMessage> archive = {};
    try {
      archive = await MessageArchive().loadMap();
    } catch (_) {}
    if (!mounted) return;
    setState(() {
      _archive = archive;
      _entries = filtered;
      _selectedIds.removeWhere((id) => !filtered.any((e) => e.id == id));
      _loading = false;
    });
  }

  Future<void> _exportHistory() async {
    final buffer = StringBuffer('Destinataire;Objet;Date;Statut;Erreur\n');
    for (final e in _sortedEntries) {
      buffer.writeln([
        csvField(e.to),
        csvField(e.subject),
        csvField('${e.sentAt.day}/${e.sentAt.month}/${e.sentAt.year} ${e.sentAt.hour.toString().padLeft(2, '0')}:${e.sentAt.minute.toString().padLeft(2, '0')}'),
        csvField(e.success ? 'Envoyé' : 'Échec'),
        csvField(e.errorMessage ?? ''),
      ].join(';'));
    }
    try {
      final exported = await exportTextFile(
        content: buffer.toString(),
        suggestedFileName: widget.onlySuccess ? 'historique_envoyes' : 'historique_echecs',
        extension: 'csv',
      );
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

  Future<void> _exportHistoryExcel() async {
    try {
      final exported = await exportExcelFile(
        headers: const ['Destinataire', 'Objet', 'Date', 'Statut', 'Erreur'],
        rows: _sortedEntries
            .map((e) => [
                  e.to,
                  e.subject,
                  '${e.sentAt.day}/${e.sentAt.month}/${e.sentAt.year} ${e.sentAt.hour.toString().padLeft(2, '0')}:${e.sentAt.minute.toString().padLeft(2, '0')}',
                  e.success ? 'Envoyé' : 'Échec',
                  e.errorMessage ?? '',
                ])
            .toList(),
        suggestedFileName: widget.onlySuccess ? 'historique_envoyes' : 'historique_echecs',
      );
      if (!mounted || !exported) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Export terminé.')));
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Échec de l\'export : ${e.toString()}')));
    }
  }

  Future<void> _clearAll() async {
    if (_entries.isEmpty) return;
    final ok = await confirmDelete(context, '${_entries.length} entrée(s)');
    if (!ok) return;
    await _storage.removeEntries(_entries.map((e) => e.id).toSet());
    if (!mounted) return;
    setState(() => _selectedIds.clear());
    await _load();
  }

  void _toggleSelectAll(bool? checked) {
    setState(() {
      if (checked == true) {
        _selectedIds
          ..clear()
          ..addAll(_entries.map((e) => e.id));
      } else {
        _selectedIds.clear();
      }
    });
  }

  Future<void> _deleteSelection() async {
    if (_selectedIds.isEmpty) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Confirmer la suppression'),
        content: Text('Vous êtes sur le point de supprimer ${_selectedIds.length} élément(s). Voulez-vous continuer ?'),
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
    await _storage.removeEntries(_selectedIds);
    if (!mounted) return;
    setState(() => _selectedIds.clear());
    await _load();
  }

  Widget _wideRow(SentEmailLog entry, bool selected, int index) {
    final cs = Theme.of(context).colorScheme;
    final color = entry.success ? const Color(0xFF26C6A0) : const Color(0xFFF23645);
    final t = entry.sentAt;
    final date = '${t.day.toString().padLeft(2, '0')}/${t.month.toString().padLeft(2, '0')}/${t.year}';
    final hour = '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onSecondaryTapDown: (d) => _contextMenu(d.globalPosition, entry),
      child: Container(
      margin: const EdgeInsets.only(bottom: 4),
      decoration: BoxDecoration(
        color: selected ? cs.primary.withValues(alpha: 0.14) : cs.surfaceContainerLow,
        border: Border(left: BorderSide(color: color, width: 5)),
      ),
      padding: const EdgeInsets.fromLTRB(6, 4, 10, 4),
      child: Row(
        children: [
          Checkbox(
            value: selected,
            onChanged: (checked) => setState(() {
              if (checked == true) {
                _selectedIds.add(entry.id);
              } else {
                _selectedIds.remove(entry.id);
              }
            }),
          ),
          SizedBox(
            width: 96,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(date, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700)),
                Text(hour, style: TextStyle(fontSize: 11.5, color: cs.onSurfaceVariant)),
              ],
            ),
          ),
          Expanded(
            flex: 3,
            child: Text(entry.to, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600)),
          ),
          Expanded(
            flex: 4,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(entry.subject.isEmpty ? '(sans objet)' : entry.subject, overflow: TextOverflow.ellipsis),
                if (entry.errorMessage != null)
                  Text(entry.errorMessage!, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11.5, color: color)),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.18),
              border: Border.all(color: color),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Text(entry.success ? 'Accepté' : 'Échec', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: color)),
          ),
        ],
      ),
    ),
    );
  }

  /// Rouvre un message déjà envoyé dans Rédaction (comme brouillon neuf, sans toucher à l'original).
  void _reuse(SentEmailLog entry) {
    final archived = entry.messageId == null ? null : _archive[entry.messageId];
    if (widget.onNavigate == null) return;
    ComposePrefill.instance.pendingDraft = EmailDraft(
      id: const Uuid().v4(),
      subject: archived?.subject ?? entry.subject,
      body: archived?.body ?? '',
      savedAt: DateTime.now(),
      deltaJson: archived?.deltaJson,
    );
    if (archived == null) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('Le texte de cet envoi n\'a pas été conservé (envoi antérieur à cette version) : seul l\'objet est repris.'),
      ));
    }
    widget.onNavigate!.call(3);
  }

  Future<void> _contextMenu(Offset position, SentEmailLog entry) async {
    final box = Overlay.of(context).context.findRenderObject() as RenderBox;
    final choice = await showMenu<String>(
      context: context,
      position: RelativeRect.fromRect(position & const Size(1, 1), Offset.zero & box.size),
      items: [
        const PopupMenuItem(value: 'to', child: Text('Copier l\'adresse du destinataire')),
        const PopupMenuItem(value: 'reuse', child: Text('Réutiliser ce message')),
        const PopupMenuItem(value: 'subject', child: Text('Copier l\'objet')),
        if (entry.errorMessage != null && entry.errorMessage!.isNotEmpty)
          const PopupMenuItem(value: 'error', child: Text('Copier le message d\'erreur')),
      ],
    );
    if (!mounted || choice == null) return;
    if (choice == 'reuse') {
      _reuse(entry);
      return;
    }
    final text = choice == 'to' ? entry.to : (choice == 'subject' ? entry.subject : (entry.errorMessage ?? ''));
    await Clipboard.setData(ClipboardData(text: text));
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Copié dans le presse-papiers.')));
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading && _error != null) return LoadErrorView(message: _error!, onRetry: _load);
    if (_loading) return const SkeletonListLoader();

    final allSelected = _entries.isNotEmpty && _selectedIds.length == _entries.length;
    final title = widget.onlySuccess ? 'E-mails envoyés' : 'E-mails non envoyés / échecs';

    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ScreenHeader(
            title: '$title (${_entries.length})',
            actions: [
              TextButton.icon(
                onPressed: _entries.isEmpty ? null : _exportHistory,
                icon: const Icon(Icons.download),
                label: const Text('Exporter CSV'),
              ),
              TextButton.icon(
                onPressed: _entries.isEmpty ? null : _exportHistoryExcel,
                icon: const Icon(Icons.table_chart_outlined),
                label: const Text('Exporter Excel'),
              ),
              TextButton.icon(
                onPressed: _clearAll,
                icon: const Icon(Icons.delete_sweep_outlined),
                label: const Text('Tout effacer'),
              ),
              IconButton(icon: const Icon(Icons.refresh), tooltip: 'Actualiser', onPressed: _load),
            ],
          ),
          const SizedBox(height: 10),
          TextField(
            decoration: const InputDecoration(
              isDense: true,
              prefixIcon: Icon(Icons.search),
              hintText: 'Rechercher (destinataire, objet, texte du message)',
              border: OutlineInputBorder(),
            ),
            onChanged: (v) => setState(() => _query = v),
          ),
          if (_accountOptions.length > 1) ...[
            const SizedBox(height: 10),
            DropdownButtonFormField<String?>(
              initialValue: _accountFilter,
              decoration: const InputDecoration(labelText: 'Filtrer par compte expéditeur', isDense: true, border: OutlineInputBorder()),
              items: [
                const DropdownMenuItem<String?>(value: null, child: Text('Tous les comptes')),
                ..._accountOptions.map((a) => DropdownMenuItem<String?>(value: a, child: Text(a))),
              ],
              onChanged: (value) => setState(() => _accountFilter = value),
            ),
          ],
          if (_entries.isNotEmpty) ...[
            const SizedBox(height: 8),
            Row(
              children: [
                Checkbox(value: allSelected, onChanged: _toggleSelectAll),
                const Text('Tout sélectionner'),
                const SizedBox(width: 16),
                if (_selectedIds.isNotEmpty) Text('${_selectedIds.length} sélectionné(s)'),
                const Spacer(),
                SortMenuButton(
                  currentField: _sortField,
                  ascending: _sortAscending,
                  options: const {'date': 'Date', 'to': 'Destinataire', 'subject': 'Objet'},
                  onSelected: _setSort,
                ),
                const SizedBox(width: 12),
                TextButton.icon(
                  onPressed: _selectedIds.isEmpty ? null : _deleteSelection,
                  icon: const Icon(Icons.delete_outline),
                  label: const Text('Supprimer la sélection'),
                  style: TextButton.styleFrom(foregroundColor: _selectedIds.isEmpty ? null : Colors.red),
                ),
              ],
            ),
          ],
          const SizedBox(height: 8),
          Expanded(
            child: _entries.isEmpty
                ? EmptyState(
                    icon: widget.onlySuccess ? Icons.history : Icons.error_outline,
                    title: widget.onlySuccess ? 'Aucun envoi pour le moment' : 'Aucun échec pour le moment',
                    subtitle: widget.onlySuccess
                        ? 'Vos e-mails envoyés avec succès apparaîtront ici.'
                        : 'Les envois échoués ou non aboutis apparaîtront ici.',
                  )
                : Builder(
                    builder: (context) {
                      final sorted = _sortedEntries;
                      return ListView.builder(
                        itemCount: sorted.length,
                        itemBuilder: (context, index) {
                          final entry = sorted[index];
                          final selected = _selectedIds.contains(entry.id);
                          if (MediaQuery.of(context).size.width >= 820) return _wideRow(entry, selected, index);
                          return Card(
                            child: ListTile(
                              leading: Checkbox(
                                value: selected,
                            onChanged: (checked) => setState(() {
                              if (checked == true) {
                                _selectedIds.add(entry.id);
                              } else {
                                _selectedIds.remove(entry.id);
                              }
                            }),
                          ),
                          onLongPress: () => _contextMenu(Offset(MediaQuery.of(context).size.width / 2, 220), entry),
                          title: Text(entry.subject.isEmpty ? '(sans objet)' : entry.subject),
                          subtitle: Text(
                              '${entry.to} — ${entry.sentAt.day}/${entry.sentAt.month}/${entry.sentAt.year} '
                              '${entry.sentAt.hour.toString().padLeft(2, '0')}:${entry.sentAt.minute.toString().padLeft(2, '0')}'
                              '${entry.errorMessage != null ? '\n${entry.errorMessage}' : ''}'),
                          isThreeLine: entry.errorMessage != null,
                          trailing: Icon(
                            entry.success ? Icons.check_circle : Icons.error,
                            color: entry.success ? Colors.green : Colors.red,
                          ),
                        ),
                          );
                        },
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
