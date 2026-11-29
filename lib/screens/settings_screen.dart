import 'dart:io';
import 'package:flutter/material.dart';
import '../services/biometric_service.dart';
import 'accounts_screen.dart';
import 'signatures_screen.dart';
import 'sync_screen.dart';
import 'security_screen.dart';
import 'about_screen.dart';
import 'appearance_screen.dart';
import 'diagnostics_screen.dart';
import 'send_settings_screen.dart';
import 'send_rules_screen.dart';
import 'format_settings_screen.dart';
import 'shortcuts_screen.dart';

class _Item {
  final String group;
  final String label;
  final String subtitle;
  final String keywords;
  final IconData icon;
  final bool protected;
  final Widget Function() build;
  const _Item(this.group, this.label, this.subtitle, this.icon, this.build,
      {this.keywords = '', this.protected = false});

  bool matches(String q) {
    final n = q.trim().toLowerCase();
    if (n.isEmpty) return true;
    return '$label $subtitle $keywords $group'.toLowerCase().contains(n);
  }
}

/// Paramètres : rubriques groupées, avec recherche.
/// Windows : menu à gauche + contenu à droite. Téléphone : liste de cartes, une page par rubrique.
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  int _index = 0;
  bool _zonesUnlocked = false;
  final _search = TextEditingController();
  String _query = '';

  static final List<_Item> _items = [
    _Item('GÉNÉRAL', 'Apparence, zoom et police', 'Thème, couleurs, zoom, police, logos', Icons.palette_outlined,
        () => const AppearanceScreen(), keywords: 'logo affichage thème couleur densité colonnes'),
    _Item('GÉNÉRAL', 'Mise en forme des messages', 'Gras et espacement des lignes', Icons.format_bold,
        () => const FormatSettingsScreen(), keywords: 'gras interligne espacement serré aéré'),
    if (Platform.isWindows)
      _Item('GÉNÉRAL', 'Raccourcis clavier', 'Les touches utiles', Icons.keyboard_outlined, () => const ShortcutsScreen()),
    _Item('COMPTES', 'Comptes d\'envoi', 'Gmail, SMTP', Icons.alternate_email, () => const AccountsScreen(),
        keywords: 'gmail smtp outlook connexion', protected: true),
    _Item('COMPTES', 'Signatures', 'Votre signature d\'e-mail', Icons.draw_outlined, () => const SignaturesScreen()),
    _Item('ENVOI', 'Limites et cadence', 'Pauses, plafond par jour, échecs', Icons.speed, () => const SendSettingsScreen(),
        keywords: 'délai limite quota gmail pause'),
    _Item('ENVOI', 'Règles d\'envoi', 'Anti-doublon et protections', Icons.verified_user_outlined,
        () => const SendRulesScreen(), keywords: 'doublon désinscription ne plus contacter'),
    _Item('SYNCHRONISATION ET SÉCURITÉ', 'Sauvegarde et synchro', 'Cloud, Wi-Fi, fichier', Icons.sync,
        () => const SyncScreen(), keywords: 'cloud wifi sauvegarde export import'),
    _Item('SYNCHRONISATION ET SÉCURITÉ', 'Sécurité et empreinte', 'Mot de passe, empreinte digitale',
        Icons.lock_outline, () => const SecurityScreen(),
        keywords: 'mot de passe empreinte biométrie verrouillage', protected: true),
    _Item('DIAGNOSTIC', 'Journal et tests', 'Vérifier que tout fonctionne', Icons.monitor_heart_outlined,
        () => const DiagnosticsScreen()),
    _Item('DIAGNOSTIC', 'À propos', 'Version du logiciel', Icons.info_outline, () => const AboutScreen()),
  ];

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  List<_Item> get _visible => _items.where((i) => i.matches(_query)).toList();

  /// Les rubriques sensibles demandent l'empreinte si l'option est active.
  Future<bool> _allowed(_Item it) async {
    if (!it.protected || _zonesUnlocked) return true;
    final ok = await BiometricService()
        .guard(BiometricScope.protectedZones, reason: 'Empreinte requise pour ouvrir cette rubrique');
    if (!ok) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Rubrique protégée : empreinte non validée.')));
      }
      return false;
    }
    _zonesUnlocked = true;
    return true;
  }

  Future<void> _selectWide(_Item it) async {
    if (!await _allowed(it)) return;
    if (mounted) setState(() => _index = _items.indexOf(it));
  }

  Future<void> _openPhone(_Item it) async {
    if (!await _allowed(it)) return;
    if (!mounted) return;
    await Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => Scaffold(
        appBar: AppBar(title: Text(it.label)),
        body: it.build(),
      ),
    ));
  }

  Widget _searchBox() => TextField(
        controller: _search,
        onChanged: (v) => setState(() => _query = v),
        decoration: InputDecoration(
          isDense: true,
          prefixIcon: const Icon(Icons.search, size: 18),
          hintText: 'Rechercher un réglage…',
          suffixIcon: _query.isEmpty
              ? null
              : IconButton(
                  icon: const Icon(Icons.close, size: 18),
                  onPressed: () => setState(() {
                    _search.clear();
                    _query = '';
                  }),
                ),
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
        ),
      );

  Widget _groupLabel(String text, ColorScheme cs) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 14, 4, 6),
        child: Text(text, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: 0.8, color: cs.primary)),
      );

  Widget _empty() => const Padding(
        padding: EdgeInsets.all(24),
        child: Text('Aucun réglage ne correspond à cette recherche.', textAlign: TextAlign.center),
      );

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final wide = MediaQuery.of(context).size.width >= 760;
    final visible = _visible;

    if (!wide) {
      final kids = <Widget>[];
      String? last;
      var block = <_Item>[];
      void flush() {
        if (block.isEmpty) return;
        // Copie : `block` est vidé juste après, et les boutons s'en serviront plus tard.
        final rows = List<_Item>.of(block);
        kids.add(Container(
          decoration: BoxDecoration(
            color: cs.surfaceContainerLow,
            border: Border.all(color: cs.outlineVariant),
            borderRadius: BorderRadius.circular(14),
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(children: [
            for (var i = 0; i < rows.length; i++) ...[
              if (i > 0) Divider(height: 1, color: cs.outlineVariant),
              ListTile(
                leading: Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(color: cs.primaryContainer, borderRadius: BorderRadius.circular(10)),
                  child: Icon(rows[i].icon, size: 19, color: cs.onPrimaryContainer),
                ),
                title: Text(rows[i].label, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14.5)),
                subtitle: Text(rows[i].subtitle, style: const TextStyle(fontSize: 12)),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => _openPhone(rows[i]),
              ),
            ],
          ]),
        ));
        block = [];
      }

      for (final it in visible) {
        if (it.group != last) {
          flush();
          last = it.group;
          kids.add(_groupLabel(it.group, cs));
        }
        block.add(it);
      }
      flush();
      return ListView(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 24),
        children: [
          _searchBox(),
          if (visible.isEmpty) _empty() else ...kids,
        ],
      );
    }

    // Windows : menu à gauche
    final menu = <Widget>[];
    String? last;
    for (final it in visible) {
      if (it.group != last) {
        last = it.group;
        menu.add(Padding(
          padding: const EdgeInsets.fromLTRB(14, 14, 14, 4),
          child: Text(it.group,
              style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: 0.6, color: cs.primary)),
        ));
      }
      final on = _items.indexOf(it) == _index;
      menu.add(InkWell(
        onTap: () => _selectWide(it),
        child: Container(
          padding: const EdgeInsets.fromLTRB(14, 9, 14, 9),
          decoration: BoxDecoration(
            color: on ? cs.primary.withValues(alpha: 0.14) : Colors.transparent,
            border: Border(left: BorderSide(color: on ? cs.primary : Colors.transparent, width: 3)),
          ),
          child: Row(children: [
            Icon(it.icon, size: 17, color: on ? cs.primary : cs.onSurfaceVariant),
            const SizedBox(width: 10),
            Expanded(
              child: Text(it.label, style: TextStyle(fontSize: 13, fontWeight: on ? FontWeight.w700 : FontWeight.w500)),
            ),
          ]),
        ),
      ));
    }
    final current = _items[_index.clamp(0, _items.length - 1)];
    return Row(
      children: [
        Container(
          width: 270,
          color: cs.surfaceContainerLow,
          child: Column(children: [
            Padding(padding: const EdgeInsets.all(12), child: _searchBox()),
            Expanded(child: visible.isEmpty ? _empty() : ListView(children: menu)),
          ]),
        ),
        VerticalDivider(width: 1, color: cs.outlineVariant),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(28, 22, 28, 12),
                child: Row(children: [
                  Container(
                    width: 46,
                    height: 46,
                    decoration: BoxDecoration(color: cs.primary, borderRadius: BorderRadius.circular(12)),
                    child: Icon(current.icon, color: cs.onPrimary),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(current.label, style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800)),
                      Text(current.subtitle, style: TextStyle(color: cs.onSurfaceVariant)),
                    ]),
                  ),
                ]),
              ),
              Expanded(child: KeyedSubtree(key: ValueKey(_index), child: current.build())),
            ],
          ),
        ),
      ],
    );
  }
}
