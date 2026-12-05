import 'dart:async';
import 'dart:io';
import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';
import '../models/contact.dart';
import '../models/contact_list.dart';
import '../models/email_account.dart';
import '../models/signature.dart';
import '../models/studio_brand.dart';
import '../models/studio_design.dart';
import '../models/studio_doc.dart';
import '../services/account_health.dart';
import '../services/account_storage.dart';
import '../services/biometric_service.dart';
import '../services/compose_prefill.dart';
import '../services/campaign_launcher.dart';
import '../services/campaign_recovery_service.dart' show CampaignState;
import '../services/contact_list_storage.dart';
import '../services/contact_storage.dart';
import '../services/email_dispatch_service.dart';
import '../services/history_storage.dart';
import '../services/message_archive.dart';
import '../services/mime_utils.dart';
import '../services/scheduled_campaign_service.dart';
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

String _newId() => studioNewId();

Color _c(int argb) => Color(argb);

/// Studio E-mail : éditeur visuel à blocs pour créer des courriers HTML sans connaître le HTML.
class StudioScreen extends StatefulWidget {
  const StudioScreen({super.key});

  @override
  State<StudioScreen> createState() => _StudioScreenState();
}

class _StudioScreenState extends State<StudioScreen> {
  final _storage = StudioStorage();
  final _brandStorage = StudioBrandStorage();
  StudioBrand _brand = StudioBrand();
  List<StudioDoc> _docs = [];
  bool _loading = true;
  String? _loadError;

  StudioDoc? _doc;
  List<Contact> _prefillContacts = [];
  /// Position d'insertion des nouveaux blocs : null = à la fin, 0 = tout en haut, k = après le bloc k.
  int? _insertPos;
  String _starter = 'announce';
  Timer? _saveTimer;
  bool _dirty = false;
  String _device = 'desktop';
  bool _showPreviewOnNarrow = false;

  @override
  void initState() {
    super.initState();
    StudioStorage.changes.addListener(_onExternalChange);
    _reload();
  }

  /// Des courriers sont arrivés par synchronisation, restauration ou corbeille : on rafraîchit la liste
  /// (jamais pendant qu'un courrier est ouvert, pour ne rien perturber la saisie).
  void _onExternalChange() {
    if (_doc == null && mounted) _reload();
  }

  @override
  void dispose() {
    StudioStorage.changes.removeListener(_onExternalChange);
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
      final brand = await _brandStorage.load();
      if (!mounted) return;
      setState(() {
        _docs = docs;
        _brand = brand;
        _loading = false;
        _loadError = null;
      });
      final pre = ComposePrefill.instance.consumeStudioContacts();
      if (pre != null && pre.isNotEmpty) _prefillContacts = pre;
      final openId = ComposePrefill.instance.consumeStudioDocId();
      if (openId != null) {
        final d = docs.where((x) => x.id == openId).firstOrNull;
        if (d != null) setState(() => _doc = d);
      }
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
    final design = studioDesignByKey(_brand.designKey);
    if (design != null) _applyDesign(doc, design);
    if (_brand.accentColor != null) doc.accentColor = _brand.accentColor!;
    if (!_brand.isEmpty) {
      doc.brandHeader = true;
      doc.brandFooter = true;
    }
    await _storage.upsert(doc);
    if (!mounted) return;
    setState(() {
      _doc = doc;
      _dirty = false;
      _showPreviewOnNarrow = false;
    });
  }

  void _applyDesign(StudioDoc doc, StudioDesign d) {
    doc.designKey = d.key;
    doc.accentColor = d.accent;
    doc.backgroundColor = d.background;
    doc.fontKey = d.fontKey;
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

  /// Choisit un fichier image, le réduit si besoin et le renvoie prêt à être intégré (null = annulé ou refusé).
  Future<StudioImage?> _readImage({int maxKb = 1200}) async {
    try {
      final res = await FilePicker.platform.pickFiles(type: FileType.image, withData: true);
      final file = res?.files.firstOrNull;
      if (file == null) return null;
      final bytes = file.bytes;
      if (bytes == null) {
        if (mounted) showToast(context, 'Impossible de lire cette image.', error: true);
        return null;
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
          return null;
        }
        data = small;
        mime = 'image/png';
        name = '${name.replaceAll(RegExp(r'\.[^.]+$'), '')}.png';
      }
      if (data.length > maxKb * 1024) {
        if (mounted) {
          showToast(context, 'Image trop lourde (${(data.length / 1048576).toStringAsFixed(1)} Mo après réduction). '
              'Choisissez une image plus simple ou plus petite.', error: true);
        }
        return null;
      }
      return StudioImage(id: _newId(), name: name, mime: mime, b64: base64.encode(data));
    } catch (e) {
      if (mounted) showToast(context, 'Image non ajoutée : $e', error: true);
      return null;
    }
  }

  Future<void> _pickImage(StudioBlock block) async {
    final doc = _doc!;
    final img = await _readImage();
    if (img == null) return;
    final old = block.props['imageId'];
    doc.images[img.id] = img;
    block.props['imageId'] = img.id;
    if (old != null) doc.images.remove(old);
    _changed();
  }

  // ------------------------------------------------------- identité visuelle

  Future<void> _editBrand() async {
    final draft = StudioBrand(
      companyName: _brand.companyName,
      website: _brand.website,
      footerText: _brand.footerText,
      logo: _brand.logo,
      designKey: _brand.designKey,
      accentColor: _brand.accentColor,
    );
    final name = TextEditingController(text: draft.companyName);
    final site = TextEditingController(text: draft.website);
    final foot = TextEditingController(text: draft.footerText);
    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: const Text('Identité visuelle'),
          content: SizedBox(
            width: 460,
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text('Saisie une seule fois, elle sert à tous vos courriers (en-tête et pied de page).', style: TextStyle(fontSize: 12)),
                  const SizedBox(height: 12),
                  TextField(controller: name, decoration: const InputDecoration(labelText: 'Nom de l\'entreprise', border: OutlineInputBorder(), isDense: true)),
                  const SizedBox(height: 10),
                  TextField(controller: site, keyboardType: TextInputType.url, decoration: const InputDecoration(labelText: 'Site web (https://…)', border: OutlineInputBorder(), isDense: true)),
                  const SizedBox(height: 10),
                  TextField(
                    controller: foot,
                    minLines: 3,
                    maxLines: 6,
                    decoration: const InputDecoration(
                        labelText: 'Pied de page (adresse, téléphone, mentions…)', helperText: 'Une information par ligne.', border: OutlineInputBorder(), isDense: true),
                  ),
                  const SizedBox(height: 12),
                  Row(children: [
                    if (draft.logo != null)
                      Padding(
                        padding: const EdgeInsets.only(right: 12),
                        child: Container(
                          color: Colors.black12,
                          padding: const EdgeInsets.all(4),
                          child: Image.memory(base64.decode(draft.logo!.b64), height: 40),
                        ),
                      ),
                    Wrap(spacing: 8, children: [
                      OutlinedButton.icon(
                        onPressed: () async {
                          final img = await _readImage(maxKb: 300);
                          if (img != null) setD(() => draft.logo = img);
                        },
                        icon: const Icon(Icons.image_outlined),
                        label: Text(draft.logo == null ? 'Choisir un logo' : 'Changer le logo'),
                      ),
                      if (draft.logo != null) TextButton(onPressed: () => setD(() => draft.logo = null), child: const Text('Retirer')),
                    ]),
                  ]),
                  const SizedBox(height: 14),
                  DropdownButtonFormField<String?>(
                    initialValue: draft.designKey,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Design par défaut des nouveaux courriers', border: OutlineInputBorder(), isDense: true),
                    items: [
                      const DropdownMenuItem<String?>(value: null, child: Text('Aucun (réglages libres)')),
                      for (final d in studioDesigns) DropdownMenuItem<String?>(value: d.key, child: Text(d.label)),
                    ],
                    onChanged: (v) => setD(() => draft.designKey = v),
                  ),
                  const SizedBox(height: 10),
                  const Text('Couleur de marque (remplace celle du design)', style: TextStyle(fontSize: 12)),
                  const SizedBox(height: 4),
                  Wrap(spacing: 6, runSpacing: 6, children: [
                    ChoiceChip(label: const Text('Celle du design'), selected: draft.accentColor == null, onSelected: (_) => setD(() => draft.accentColor = null)),
                    for (final c in _accentChoices)
                      InkWell(
                        onTap: () => setD(() => draft.accentColor = c),
                        borderRadius: BorderRadius.circular(16),
                        child: Container(
                          width: 28,
                          height: 28,
                          decoration: BoxDecoration(
                            color: _c(c),
                            shape: BoxShape.circle,
                            border: Border.all(color: draft.accentColor == c ? Theme.of(ctx).colorScheme.primary : Colors.black26, width: draft.accentColor == c ? 3 : 1),
                          ),
                        ),
                      ),
                  ]),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Annuler')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Enregistrer')),
          ],
        ),
      ),
    );
    final result = StudioBrand(
      companyName: name.text.trim(),
      website: site.text.trim(),
      footerText: foot.text.trim(),
      logo: draft.logo,
      designKey: draft.designKey,
      accentColor: draft.accentColor,
    );
    name.dispose();
    site.dispose();
    foot.dispose();
    if (saved != true) return;
    if (result.website.isNotEmpty && !studioIsSafeUrl(result.website)) {
      if (mounted) showToast(context, 'Le site web doit commencer par https:// : l\'identité n\'a pas été enregistrée.', error: true);
      return;
    }
    try {
      await _brandStorage.save(result);
      if (!mounted) return;
      setState(() => _brand = result);
      showToast(context, 'Identité visuelle enregistrée.');
    } catch (e) {
      if (mounted) showToast(context, 'Enregistrement impossible : $e', error: true);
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

  void _showGuide() {
    Widget h(String t) => Padding(padding: const EdgeInsets.only(top: 14, bottom: 4), child: Text(t, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)));
    Widget p(String t) => Padding(padding: const EdgeInsets.only(bottom: 4), child: Text(t));
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Studio E-mail : mode d\'emploi'),
        content: SizedBox(
          width: 520,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                p('Le Studio sert à écrire un joli message (titres, images, boutons) et à l\'envoyer comme un mail normal. Tout se choisit dans des listes déroulantes.'),
                h('Pour commencer'),
                p('1. Sur la page « Mes courriers », choisissez « Je commence avec » (annonce, texte seul ou page vide).'),
                p('2. Touchez « Créer le courrier ». Votre travail s\'enregistre tout seul.'),
                h('Les 5 étapes, de haut en bas'),
                p('1. De qui, pour qui : « De » = votre adresse d\'envoi. « À » = un test à vous-même, une seule personne, tous vos contacts ou une de vos listes. La signature est facultative.'),
                p('2. Objet et pièces jointes : écrivez l\'objet. Joignez des fichiers si besoin (20 Mo au total maximum).'),
                p('3. Apparence : choisissez un design (il règle couleurs et police). Vous pouvez ensuite changer la couleur, le fond, la police et ajouter votre logo.'),
                p('4. Contenu : « Je veux ajouter » (titre, texte, image, bouton…), « À quelle place », puis « Ajouter ce bloc ». Remplissez chaque bloc. Les flèches montent ou descendent un bloc, la croix le supprime.'),
                p('5. Envoyer : lisez les remarques, puis touchez le gros bouton.'),
                h('Conseils pour que le message arrive bien'),
                p('• Faites toujours un test à vous-même d\'abord, et ouvrez-le sur votre téléphone.'),
                p('• Gardez du vrai texte : un message fait seulement d\'images finit souvent en courrier indésirable.'),
                p('• Évitez les MAJUSCULES, les « !!! » et les mots comme « gratuit » dans l\'objet.'),
                p('• Pour plusieurs personnes, activez la mention de désinscription dans Paramètres > Envoi.'),
                p('• Gmail : environ 500 e-mails par jour au maximum.'),
                h('Écrire à des contacts précis'),
                p('Dans Contacts, cochez des personnes puis « Studio » : elles sont proposées dans « À » sous « Les contacts que j\'ai cochés ».'),
                h('Programmer un envoi'),
                p('Choisissez une liste ou « Tous mes contacts », puis « Programmer l\'envoi ». Le logiciel doit rester ouvert à l\'heure prévue.'),
                h('Personnaliser'),
                p('Écrivez {{nom}}, {{email}} ou {{entreprise}} dans l\'objet ou le texte : chaque personne reçoit ses propres informations.'),
                h('Images'),
                p('Elles sont intégrées au message, rien n\'est hébergé. Maximum 2 Mo par image. Ajoutez un texte alternatif : il s\'affiche si l\'image est bloquée.'),
                h('Si quelque chose ne va pas'),
                p('• Le bouton Envoyer est grisé : choisissez un compte dans la liste « De » (sinon ajoutez-le dans Paramètres > Comptes).'),
                p('• « Connexion expirée » : reconnectez le compte Gmail dans Paramètres > Comptes.'),
                p('• Aucune liste dans « À » : créez-la dans Contacts > Listes.'),
                p('• Un courrier supprimé par erreur se retrouve dans la Corbeille.'),
                p('• Chaque messagerie affiche le message un peu différemment : le test à soi-même est le meilleur contrôle.'),
              ],
            ),
          ),
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Fermer'))],
      ),
    );
  }

  void _showHtml() {
    final r = renderStudio(_doc!, brand: _brand);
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
              SizedBox(
                width: 230,
                child: DropdownButtonFormField<String>(
                  initialValue: _starter,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Je commence avec', border: OutlineInputBorder(), isDense: true),
                  items: const [
                    DropdownMenuItem(value: 'announce', child: Text('Une annonce (titre, texte, bouton)')),
                    DropdownMenuItem(value: 'text', child: Text('Du texte seulement')),
                    DropdownMenuItem(value: 'empty', child: Text('Une page vide')),
                  ],
                  onChanged: (v) => setState(() => _starter = v ?? 'announce'),
                ),
              ),
              FilledButton.icon(
                onPressed: () => _createDoc(_starter),
                icon: const Icon(Icons.add),
                label: const Text('Créer le courrier'),
              ),
              OutlinedButton.icon(onPressed: _editBrand, icon: const Icon(Icons.badge_outlined), label: const Text('Identité visuelle')),
              OutlinedButton.icon(onPressed: _showGuide, icon: const Icon(Icons.help_outline), label: const Text('Mode d\'emploi')),
            ],
          ),
          if (_prefillContacts.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Card(
                color: scheme.primaryContainer,
                child: ListTile(
                  dense: true,
                  leading: const Icon(Icons.group_outlined),
                  title: Text('${_prefillContacts.length} contact(s) sélectionné(s) : ouvrez un courrier puis « Envoyer » pour leur écrire.'),
                  trailing: IconButton(icon: const Icon(Icons.close), onPressed: () => setState(() => _prefillContacts = [])),
                ),
              ),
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
    final render = renderStudio(doc, brand: _brand);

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
          OutlinedButton.icon(onPressed: _editBrand, icon: const Icon(Icons.badge_outlined), label: const Text('Identité visuelle')),
          OutlinedButton.icon(onPressed: _showHtml, icon: const Icon(Icons.code), label: const Text('Code HTML')),
          OutlinedButton.icon(onPressed: _showGuide, icon: const Icon(Icons.help_outline), label: const Text('Mode d\'emploi')),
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

  static const _accentNames = <int, String>{
    0xFF1D4ED8: 'Bleu', 0xFF0F766E: 'Vert canard', 0xFF7C3AED: 'Violet', 0xFFB91C1C: 'Rouge',
    0xFFC2410C: 'Orange', 0xFF111827: 'Noir', 0xFF0369A1: 'Bleu océan', 0xFF15803D: 'Vert',
  };
  static const _backgroundNames = <int, String>{
    0xFFF3F4F6: 'Gris clair', 0xFFFFFFFF: 'Blanc', 0xFFEFF6FF: 'Bleu très clair',
    0xFFF0FDF4: 'Vert très clair', 0xFFFFF7ED: 'Orange très clair', 0xFFF5F3FF: 'Violet très clair',
  };
  StudioBlockType _addType = StudioBlockType.text;

  Widget _drop<T>({required Key key, required String label, required T value, required List<DropdownMenuItem<T>> items, required ValueChanged<T?> onChanged}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: DropdownButtonFormField<T>(
        key: key,
        initialValue: value,
        isExpanded: true,
        decoration: InputDecoration(labelText: label, border: const OutlineInputBorder()),
        items: items,
        onChanged: onChanged,
      ),
    );
  }

  List<DropdownMenuItem<int>> _colorItems(List<int> choices, Map<int, String> names, int current) {
    final all = [...choices];
    if (!all.contains(current)) all.add(current);
    return [
      for (final c in all)
        DropdownMenuItem<int>(
          value: c,
          child: Row(children: [
            Container(width: 18, height: 18, decoration: BoxDecoration(color: _c(c), shape: BoxShape.circle, border: Border.all(color: Colors.black26))),
            const SizedBox(width: 10),
            Text(names[c] ?? 'Couleur du design'),
          ]),
        ),
    ];
  }

  Widget _buildEditPane(BuildContext context, StudioDoc doc, StudioRender render) {
    final posValue = (_insertPos != null && _insertPos! <= doc.blocks.length) ? _insertPos : null;
    final middle = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _studioSection(context, '3', 'Apparence', hint: 'Choisissez dans les listes. Le design règle déjà les couleurs et la police pour vous.', [
          _drop<String?>(
            key: ValueKey('design-${doc.designKey}'),
            label: 'Design',
            value: doc.designKey,
            items: [
              const DropdownMenuItem<String?>(value: null, child: Text('Libre (je choisis moi-même)')),
              for (final d in studioDesigns) DropdownMenuItem<String?>(value: d.key, child: Text('${d.label} : ${d.description}', overflow: TextOverflow.ellipsis)),
            ],
            onChanged: (k) {
              if (k == null) {
                doc.designKey = null;
              } else {
                final d = studioDesignByKey(k);
                if (d != null) {
                  _applyDesign(doc, d);
                  if (_brand.accentColor != null) doc.accentColor = _brand.accentColor!;
                }
              }
              _changed();
            },
          ),
          _drop<int>(
            key: ValueKey('accent-${doc.accentColor}-${doc.designKey}'),
            label: 'Couleur principale (boutons, titres)',
            value: doc.accentColor,
            items: _colorItems(_accentChoices, _accentNames, doc.accentColor),
            onChanged: (c) {
              if (c == null) return;
              doc.accentColor = c;
              _changed();
            },
          ),
          _drop<int>(
            key: ValueKey('bg-${doc.backgroundColor}-${doc.designKey}'),
            label: 'Fond autour du message',
            value: doc.backgroundColor,
            items: _colorItems(_backgroundChoices, _backgroundNames, doc.backgroundColor),
            onChanged: (c) {
              if (c == null) return;
              doc.backgroundColor = c;
              _changed();
            },
          ),
          _drop<String>(
            key: ValueKey('font-${doc.fontKey}-${doc.designKey}'),
            label: 'Police',
            value: doc.fontKey,
            items: [for (final k in studioFonts.keys) DropdownMenuItem(value: k, child: Text(k))],
            onChanged: (v) {
              if (v == null) return;
              doc.fontKey = v;
              _changed();
            },
          ),
          _drop<int>(
            key: ValueKey('brand-${doc.brandHeader}-${doc.brandFooter}'),
            label: 'Logo et pied de page (identité visuelle)',
            value: (doc.brandHeader ? 1 : 0) + (doc.brandFooter ? 2 : 0),
            items: const [
              DropdownMenuItem(value: 0, child: Text('Aucun')),
              DropdownMenuItem(value: 1, child: Text('Logo et nom en haut')),
              DropdownMenuItem(value: 2, child: Text('Pied de page en bas')),
              DropdownMenuItem(value: 3, child: Text('En haut et en bas')),
            ],
            onChanged: (v) {
              if (v == null) return;
              doc.brandHeader = v == 1 || v == 3;
              doc.brandFooter = v == 2 || v == 3;
              _changed();
            },
          ),
          Theme(
            data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
            child: ExpansionTile(
              tilePadding: EdgeInsets.zero,
              title: const Text('Options avancées'),
              children: [
                const SizedBox(height: 4),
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
                const SizedBox(height: 8),
              ],
            ),
          ),
        ]),
        const SizedBox(height: 24),
        _studioSection(context, '4', 'Contenu du message', hint: 'Ajoutez des blocs l\'un après l\'autre. Aucune image n\'est obligatoire.', [
          _drop<StudioBlockType>(
            key: const ValueKey('add-type'),
            label: 'Je veux ajouter',
            value: _addType,
            items: [
              for (final t in StudioBlockType.values)
                DropdownMenuItem(
                  value: t,
                  child: Text(switch (t) {
                    StudioBlockType.title => 'Un titre',
                    StudioBlockType.text => 'Du texte',
                    StudioBlockType.image => 'Une image',
                    StudioBlockType.button => 'Un bouton (lien)',
                    StudioBlockType.callout => 'Un encadré en couleur',
                    StudioBlockType.divider => 'Un trait de séparation',
                    StudioBlockType.spacer => 'Un espace vide',
                  }),
                ),
            ],
            onChanged: (t) => setState(() => _addType = t ?? StudioBlockType.text),
          ),
          _drop<int?>(
            key: ValueKey('add-pos-${doc.blocks.length}-$posValue'),
            label: 'À quelle place',
            value: posValue,
            items: [
              const DropdownMenuItem<int?>(value: null, child: Text('À la fin')),
              if (doc.blocks.isNotEmpty) const DropdownMenuItem<int?>(value: 0, child: Text('Tout en haut (avant le bloc 1)')),
              for (var k = 1; k < doc.blocks.length; k++) DropdownMenuItem<int?>(value: k, child: Text('Après le bloc $k')),
            ],
            onChanged: (v) => setState(() => _insertPos = v),
          ),
          Align(
            alignment: Alignment.centerLeft,
            child: FilledButton.icon(
              onPressed: () {
                final pos = _insertPos;
                if (pos == null || pos >= doc.blocks.length) {
                  doc.blocks.add(_newBlock(_addType));
                } else {
                  doc.blocks.insert(pos, _newBlock(_addType));
                  _insertPos = pos + 1;
                }
                _changed();
              },
              icon: const Icon(Icons.add),
              label: const Text('Ajouter ce bloc'),
            ),
          ),
          const SizedBox(height: 20),
          if (doc.blocks.isEmpty)
            const Padding(
              padding: EdgeInsets.all(16),
              child: Text('Aucun bloc pour l\'instant : choisissez ce que vous voulez ajouter, puis « Ajouter ce bloc ».', textAlign: TextAlign.center),
            ),
          for (var i = 0; i < doc.blocks.length; i++) _blockCard(context, doc, i),
        ]),
      ],
    );
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 20, 16, 48),
      child: _StudioSendPanel(
        key: ValueKey('panel-${doc.id}'),
        doc: doc,
        brand: _brand,
        selected: _prefillContacts,
        onDocChanged: _changed,
        onBeforeSend: _saveNow,
        middle: middle,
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
    final design = studioDesignByKey(doc.designKey);
    final useBrand = !_brand.isEmpty;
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
                    clipBehavior: Clip.antiAlias,
                    padding: EdgeInsets.zero,
                    decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(design?.cardRadius ?? 8)),
                    child: DefaultTextStyle(
                      style: TextStyle(color: _c(design?.textColor ?? 0xFF1F2937), fontSize: 16, height: 1.5),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (doc.brandHeader && useBrand) _previewBrandHeader(doc, design),
                          Padding(
                            padding: const EdgeInsets.fromLTRB(24, 22, 24, 22),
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
                          if (doc.brandFooter && useBrand) _previewBrandFooter(),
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

  Widget _previewBrandHeader(StudioDoc doc, StudioDesign? design) {
    final band = design?.headerBand ?? false;
    final bg = _c(design?.bandColor ?? doc.accentColor);
    final fg = bg.computeLuminance() > 0.6 ? const Color(0xFF111827) : Colors.white;
    final row = Row(children: [
      if (_brand.logo != null) Image.memory(base64.decode(_brand.logo!.b64), height: 40),
      if (_brand.logo != null && _brand.companyName.trim().isNotEmpty) const SizedBox(width: 12),
      if (_brand.companyName.trim().isNotEmpty)
        Flexible(
          child: Text(_brand.companyName.trim(), style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: band ? fg : _c(doc.accentColor))),
        ),
    ]);
    return Container(
      color: band ? bg : null,
      padding: band ? const EdgeInsets.symmetric(horizontal: 24, vertical: 18) : const EdgeInsets.fromLTRB(24, 22, 24, 0),
      child: row,
    );
  }

  Widget _previewBrandFooter() {
    final lines = <String>[
      if (_brand.companyName.trim().isNotEmpty) _brand.companyName.trim(),
      ..._brand.footerText.split(RegExp(r'\r?\n')).map((l) => l.trim()).where((l) => l.isNotEmpty),
      if (_brand.website.trim().isNotEmpty) _brand.website.trim(),
    ];
    return Container(
      padding: const EdgeInsets.fromLTRB(24, 16, 24, 20),
      decoration: const BoxDecoration(border: Border(top: BorderSide(color: Color(0xFFE5E7EB)))),
      child: Text(lines.join('\n'), style: const TextStyle(fontSize: 12, height: 1.6, color: Color(0xFF6B7280))),
    );
  }

  TextAlign _ta(String v) => v == 'center' ? TextAlign.center : (v == 'right' ? TextAlign.right : TextAlign.left);

  Alignment _al(String v) => v == 'center' ? Alignment.center : (v == 'right' ? Alignment.centerRight : Alignment.centerLeft);

  Widget _previewBlock(StudioDoc doc, StudioBlock b) {
    final accent = _c(doc.accentColor);
    final design = studioDesignByKey(doc.designKey);
    switch (b.type) {
      case StudioBlockType.title:
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Text((design?.headingUpper ?? false) ? b.get('text').toUpperCase() : b.get('text'),
              textAlign: _ta(b.get('align')),
              style: TextStyle(
                  fontSize: b.get('size', 'h1') == 'h1' ? 26 : 20,
                  fontWeight: FontWeight.bold,
                  color: design?.headingColor != null ? _c(design!.headingColor!) : accent,
                  letterSpacing: design?.headingSpacing ?? 0,
                  height: 1.25)),
        );
      case StudioBlockType.text:
        return Padding(padding: const EdgeInsets.symmetric(vertical: 6), child: Text(b.get('text'), textAlign: _ta(b.get('align'))));
      case StudioBlockType.callout:
        return Container(
          margin: const EdgeInsets.symmetric(vertical: 10),
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
          decoration: BoxDecoration(color: _c(design?.calloutBg ?? 0xFFF3F4F6), border: Border(left: BorderSide(color: accent, width: 4))),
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
              decoration: (design?.buttonOutline ?? false)
                  ? BoxDecoration(border: Border.all(color: accent, width: 2), borderRadius: BorderRadius.circular(design?.buttonRadius ?? 6))
                  : BoxDecoration(color: accent, borderRadius: BorderRadius.circular(design?.buttonRadius ?? 6)),
              child: Text(b.get('label'),
                  style: TextStyle(fontWeight: FontWeight.bold, color: (design?.buttonOutline ?? false) ? accent : (lum > 0.5 ? const Color(0xFF111827) : Colors.white))),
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

/// Titre numéroté + carte aérée : même présentation pour toutes les étapes du Studio.
Widget _studioSection(BuildContext context, String number, String title, List<Widget> children, {String? hint}) {
  final scheme = Theme.of(context).colorScheme;
  return Card(
    margin: EdgeInsets.zero,
    child: Padding(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            CircleAvatar(radius: 13, backgroundColor: scheme.primary, child: Text(number, style: TextStyle(color: scheme.onPrimary, fontSize: 13, fontWeight: FontWeight.bold))),
            const SizedBox(width: 10),
            Expanded(child: Text(title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700))),
          ]),
          if (hint != null) Padding(padding: const EdgeInsets.only(top: 6), child: Text(hint, style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant))),
          const SizedBox(height: 16),
          ...children,
        ],
      ),
    ),
  );
}

/// Envoi « comme un mail classique » : De, À, Objet en haut ; le contenu au milieu (middle) ; le bouton Envoyer en bas.
class _StudioSendPanel extends StatefulWidget {
  final StudioDoc doc;
  final StudioBrand brand;
  final List<Contact> selected;
  final Widget middle;
  final VoidCallback onDocChanged;
  final Future<void> Function() onBeforeSend;
  const _StudioSendPanel({
    super.key,
    required this.doc,
    required this.brand,
    required this.middle,
    required this.onDocChanged,
    required this.onBeforeSend,
    this.selected = const [],
  });

  @override
  State<_StudioSendPanel> createState() => _StudioSendPanelState();
}

class _StudioSendPanelState extends State<_StudioSendPanel> {
  List<EmailAccount> _accounts = [];
  List<Signature> _signatures = [];
  List<Contact> _contacts = [];
  List<ContactList> _lists = [];
  bool _loading = true;
  String? _loadError;

  EmailAccount? _account;
  Signature? _signature;
  String _mode = 'test'; // test | single | bulk
  String? _listId; // null = tous les contacts ; '__sel' = contacts sélectionnés
  final List<String> _attachments = [];
  DateTime? _scheduledFor;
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
        if (widget.selected.isNotEmpty) {
          _mode = 'bulk';
          _listId = '__sel';
        }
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
        : _listId == '__sel'
            ? widget.selected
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
    await widget.onBeforeSend();
    if (!mounted) return;
    final render = renderStudio(widget.doc, brand: widget.brand);
    final blocking = render.issues.where((i) => i.blocking).toList();
    if (blocking.isNotEmpty) {
      _say('Envoi impossible : ${blocking.map((i) => i.message).join(' ')}', error: true);
      return;
    }
    // Même contrôle que Rédaction : on ne lance rien si la connexion du compte a expiré.
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      await AccountHealth.check();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    if (!mounted) return;
    if (AccountHealth.expired.value.contains(account.email)) {
      _say('La connexion de ${account.email} a expiré : reconnectez le compte (bandeau « Reconnecter » ou Paramètres > Comptes), puis relancez.', error: true);
      return;
    }
    final attachError = await _checkAttachments();
    if (attachError != null) {
      _say(attachError, error: true);
      return;
    }
    if (!mounted) return;
    if (_mode == 'test') return _sendTest(account, render);
    if (_mode == 'single') return _sendSingle(account, render);
    return _sendBulk(account, render);
  }

  static const _maxAttachBytes = 20 * 1024 * 1024;

  Future<void> _pickAttachments() async {
    final res = await FilePicker.platform.pickFiles(allowMultiple: true);
    if (res == null || !mounted) return;
    setState(() {
      for (final f in res.files) {
        final path = f.path;
        if (path != null && !_attachments.contains(path)) _attachments.add(path);
      }
    });
  }

  String _baseName(String path) => path.split(RegExp(r'[\\/]')).last;

  /// Vérifie que les pièces jointes existent encore et que leur poids total reste raisonnable.
  Future<String?> _checkAttachments() async {
    var total = 0;
    for (final path in _attachments) {
      final f = File(path);
      if (!await f.exists()) return 'La pièce jointe « ${_baseName(path)} » est introuvable : retirez-la ou rajoutez-la.';
      total += await f.length();
    }
    if (total > _maxAttachBytes) {
      return 'Les pièces jointes pèsent ${(total / 1048576).toStringAsFixed(1)} Mo : au-delà de 20 Mo, la plupart des messageries refusent le message.';
    }
    return null;
  }

  Future<void> _pickSchedule() async {
    final date = await showDatePicker(
      context: context,
      initialDate: DateTime.now().add(const Duration(minutes: 5)),
      firstDate: DateTime.now(),
      lastDate: DateTime.now().add(const Duration(days: 365)),
    );
    if (date == null || !mounted) return;
    final time = await showTimePicker(context: context, initialTime: TimeOfDay.fromDateTime(DateTime.now().add(const Duration(minutes: 5))));
    if (time == null || !mounted) return;
    final when = DateTime(date.year, date.month, date.day, time.hour, time.minute);
    if (!when.isAfter(DateTime.now())) {
      _say('Choisissez une heure dans le futur.', error: true);
      return;
    }
    setState(() {
      _scheduledFor = when;
      _message = null;
    });
  }

  String _fmtWhen(DateTime d) =>
      '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year} à ${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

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
        attachmentPaths: List.of(_attachments),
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
        attachmentPaths: List.of(_attachments),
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
    var quotaNote = '';
    var sentToday = 0;
    try {
      sentToday = await HistoryStorage().countSuccessToday(account.email);
      final limit = SendSettings.instance.dailyLimitFor(account.provider);
      if (limit > 0) {
        final left = limit - sentToday;
        quotaNote = '\n\nAujourd\'hui : $sentToday déjà envoyé(s) sur $limit (limite de ${account.email}), il reste $left.';
        if (recipients.length > left) {
          quotaNote += ' L\'envoi s\'arrêtera avant la fin : le reste devra être relancé demain.';
        }
      }
    } catch (_) {
      quotaNote = '';
    }
    if (!mounted) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Confirmer l\'envoi'),
        content: Text('Envoyer « ${widget.doc.subject.trim()} » à ${recipients.length} destinataire(s) depuis ${account.email} ?\n\n'
            'Les envois partent un par un. Une même adresse ne reçoit jamais deux fois le même message dans la journée.$quotaNote'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Annuler')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Envoyer')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    if (account.provider == 'gmail' && sentToday + recipients.length > 450) {
      final proceed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Limite Gmail'),
          content: Text('Ce compte a déjà envoyé $sentToday e-mail(s) aujourd\'hui. Avec cet envoi de ${recipients.length}, le total atteindrait '
              '${sentToday + recipients.length}, proche ou au-delà de la limite Gmail (environ 500/jour), ce qui peut faire bloquer '
              'temporairement le compte Google. Continuer quand même ?'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Annuler')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Continuer')),
          ],
        ),
      );
      if (proceed != true || !mounted) return;
    }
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
        attachmentPaths: List.of(_attachments),
        minDelayMs: cfg.minDelayMs,
        maxDelayMs: cfg.maxDelayMs < cfg.minDelayMs ? cfg.minDelayMs : cfg.maxDelayMs,
        maxRetries: cfg.maxRetries,
        maxPerHour: cfg.maxPerHour,
        totalCount: recipients.length,
        remainingContactIds: recipients.map((c) => c.id).toList(),
        startedAt: DateTime.now(),
      );
      final when = _scheduledFor;
      if (when != null) {
        if (!when.isAfter(DateTime.now())) {
          _say('L\'heure programmée est déjà passée : choisissez-en une autre.', error: true);
          return;
        }
        await ScheduledCampaignService().add(ScheduledCampaign(
          id: const Uuid().v4(),
          sendAt: when,
          label: '${account.email} — ${recipients.length} destinataire(s) — ${widget.doc.subject.trim()}',
          state: CampaignState(
            accountEmail: state.accountEmail,
            subjectTemplate: state.subjectTemplate,
            bodyTemplate: state.bodyTemplate,
            htmlBodyTemplate: state.htmlBodyTemplate,
            inlineImages: state.inlineImages,
            signatureId: state.signatureId,
            attachmentPaths: state.attachmentPaths,
            minDelayMs: state.minDelayMs,
            maxDelayMs: state.maxDelayMs,
            maxRetries: state.maxRetries,
            maxPerHour: state.maxPerHour,
            totalCount: state.totalCount,
            remainingContactIds: state.remainingContactIds,
            startedAt: when,
          ),
        ));
        if (!mounted) return;
        _say('Campagne programmée le ${_fmtWhen(when)} (${recipients.length} destinataires). Le logiciel doit être ouvert à ce moment-là.');
        setState(() => _scheduledFor = null);
        return;
      }
      // Même mécanisme que la page Rédaction : file séquentielle, reprise possible, anti-doublon actif.
      final queue = await launchCampaign(state);
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (_) => BulkSendProgressPanel(queue: queue),
      );
    } catch (e) {
      _say('Envoi non lancé : $e', error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String get _targetValue => _mode == 'bulk' ? (_listId == null ? 'all' : (_listId == '__sel' ? '__sel' : 'list:$_listId')) : _mode;

  void _setTarget(String v) => setState(() {
        _message = null;
        if (v == 'test' || v == 'single') {
          _mode = v;
        } else {
          _mode = 'bulk';
          _listId = v == 'all' ? null : (v == '__sel' ? '__sel' : v.substring(5));
        }
      });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final render = renderStudio(widget.doc, brand: widget.brand);
    if (_loading) return const Padding(padding: EdgeInsets.all(32), child: Center(child: CircularProgressIndicator()));
    if (_loadError != null) return Padding(padding: const EdgeInsets.all(16), child: Text(_loadError!));
    const gap = SizedBox(height: 16);
    final targetItems = <DropdownMenuItem<String>>[
      const DropdownMenuItem(value: 'test', child: Text('Un test à moi-même')),
      const DropdownMenuItem(value: 'single', child: Text('Une seule personne (je tape l\'adresse)')),
      if (widget.selected.isNotEmpty) DropdownMenuItem(value: '__sel', child: Text('Les contacts que j\'ai cochés (${widget.selected.length})')),
      const DropdownMenuItem(value: 'all', child: Text('Tous mes contacts')),
      for (final l in _lists) DropdownMenuItem(value: 'list:${l.id}', child: Text('Liste : ${l.name}', overflow: TextOverflow.ellipsis)),
    ];
    final sendLabel = _mode == 'test'
        ? 'Envoyer le test'
        : (_mode == 'single' ? 'Envoyer' : (_scheduledFor != null ? 'Programmer l\'envoi' : 'Lancer l\'envoi'));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _studioSection(context, '1', 'De qui, pour qui', hint: 'Comme un mail classique : choisissez dans les listes déroulantes.', [
          if (_accounts.isEmpty)
            const Padding(padding: EdgeInsets.only(bottom: 16), child: Text('Aucun compte d\'envoi : ajoutez-en un dans Paramètres > Comptes.'))
          else ...[
            DropdownButtonFormField<EmailAccount>(
              initialValue: _account,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'De (mon adresse d\'envoi)', border: OutlineInputBorder()),
              items: [for (final a in _accounts) DropdownMenuItem(value: a, child: Text(a.email, overflow: TextOverflow.ellipsis))],
              onChanged: (a) => setState(() {
                _account = a;
                _signature = _defaultSignatureFor(a) ?? _signature;
              }),
            ),
            gap,
          ],
          DropdownButtonFormField<String>(
            key: ValueKey('target-$_targetValue-${_lists.length}'),
            initialValue: _targetValue,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'À (destinataires)', border: OutlineInputBorder()),
            items: targetItems,
            onChanged: (v) {
              if (v != null) _setTarget(v);
            },
          ),
          if (_mode == 'test')
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Text('Le message part à ${_account?.email ?? 'votre compte'}, avec [TEST] devant l\'objet, pour le voir comme un destinataire.', style: const TextStyle(fontSize: 12)),
            ),
          if (_mode == 'single') ...[
            gap,
            TextField(
              controller: _toController,
              keyboardType: TextInputType.emailAddress,
              decoration: const InputDecoration(labelText: 'Adresse e-mail du destinataire', border: OutlineInputBorder()),
            ),
            gap,
            TextField(
              controller: _nameController,
              decoration: const InputDecoration(labelText: 'Son nom (facultatif, pour {{nom}})', border: OutlineInputBorder()),
            ),
          ],
          if (_mode == 'bulk') ...[
            const SizedBox(height: 10),
            Text('${_recipients.length} destinataire(s) valide(s). Les contacts « Ne plus contacter » sont exclus.', style: const TextStyle(fontSize: 12)),
            if (_lists.isEmpty)
              const Padding(
                padding: EdgeInsets.only(top: 4),
                child: Text('Aucune liste pour le moment : créez-en une dans Contacts > Listes, elle apparaîtra ici.', style: TextStyle(fontSize: 12)),
              ),
            const SizedBox(height: 12),
            Wrap(spacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
              OutlinedButton.icon(
                onPressed: _busy ? null : _pickSchedule,
                icon: const Icon(Icons.schedule, size: 18),
                label: Text(_scheduledFor == null ? 'Programmer l\'envoi (facultatif)' : 'Le ${_fmtWhen(_scheduledFor!)}'),
              ),
              if (_scheduledFor != null)
                IconButton(tooltip: 'Annuler la programmation', icon: const Icon(Icons.close), onPressed: () => setState(() => _scheduledFor = null)),
            ]),
            if (!SendSettings.instance.optOutFooter)
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Icon(Icons.warning_amber_outlined, size: 16, color: Colors.orange.shade800),
                  const SizedBox(width: 6),
                  const Expanded(
                    child: Text(
                      'Aucune mention de désinscription n\'est ajoutée : activez-la dans Paramètres > Envoi pour les envois à plusieurs personnes.',
                      style: TextStyle(fontSize: 12),
                    ),
                  ),
                ]),
              ),
          ],
          gap,
          DropdownButtonFormField<Signature?>(
            key: ValueKey('sig-${_signature?.id}'),
            initialValue: _signature,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Signature', border: OutlineInputBorder()),
            items: [
              const DropdownMenuItem<Signature?>(value: null, child: Text('Aucune signature')),
              for (final s in _signatures) DropdownMenuItem<Signature?>(value: s, child: Text(s.name, overflow: TextOverflow.ellipsis)),
            ],
            onChanged: (s) => setState(() => _signature = s),
          ),
        ]),
        const SizedBox(height: 24),
        _studioSection(context, '2', 'Objet et pièces jointes', [
          TextFormField(
            key: ValueKey('subject-${widget.doc.id}'),
            initialValue: widget.doc.subject,
            decoration: const InputDecoration(labelText: 'Objet du message', border: OutlineInputBorder()),
            onChanged: (v) {
              widget.doc.subject = v;
              widget.onDocChanged();
            },
          ),
          gap,
          Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
            OutlinedButton.icon(onPressed: _busy ? null : _pickAttachments, icon: const Icon(Icons.attach_file, size: 18), label: const Text('Joindre des fichiers (facultatif)')),
            for (final path in _attachments)
              InputChip(
                label: Text(_baseName(path), overflow: TextOverflow.ellipsis),
                onDeleted: _busy ? null : () => setState(() => _attachments.remove(path)),
              ),
          ]),
        ]),
        const SizedBox(height: 24),
        widget.middle,
        const SizedBox(height: 24),
        _studioSection(context, '5', 'Envoyer', [
          if (render.issues.isNotEmpty) ...[
            for (final i in render.issues)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Icon(i.blocking ? Icons.error_outline : Icons.warning_amber_outlined, size: 16, color: i.blocking ? scheme.error : Colors.orange.shade800),
                  const SizedBox(width: 6),
                  Expanded(child: Text(i.message, style: const TextStyle(fontSize: 12))),
                ]),
              ),
            gap,
          ],
          if (_message != null) ...[
            Text(_message!, style: TextStyle(color: _messageIsError ? scheme.error : const Color(0xFF1B7F5F), fontWeight: FontWeight.w600)),
            gap,
          ],
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 16)),
              onPressed: (_busy || _account == null) ? null : _send,
              icon: _busy ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.send),
              label: Text(sendLabel),
            ),
          ),
        ]),
      ],
    );
  }
}
