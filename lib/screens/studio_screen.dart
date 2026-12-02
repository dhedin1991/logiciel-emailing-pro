import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import '../models/contact.dart';
import '../models/contact_list.dart';
import '../models/email_account.dart';
import '../models/signature.dart';
import '../models/studio_doc.dart';
import '../services/account_storage.dart';
import '../services/biometric_service.dart';
import '../services/campaign_launcher.dart';
import '../services/campaign_recovery_service.dart' show CampaignState;
import '../services/contact_list_storage.dart';
import '../services/contact_storage.dart';
import '../services/email_dispatch_service.dart';
import '../services/message_archive.dart';
import '../services/mime_utils.dart';
import '../services/send_settings.dart';
import '../services/signature_renderer.dart';
import '../services/signature_storage.dart';
import '../services/studio_html.dart';
import '../services/studio_storage.dart';
import '../widgets/confirm_delete.dart';
import '../widgets/empty_state.dart';
import '../widgets/toast.dart';
import 'bulk_send_progress_panel.dart';

const _accentChoices = <int>[
  0xFF1D4ED8, 0xFF0F766E, 0xFF7C3AED, 0xFFB91C1C, 0xFFC2410C, 0xFF111827, 0xFF0369A1, 0xFF15803D,
];
const _backgroundChoices = <int>[0xFFF3F4F6, 0xFFFFFFFF, 0xFFEFF6FF, 0xFFF0FDF4, 0xFFFFF7ED, 0xFFF5F3FF];

String _newId() => DateTime.now().microsecondsSinceEpoch.toRadixString(36);

Color _c(int argb) => Color(argb);

/// Studio E-mail : éditeur visuel à blocs pour créer des courriers HTML sans connaître le HTML.
class StudioScreen extends StatefulWidget {
  const StudioScreen({super.key});

  @override
  State<StudioScreen> createState() => _StudioScreenState();
}

class _StudioScreenState extends State<StudioScreen> {
  final _storage = StudioStorage();
  List<StudioDoc> _docs = [];
  bool _loading = true;
  String? _loadError;

  StudioDoc? _doc;
  Timer? _saveTimer;
  bool _dirty = false;
  String _device = 'desktop';
  bool _showPreviewOnNarrow = false;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  @override
  void dispose() {
    _saveTimer?.cancel();
    if (_dirty && _doc != null) {
      // Dernier enregistrement en quittant l'écran.
      unawaited(_storage.upsert(_doc!));
    }
    super.dispose();
  }

  Future<void> _reload() async {
    try {
      final docs = await _storage.loadAll();
      if (!mounted) return;
      setState(() {
        _docs = docs;
        _loading = false;
        _loadError = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _loadError = 'Impossible de lire vos courriers : $e';
      });
    }
  }

  void _changed() {
    _dirty = true;
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(milliseconds: 1200), _saveNow);
    setState(() {});
  }

  Future<void> _saveNow() async {
    final doc = _doc;
    if (doc == null || !_dirty) return;
    _dirty = false;
    try {
      await _storage.upsert(doc);
    } catch (e) {
      _dirty = true;
      if (mounted) showToast(context, 'Enregistrement impossible : $e', error: true);
    }
  }

  Future<void> _closeDoc() async {
    _saveTimer?.cancel();
    await _saveNow();
    if (!mounted) return;
    setState(() => _doc = null);
    await _reload();
  }

  StudioBlock _newBlock(StudioBlockType type) {
    final props = <String, String>{};
    switch (type) {
      case StudioBlockType.title:
        props['text'] = 'Votre titre';
        props['size'] = 'h1';
        break;
      case StudioBlockType.text:
        props['text'] = 'Bonjour {{nom}},\n\nÉcrivez votre message ici.';
        break;
      case StudioBlockType.callout:
        props['text'] = 'Information importante à mettre en avant.';
        break;
      case StudioBlockType.button:
        props['label'] = 'En savoir plus';
        props['url'] = 'https://';
        props['align'] = 'center';
        break;
      case StudioBlockType.image:
        props['width'] = '100';
        props['align'] = 'center';
        break;
      case StudioBlockType.spacer:
        props['height'] = '24';
        break;
      case StudioBlockType.divider:
        break;
    }
    return StudioBlock(id: _newId(), type: type, props: props);
  }

  Future<void> _createDoc(String starter) async {
    final doc = StudioDoc(id: _newId(), name: 'Nouveau courrier');
    if (starter == 'text') {
      doc.name = 'Courrier texte';
      doc.blocks = [_newBlock(StudioBlockType.text)];
    } else if (starter == 'announce') {
      doc.name = 'Annonce';
      doc.blocks = [
        _newBlock(StudioBlockType.title),
        _newBlock(StudioBlockType.text),
        _newBlock(StudioBlockType.button),
      ];
    }
    await _storage.upsert(doc);
    if (!mounted) return;
    setState(() {
      _doc = doc;
      _dirty = false;
      _showPreviewOnNarrow = false;
    });
  }

  Future<void> _duplicate(StudioDoc d) async {
    final copy = d.deepCopy(newId: _newId(), newName: '${d.name} (copie)');
    await _storage.upsert(copy);
    await _reload();
  }

  Future<void> _delete(StudioDoc d) async {
    if (!await confirmDelete(context, 'le courrier « ${d.name} »')) return;
    await _storage.remove(d.id);
    await _reload();
  }

  // ------------------------------------------------------------------ images

  Future<void> _pickImage(StudioBlock block) async {
    final doc = _doc!;
    try {
      final res = await FilePicker.platform.pickFiles(type: FileType.image, withData: true);
      final file = res?.files.firstOrNull;
      if (file == null) return;
      final bytes = file.bytes;
      if (bytes == null) {
        if (mounted) showToast(context, 'Impossible de lire cette image.', error: true);
        return;
      }
      final ext = (file.extension ?? '').toLowerCase();
      var mime = ext == 'jpg' || ext == 'jpeg'
          ? 'image/jpeg'
          : ext == 'gif'
              ? 'image/gif'
              : 'image/png';
      var data = bytes;
      var name = file.name;

      // Image lourde : on la réduit (1000 px de large au plus) pour garder un e-mail léger.
      if (bytes.length > 350 * 1024) {
        final small = await _shrink(bytes);
        if (small == null) {
          if (mounted) showToast(context, 'Cette image n\'a pas pu être réduite. Choisissez-en une plus légère.', error: true);
          return;
        }
        data = small;
        mime = 'image/png';
        name = '${name.replaceAll(RegExp(r'\.[^.]+$'), '')}.png';
      }
      if (data.length > 1200 * 1024) {
        if (mounted) {
          showToast(context, 'Image trop lourde (${(data.length / 1048576).toStringAsFixed(1)} Mo après réduction). '
              'Choisissez une image plus simple ou plus petite.', error: true);
        }
        return;
      }

      final img = StudioImage(id: _newId(), name: name, mime: mime, b64: base64.encode(data));
      final old = block.props['imageId'];
      doc.images[img.id] = img;
      block.props['imageId'] = img.id;
      if (old != null) doc.images.remove(old);
      _changed();
    } catch (e) {
      if (mounted) showToast(context, 'Image non ajoutée : $e', error: true);
    }
  }

  Future<Uint8List?> _shrink(Uint8List bytes) async {
    try {
      final probe = await ui.instantiateImageCodec(bytes);
      final frame = await probe.getNextFrame();
      final width = frame.image.width;
      frame.image.dispose();
      probe.dispose();
      final codec = width > 1000 ? await ui.instantiateImageCodec(bytes, targetWidth: 1000) : await ui.instantiateImageCodec(bytes);
      final f = await codec.getNextFrame();
      final data = await f.image.toByteData(format: ui.ImageByteFormat.png);
      f.image.dispose();
      codec.dispose();
      return data?.buffer.asUint8List();
    } catch (_) {
      return null;
    }
  }

  // ------------------------------------------------------------------ envoi

  Future<void> _openSend() async {
    final doc = _doc!;
    await _saveNow();
    if (!mounted) return;
    await showDialog<void>(context: context, builder: (_) => _StudioSendDialog(doc: doc));
  }

  void _showHtml() {
    final r = renderStudio(_doc!);
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Code HTML du message'),
        content: SizedBox(
          width: 640,
          height: 420,
          child: SingleChildScrollView(child: SelectableText(r.html, style: const TextStyle(fontFamily: 'monospace', fontSize: 12))),
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Fermer'))],
      ),
    );
  }

  // ------------------------------------------------------------------ build

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_loadError != null) {
      return Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(_loadError!)));
    }
    if (_doc == null) return _buildList(context);
    return _buildEditor(context, _doc!);
  }

  Widget _buildList(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text('Mes courriers', style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(width: 8),
              FilledButton.icon(
                onPressed: () => _createDoc('announce'),
                icon: const Icon(Icons.add),
                label: const Text('Nouveau courrier'),
              ),
              OutlinedButton.icon(
                onPressed: () => _createDoc('text'),
                icon: const Icon(Icons.notes),
                label: const Text('Courrier 100 % texte'),
              ),
              TextButton(onPressed: () => _createDoc('empty'), child: const Text('Page vide')),
            ],
          ),
          const SizedBox(height: 12),
          Expanded(
            child: _docs.isEmpty
                ? const EmptyState(
                    icon: Icons.auto_awesome_mosaic_outlined,
                    title: 'Aucun courrier pour l\'instant',
                    subtitle: 'Créez un courrier avec des blocs (titre, texte, image, bouton…). Aucune image n\'est obligatoire.',
                  )
                : ListView.separated(
                    itemCount: _docs.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 8),
                    itemBuilder: (context, i) {
                      final d = _docs[i];
                      final date = d.savedAt.toLocal();
                      return Card(
                        child: ListTile(
                          leading: CircleAvatar(
                            backgroundColor: _c(d.accentColor).withValues(alpha: 0.15),
                            child: Icon(Icons.mail_outline, color: _c(d.accentColor)),
                          ),
                          title: Text(d.name),
                          subtitle: Text(
                            '${d.subject.isEmpty ? 'Sans objet' : d.subject} · ${d.blocks.length} bloc(s) · '
                            '${date.day.toString().padLeft(2, '0')}/${date.month.toString().padLeft(2, '0')}/${date.year}',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                          onTap: () => setState(() {
                            _doc = d;
                            _dirty = false;
                            _showPreviewOnNarrow = false;
                          }),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              IconButton(tooltip: 'Dupliquer', icon: const Icon(Icons.copy_outlined), onPressed: () => _duplicate(d)),
                              IconButton(
                                tooltip: 'Supprimer',
                                icon: Icon(Icons.delete_outline, color: scheme.error),
                                onPressed: () => _delete(d),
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

  Widget _buildEditor(BuildContext context, StudioDoc doc) {
    final width = MediaQuery.of(context).size.width;
    final wide = width >= 1000;
    final render = renderStudio(doc);

    final header = Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          IconButton(tooltip: 'Mes courriers', icon: const Icon(Icons.arrow_back), onPressed: _closeDoc),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 260),
            child: TextFormField(
              key: ValueKey('name-${doc.id}'),
              initialValue: doc.name,
              decoration: const InputDecoration(labelText: 'Nom du courrier', isDense: true, border: OutlineInputBorder()),
              onChanged: (v) {
                doc.name = v;
                _changed();
              },
            ),
          ),
          if (!wide)
            SegmentedButton<bool>(
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(value: false, icon: Icon(Icons.edit_outlined), label: Text('Édition')),
                ButtonSegment(value: true, icon: Icon(Icons.visibility_outlined), label: Text('Aperçu')),
              ],
              selected: {_showPreviewOnNarrow},
              onSelectionChanged: (s) => setState(() => _showPreviewOnNarrow = s.first),
            ),
          OutlinedButton.icon(onPressed: _showHtml, icon: const Icon(Icons.code), label: const Text('Code HTML')),
          FilledButton.icon(onPressed: _openSend, icon: const Icon(Icons.send), label: const Text('Envoyer…')),
        ],
      ),
    );

    final editor = _buildEditPane(context, doc, render);
    final preview = _buildPreviewPane(context, doc);

    return Column(
      children: [
        header,
        const Divider(height: 1),
        Expanded(
          child: wide
              ? Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(flex: 5, child: editor),
                    const VerticalDivider(width: 1),
                    Expanded(flex: 4, child: preview),
                  ],
                )
              : (_showPreviewOnNarrow ? preview : editor),
        ),
      ],
    );
  }

  Widget _swatches(List<int> choices, int selected, ValueChanged<int> onPick) {
    return Wrap(
      spacing: 6,
      runSpacing: 6,
      children: [
        for (final c in choices)
          InkWell(
            onTap: () => onPick(c),
            borderRadius: BorderRadius.circular(16),
            child: Container(
              width: 28,
              height: 28,
              decoration: BoxDecoration(
                color: _c(c),
                shape: BoxShape.circle,
                border: Border.all(color: c == selected ? Theme.of(context).colorScheme.primary : Colors.black26, width: c == selected ? 3 : 1),
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildEditPane(BuildContext context, StudioDoc doc, StudioRender render) {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        TextFormField(
          key: ValueKey('subject-${doc.id}'),
          initialValue: doc.subject,
          decoration: const InputDecoration(labelText: 'Objet du message', border: OutlineInputBorder()),
          onChanged: (v) {
            doc.subject = v;
            _changed();
          },
        ),
        const SizedBox(height: 10),
        TextFormField(
          key: ValueKey('pre-${doc.id}'),
          initialValue: doc.preheader,
          decoration: const InputDecoration(
            labelText: 'Texte d\'aperçu (facultatif)',
            helperText: 'Affiché par la messagerie à côté de l\'objet.',
            border: OutlineInputBorder(),
          ),
          onChanged: (v) {
            doc.preheader = v;
            _changed();
          },
        ),
        const SizedBox(height: 14),
        Wrap(
          spacing: 20,
          runSpacing: 12,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text('Couleur principale', style: TextStyle(fontSize: 12)),
                const SizedBox(height: 4),
                _swatches(_accentChoices, doc.accentColor, (c) {
                  doc.accentColor = c;
                  _changed();
                }),
              ],
            ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text('Fond autour du message', style: TextStyle(fontSize: 12)),
                const SizedBox(height: 4),
                _swatches(_backgroundChoices, doc.backgroundColor, (c) {
                  doc.backgroundColor = c;
                  _changed();
                }),
              ],
            ),
            DropdownButton<String>(
              value: doc.fontKey,
              items: [for (final k in studioFonts.keys) DropdownMenuItem(value: k, child: Text('Police : $k'))],
              onChanged: (v) {
                if (v == null) return;
                doc.fontKey = v;
                _changed();
              },
            ),
          ],
        ),
        const SizedBox(height: 14),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final t in StudioBlockType.values)
              ActionChip(
                avatar: const Icon(Icons.add, size: 16),
                label: Text(studioBlockLabel(t)),
                onPressed: () {
                  doc.blocks.add(_newBlock(t));
                  _changed();
                },
              ),
          ],
        ),
        const SizedBox(height: 12),
        if (doc.blocks.isEmpty)
          const Padding(
            padding: EdgeInsets.all(24),
            child: Text('Ajoutez un premier bloc avec les boutons ci-dessus.', textAlign: TextAlign.center),
          ),
        for (var i = 0; i < doc.blocks.length; i++) _blockCard(context, doc, i),
        const SizedBox(height: 12),
        if (render.issues.isNotEmpty) _issuesCard(render),
      ],
    );
  }

  Widget _issuesCard(StudioRender render) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      color: scheme.surfaceContainerHighest,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Contrôle qualité', style: TextStyle(fontWeight: FontWeight.bold)),
            const SizedBox(height: 6),
            for (final i in render.issues)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(i.blocking ? Icons.error_outline : Icons.warning_amber_outlined,
                        size: 18, color: i.blocking ? scheme.error : Colors.orange.shade800),
                    const SizedBox(width: 8),
                    Expanded(child: Text(i.message)),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  void _move(StudioDoc doc, int from, int to) {
    if (to < 0 || to >= doc.blocks.length) return;
    final b = doc.blocks.removeAt(from);
    doc.blocks.insert(to, b);
    _changed();
  }

  Widget _blockCard(BuildContext context, StudioDoc doc, int index) {
    final b = doc.blocks[index];
    return Card(
      key: ValueKey('card-${b.id}'),
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 6, 6, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(child: Text('${index + 1}. ${studioBlockLabel(b.type)}', style: const TextStyle(fontWeight: FontWeight.bold))),
                IconButton(
                    tooltip: 'Monter',
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(Icons.arrow_upward, size: 20),
                    onPressed: index == 0 ? null : () => _move(doc, index, index - 1)),
                IconButton(
                    tooltip: 'Descendre',
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(Icons.arrow_downward, size: 20),
                    onPressed: index == doc.blocks.length - 1 ? null : () => _move(doc, index, index + 1)),
                IconButton(
                  tooltip: 'Dupliquer le bloc',
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(Icons.copy_outlined, size: 20),
                  onPressed: () {
                    final c = StudioBlock(id: _newId(), type: b.type, props: Map.of(b.props));
                    doc.blocks.insert(index + 1, c);
                    _changed();
                  },
                ),
                IconButton(
                  tooltip: 'Supprimer le bloc',
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(Icons.close, size: 20),
                  onPressed: () {
                    final imgId = b.props['imageId'];
                    doc.blocks.removeAt(index);
                    if (imgId != null && !doc.blocks.any((x) => x.props['imageId'] == imgId)) doc.images.remove(imgId);
                    _changed();
                  },
                ),
              ],
            ),
            ..._blockFields(context, doc, b),
          ],
        ),
      ),
    );
  }

  Widget _textField(StudioBlock b, String prop, String label, {int lines = 1}) {
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: TextFormField(
        key: ValueKey('${b.id}-$prop'),
        initialValue: b.get(prop),
        minLines: lines,
        maxLines: lines == 1 ? 1 : lines + 8,
        decoration: InputDecoration(labelText: label, isDense: true, border: const OutlineInputBorder()),
        onChanged: (v) {
          b.props[prop] = v;
          _changed();
        },
      ),
    );
  }

  Widget _alignPicker(StudioBlock b, {String fallback = 'left'}) {
    final cur = b.get('align', fallback);
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: SegmentedButton<String>(
        showSelectedIcon: false,
        segments: const [
          ButtonSegment(value: 'left', icon: Icon(Icons.format_align_left, size: 18)),
          ButtonSegment(value: 'center', icon: Icon(Icons.format_align_center, size: 18)),
          ButtonSegment(value: 'right', icon: Icon(Icons.format_align_right, size: 18)),
        ],
        selected: {cur},
        onSelectionChanged: (s) {
          b.props['align'] = s.first;
          _changed();
        },
      ),
    );
  }

  List<Widget> _blockFields(BuildContext context, StudioDoc doc, StudioBlock b) {
    switch (b.type) {
      case StudioBlockType.title:
        return [
          _textField(b, 'text', 'Titre', lines: 1),
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Wrap(spacing: 12, crossAxisAlignment: WrapCrossAlignment.center, children: [
              SegmentedButton<String>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(value: 'h1', label: Text('Grand')),
                  ButtonSegment(value: 'h2', label: Text('Moyen')),
                ],
                selected: {b.get('size', 'h1')},
                onSelectionChanged: (s) {
                  b.props['size'] = s.first;
                  _changed();
                },
              ),
              _alignPicker(b),
            ]),
          ),
        ];
      case StudioBlockType.text:
        return [_textField(b, 'text', 'Texte (utilisez {{nom}}, {{email}}, {{entreprise}} pour personnaliser)', lines: 5), _alignPicker(b)];
      case StudioBlockType.callout:
        return [_textField(b, 'text', 'Texte de l\'encadré', lines: 3)];
      case StudioBlockType.button:
        return [
          _textField(b, 'label', 'Texte du bouton'),
          _textField(b, 'url', 'Lien (https://… ou mailto:…)'),
          _alignPicker(b, fallback: 'center'),
        ];
      case StudioBlockType.image:
        final img = doc.images[b.get('imageId')];
        return [
          const SizedBox(height: 6),
          Row(
            children: [
              if (img != null)
                ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: Image.memory(base64.decode(img.b64), width: 120, height: 80, fit: BoxFit.cover),
                ),
              if (img != null) const SizedBox(width: 12),
              Expanded(
                child: Wrap(spacing: 8, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
                  OutlinedButton.icon(
                    onPressed: () => _pickImage(b),
                    icon: const Icon(Icons.image_outlined),
                    label: Text(img == null ? 'Choisir une image' : 'Changer'),
                  ),
                  if (img != null) Text('${(img.approxBytes / 1024).round()} Ko', style: const TextStyle(fontSize: 12)),
                ]),
              ),
            ],
          ),
          _textField(b, 'alt', 'Description de l\'image (accessibilité)'),
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Wrap(spacing: 12, crossAxisAlignment: WrapCrossAlignment.center, children: [
              SegmentedButton<String>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(value: '100', label: Text('100 %')),
                  ButtonSegment(value: '75', label: Text('75 %')),
                  ButtonSegment(value: '50', label: Text('50 %')),
                ],
                selected: {b.get('width', '100')},
                onSelectionChanged: (s) {
                  b.props['width'] = s.first;
                  _changed();
                },
              ),
              _alignPicker(b, fallback: 'center'),
            ]),
          ),
        ];
      case StudioBlockType.divider:
        return [const Padding(padding: EdgeInsets.only(top: 4), child: Text('Un trait fin entre deux parties.'))];
      case StudioBlockType.spacer:
        final h = (int.tryParse(b.get('height', '24')) ?? 24).clamp(4, 120);
        return [
          Slider(
            min: 4,
            max: 120,
            divisions: 29,
            value: h.toDouble(),
            label: '$h px',
            onChanged: (v) {
              b.props['height'] = '${v.round()}';
              _changed();
            },
          ),
        ];
    }
  }

  // ------------------------------------------------------------------ aperçu

  Widget _buildPreviewPane(BuildContext context, StudioDoc doc) {
    final w = _device == 'phone' ? 360.0 : (_device == 'tablet' ? 520.0 : 640.0);
    return Container(
      color: _c(doc.backgroundColor),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(10),
            child: SegmentedButton<String>(
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(value: 'desktop', icon: Icon(Icons.desktop_windows_outlined, size: 18), label: Text('Ordinateur')),
                ButtonSegment(value: 'tablet', icon: Icon(Icons.tablet_outlined, size: 18), label: Text('Tablette')),
                ButtonSegment(value: 'phone', icon: Icon(Icons.smartphone_outlined, size: 18), label: Text('Téléphone')),
              ],
              selected: {_device},
              onSelectionChanged: (s) => setState(() => _device = s.first),
            ),
          ),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 24),
              child: Center(
                child: ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: w),
                  child: Container(
                    padding: const EdgeInsets.fromLTRB(24, 22, 24, 22),
                    decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(8)),
                    child: DefaultTextStyle(
                      style: const TextStyle(color: Color(0xFF1F2937), fontSize: 16, height: 1.5),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (doc.blocks.isEmpty)
                            const Padding(padding: EdgeInsets.all(20), child: Text('Le courrier est vide.', textAlign: TextAlign.center)),
                          for (final b in doc.blocks) _previewBlock(doc, b),
                          const SizedBox(height: 12),
                          const Text('— Votre signature s\'ajoute ici si vous en choisissez une à l\'envoi —',
                              textAlign: TextAlign.center, style: TextStyle(fontSize: 11, color: Colors.black38)),
                          const SizedBox(height: 8),
                          const Text('Aperçu indicatif : le rendu exact dépend de la messagerie du destinataire. '
                              'Utilisez « Envoyer… » > test pour le voir pour de vrai.',
                              textAlign: TextAlign.center, style: TextStyle(fontSize: 11, color: Colors.black38)),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  TextAlign _ta(String v) => v == 'center' ? TextAlign.center : (v == 'right' ? TextAlign.right : TextAlign.left);

  Alignment _al(String v) => v == 'center' ? Alignment.center : (v == 'right' ? Alignment.centerRight : Alignment.centerLeft);

  Widget _previewBlock(StudioDoc doc, StudioBlock b) {
    final accent = _c(doc.accentColor);
    switch (b.type) {
      case StudioBlockType.title:
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Text(b.get('text'),
              textAlign: _ta(b.get('align')),
              style: TextStyle(fontSize: b.get('size', 'h1') == 'h1' ? 26 : 20, fontWeight: FontWeight.bold, color: accent, height: 1.25)),
        );
      case StudioBlockType.text:
        return Padding(padding: const EdgeInsets.symmetric(vertical: 6), child: Text(b.get('text'), textAlign: _ta(b.get('align'))));
      case StudioBlockType.callout:
        return Container(
          margin: const EdgeInsets.symmetric(vertical: 10),
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
          decoration: BoxDecoration(color: const Color(0xFFF3F4F6), border: Border(left: BorderSide(color: accent, width: 4))),
          child: Text(b.get('text'), style: const TextStyle(fontSize: 15)),
        );
      case StudioBlockType.button:
        final lum = accent.computeLuminance();
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Align(
            alignment: _al(b.get('align', 'center')),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 26, vertical: 13),
              decoration: BoxDecoration(color: accent, borderRadius: BorderRadius.circular(6)),
              child: Text(b.get('label'), style: TextStyle(fontWeight: FontWeight.bold, color: lum > 0.5 ? const Color(0xFF111827) : Colors.white)),
            ),
          ),
        );
      case StudioBlockType.image:
        final img = doc.images[b.get('imageId')];
        if (img == null) {
          return Container(
            margin: const EdgeInsets.symmetric(vertical: 8),
            height: 90,
            alignment: Alignment.center,
            decoration: BoxDecoration(border: Border.all(color: Colors.black26), borderRadius: BorderRadius.circular(6)),
            child: const Text('Image à choisir', style: TextStyle(color: Colors.black45)),
          );
        }
        final pct = ((int.tryParse(b.get('width', '100')) ?? 100).clamp(20, 100)) / 100.0;
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Align(
            alignment: _al(b.get('align', 'center')),
            child: FractionallySizedBox(widthFactor: pct, child: Image.memory(base64.decode(img.b64), fit: BoxFit.fitWidth)),
          ),
        );
      case StudioBlockType.divider:
        return const Padding(padding: EdgeInsets.symmetric(vertical: 14), child: Divider(height: 1));
      case StudioBlockType.spacer:
        return SizedBox(height: ((int.tryParse(b.get('height', '24')) ?? 24).clamp(4, 120)).toDouble());
    }
  }
}

// ====================================================================== envoi

class _StudioSendDialog extends StatefulWidget {
  final StudioDoc doc;
  const _StudioSendDialog({required this.doc});

  @override
  State<_StudioSendDialog> createState() => _StudioSendDialogState();
}

class _StudioSendDialogState extends State<_StudioSendDialog> {
  List<EmailAccount> _accounts = [];
  List<Signature> _signatures = [];
  List<Contact> _contacts = [];
  List<ContactList> _lists = [];
  bool _loading = true;
  String? _loadError;

  EmailAccount? _account;
  Signature? _signature;
  String _mode = 'test'; // test | single | bulk
  String? _listId; // null = tous les contacts
  final _toController = TextEditingController();
  final _nameController = TextEditingController();

  bool _busy = false;
  String? _message;
  bool _messageIsError = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _toController.dispose();
    _nameController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final accounts = await AccountStorage().loadAccounts();
      final signatures = await SignatureStorage().loadSignatures();
      final contacts = await ContactStorage().loadContacts();
      final lists = await ContactListStorage().loadAll();
      if (!mounted) return;
      setState(() {
        _accounts = accounts;
        _signatures = signatures;
        _contacts = contacts;
        _lists = lists;
        _account = accounts.firstOrNull;
        _signature = _defaultSignatureFor(_account);
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _loadError = 'Chargement impossible : $e';
      });
    }
  }

  Signature? _defaultSignatureFor(EmailAccount? a) {
    final id = a?.defaultSignatureId;
    if (id == null) return null;
    return _signatures.where((s) => s.id == id).firstOrNull;
  }

  bool _isUnsubscribed(Contact c) => c.status == 'Ne plus contacter' || c.tags.contains('Ne plus contacter');

  List<Contact> get _recipients {
    final base = _listId == null
        ? _contacts
        : () {
            final list = _lists.where((l) => l.id == _listId).firstOrNull;
            final ids = list == null ? <String>{} : list.contactIds.toSet();
            return _contacts.where((c) => ids.contains(c.id)).toList();
          }();
    final seen = <String>{};
    return base.where((c) => !_isUnsubscribed(c) && MimeUtils.isValidAddress(c.email) && seen.add(c.email.toLowerCase())).toList();
  }

  void _say(String m, {bool error = false}) {
    if (!mounted) return;
    setState(() {
      _message = m;
      _messageIsError = error;
    });
  }

  String _personalizeText(String t, {required String name, required String email, required String company}) =>
      t.replaceAll('{{nom}}', name).replaceAll('{{email}}', email).replaceAll('{{entreprise}}', company);

  String _personalizeHtml(String t, {required String name, required String email, required String company}) => t
      .replaceAll('{{nom}}', escapeHtml(name))
      .replaceAll('{{email}}', escapeHtml(email))
      .replaceAll('{{entreprise}}', escapeHtml(company));

  List<MimeAttachment> _inline(StudioRender r) => [
        for (final m in r.inlineImages)
          MimeAttachment(name: m['name'] ?? 'image', mimeType: m['mime'] ?? 'image/png', base64Content: m['b64'] ?? '', contentId: m['cid']),
      ];

  Future<void> _send() async {
    final account = _account;
    if (account == null) {
      _say('Choisissez d\'abord un compte expéditeur (Paramètres > Comptes).', error: true);
      return;
    }
    final render = renderStudio(widget.doc);
    final blocking = render.issues.where((i) => i.blocking).toList();
    if (blocking.isNotEmpty) {
      _say('Envoi impossible : ${blocking.map((i) => i.message).join(' ')}', error: true);
      return;
    }
    if (_mode == 'test') return _sendTest(account, render);
    if (_mode == 'single') return _sendSingle(account, render);
    return _sendBulk(account, render);
  }

  Future<void> _sendTest(EmailAccount account, StudioRender render) async {
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      const name = 'Nom Exemple';
      const company = 'Société Exemple';
      final composed = composeBody(
        _personalizeText(render.text, name: name, email: account.email, company: company),
        _signature,
        bodyHtml: _personalizeHtml(render.html, name: name, email: account.email, company: company),
      );
      await EmailDispatchService().sendEmail(
        account: account,
        to: account.email,
        subject: '[TEST] ${_personalizeText(widget.doc.subject.trim(), name: name, email: account.email, company: company)}',
        body: composed.text,
        htmlBody: composed.html,
        inlineImages: _inline(render),
        isTest: true,
      );
      _say('Test envoyé à ${account.email} : vérifiez votre boîte de réception (et les indésirables).');
    } catch (e) {
      _say('Échec du test : $e', error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _sendSingle(EmailAccount account, StudioRender render) async {
    final to = _toController.text.trim();
    if (!MimeUtils.isValidAddress(to)) {
      _say('Adresse du destinataire invalide.', error: true);
      return;
    }
    final name = _nameController.text.trim();
    final subject = _personalizeText(widget.doc.subject.trim(), name: name, email: to, company: '');
    final body = _personalizeText(render.text, name: name, email: to, company: '');
    final html = _personalizeHtml(render.html, name: name, email: to, company: '');
    final leftover = RegExp(r'\{\{[^}]+\}\}').firstMatch('$subject $body');
    if (leftover != null) {
      _say('Le message contient encore ${leftover.group(0)} : remplacez-le ou utilisez un envoi à des contacts.', error: true);
      return;
    }
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      final composed = composeBody(body, _signature, bodyHtml: html);
      final archiveId = await MessageArchive().add(subject: subject, body: render.text, accountEmail: account.email, recipientCount: 1);
      await EmailDispatchService().sendEmail(
        account: account,
        to: to,
        subject: subject,
        body: composed.text,
        htmlBody: composed.html,
        inlineImages: _inline(render),
        messageId: archiveId,
      );
      _say('E-mail envoyé à $to.');
    } catch (e) {
      _say('Échec de l\'envoi : $e', error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _sendBulk(EmailAccount account, StudioRender render) async {
    final recipients = _recipients;
    if (recipients.isEmpty) {
      _say('Aucun destinataire valide (les contacts « Ne plus contacter » et les adresses invalides sont exclus).', error: true);
      return;
    }
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Confirmer l\'envoi'),
        content: Text('Envoyer « ${widget.doc.subject.trim()} » à ${recipients.length} destinataire(s) depuis ${account.email} ?\n\n'
            'Les envois partent un par un. Une même adresse ne reçoit jamais deux fois le même message dans la journée.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Annuler')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Envoyer')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    if (!await BiometricService().guard(BiometricScope.bulkSend, reason: 'Confirmez l\'envoi en masse avec votre empreinte')) {
      _say('Envoi annulé : l\'empreinte n\'a pas été validée.', error: true);
      return;
    }
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      final cfg = SendSettings.instance;
      final state = CampaignState(
        accountEmail: account.email,
        subjectTemplate: widget.doc.subject.trim(),
        bodyTemplate: render.text,
        htmlBodyTemplate: render.html,
        inlineImages: render.inlineImages,
        signatureId: _signature?.id,
        attachmentPaths: const [],
        minDelayMs: cfg.minDelayMs,
        maxDelayMs: cfg.maxDelayMs < cfg.minDelayMs ? cfg.minDelayMs : cfg.maxDelayMs,
        maxRetries: cfg.maxRetries,
        maxPerHour: cfg.maxPerHour,
        totalCount: recipients.length,
        remainingContactIds: recipients.map((c) => c.id).toList(),
        startedAt: DateTime.now(),
      );
      // Même mécanisme que la page Rédaction : file séquentielle, reprise possible, anti-doublon actif.
      final queue = await launchCampaign(state);
      if (!mounted) return;
      final navigator = Navigator.of(context);
      navigator.pop();
      await showDialog<void>(
        context: navigator.context,
        builder: (_) => BulkSendProgressPanel(queue: queue),
      );
    } catch (e) {
      _say('Envoi non lancé : $e', error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final render = renderStudio(widget.doc);
    return AlertDialog(
      title: const Text('Envoyer ce courrier'),
      content: SizedBox(
        width: 480,
        child: _loading
            ? const SizedBox(height: 80, child: Center(child: CircularProgressIndicator()))
            : _loadError != null
                ? Text(_loadError!)
                : SingleChildScrollView(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (_accounts.isEmpty)
                          const Text('Aucun compte d\'envoi : ajoutez-en un dans Paramètres > Comptes.')
                        else
                          DropdownButtonFormField<EmailAccount>(
                            initialValue: _account,
                            isExpanded: true,
                            decoration: const InputDecoration(labelText: 'Compte expéditeur', border: OutlineInputBorder(), isDense: true),
                            items: [for (final a in _accounts) DropdownMenuItem(value: a, child: Text(a.email, overflow: TextOverflow.ellipsis))],
                            onChanged: (a) => setState(() {
                              _account = a;
                              _signature = _defaultSignatureFor(a) ?? _signature;
                            }),
                          ),
                        const SizedBox(height: 10),
                        DropdownButtonFormField<Signature?>(
                          key: ValueKey('sig-${_signature?.id}'),
                          initialValue: _signature,
                          isExpanded: true,
                          decoration: const InputDecoration(labelText: 'Signature', border: OutlineInputBorder(), isDense: true),
                          items: [
                            const DropdownMenuItem<Signature?>(value: null, child: Text('Aucune signature')),
                            for (final s in _signatures) DropdownMenuItem<Signature?>(value: s, child: Text(s.name, overflow: TextOverflow.ellipsis)),
                          ],
                          onChanged: (s) => setState(() => _signature = s),
                        ),
                        const SizedBox(height: 12),
                        SegmentedButton<String>(
                          showSelectedIcon: false,
                          segments: const [
                            ButtonSegment(value: 'test', label: Text('Test')),
                            ButtonSegment(value: 'single', label: Text('Un destinataire')),
                            ButtonSegment(value: 'bulk', label: Text('Contacts')),
                          ],
                          selected: {_mode},
                          onSelectionChanged: (s) => setState(() {
                            _mode = s.first;
                            _message = null;
                          }),
                        ),
                        const SizedBox(height: 12),
                        if (_mode == 'test')
                          Text('Le message complet est envoyé à ${_account?.email ?? 'votre compte'}, avec [TEST] devant l\'objet : '
                              'vous le voyez comme le recevra un destinataire.'),
                        if (_mode == 'single') ...[
                          TextField(
                            controller: _toController,
                            keyboardType: TextInputType.emailAddress,
                            decoration: const InputDecoration(labelText: 'Adresse du destinataire', border: OutlineInputBorder(), isDense: true),
                          ),
                          const SizedBox(height: 8),
                          TextField(
                            controller: _nameController,
                            decoration: const InputDecoration(labelText: 'Nom (pour {{nom}}, facultatif)', border: OutlineInputBorder(), isDense: true),
                          ),
                        ],
                        if (_mode == 'bulk') ...[
                          DropdownButtonFormField<String?>(
                            initialValue: _listId,
                            isExpanded: true,
                            decoration: const InputDecoration(labelText: 'Destinataires', border: OutlineInputBorder(), isDense: true),
                            items: [
                              const DropdownMenuItem<String?>(value: null, child: Text('Tous mes contacts')),
                              for (final l in _lists) DropdownMenuItem<String?>(value: l.id, child: Text(l.name, overflow: TextOverflow.ellipsis)),
                            ],
                            onChanged: (v) => setState(() => _listId = v),
                          ),
                          const SizedBox(height: 8),
                          Text('${_recipients.length} destinataire(s) valide(s). Les contacts « Ne plus contacter » sont exclus.'),
                        ],
                        if (render.issues.isNotEmpty) ...[
                          const SizedBox(height: 12),
                          for (final i in render.issues)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 3),
                              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                Icon(i.blocking ? Icons.error_outline : Icons.warning_amber_outlined,
                                    size: 16, color: i.blocking ? scheme.error : Colors.orange.shade800),
                                const SizedBox(width: 6),
                                Expanded(child: Text(i.message, style: const TextStyle(fontSize: 12))),
                              ]),
                            ),
                        ],
                        if (_message != null) ...[
                          const SizedBox(height: 12),
                          Text(_message!, style: TextStyle(color: _messageIsError ? scheme.error : const Color(0xFF1B7F5F), fontWeight: FontWeight.w600)),
                        ],
                      ],
                    ),
                  ),
      ),
      actions: [
        TextButton(onPressed: _busy ? null : () => Navigator.pop(context), child: const Text('Fermer')),
        FilledButton.icon(
          onPressed: (_busy || _loading || _account == null) ? null : _send,
          icon: _busy ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.send),
          label: Text(_mode == 'test' ? 'Envoyer le test' : (_mode == 'single' ? 'Envoyer' : 'Lancer la campagne')),
        ),
      ],
    );
  }
}
