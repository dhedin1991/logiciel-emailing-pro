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
import 'shortcuts_screen.dart';

class _Item {
  final String group;
  final String label;
  final IconData icon;
  final Widget Function() build;
  const _Item(this.group, this.label, this.icon, this.build);
}

/// Paramètres façon MT5 : arbre de rubriques à gauche, contenu à droite.
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  int _index = 0;
  bool _zonesUnlocked = false;

  static bool _isProtected(_Item it) => it.label == 'Comptes d\'envoi' || it.label == 'Mot de passe' || it.label == 'Sécurité et empreinte';

  /// Ouvre une rubrique ; les rubriques sensibles demandent l'empreinte si l'option est active.
  Future<void> _go(int i) async {
    if (!_zonesUnlocked && _isProtected(_items[i])) {
      final ok = await BiometricService().guard(BiometricScope.protectedZones, reason: 'Empreinte requise pour ouvrir cette rubrique');
      if (!ok) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Rubrique protégée : empreinte non validée.')));
        }
        return;
      }
      _zonesUnlocked = true;
    }
    if (mounted) setState(() => _index = i);
  }

  static final List<_Item> _items = [
    _Item('GÉNÉRAL', 'Apparence, affichage et zoom', Icons.palette_outlined, () => const AppearanceScreen()),
    _Item('GÉNÉRAL', 'Raccourcis clavier', Icons.keyboard_outlined, () => const ShortcutsScreen()),
    _Item('COMPTES', 'Comptes d\'envoi', Icons.alternate_email, () => const AccountsScreen()),
    _Item('COMPTES', 'Signatures', Icons.draw_outlined, () => const SignaturesScreen()),
    _Item('ENVOI', 'Limites et cadence', Icons.speed, () => const SendSettingsScreen()),
    _Item('SYNCHRONISATION', 'Cloud, Wi-Fi, fichier', Icons.sync, () => const SyncScreen()),
    _Item('SÉCURITÉ', 'Mot de passe', Icons.lock_outline, () => const SecurityScreen()),
    _Item('DIAGNOSTIC', 'Journal et tests', Icons.monitor_heart_outlined, () => const DiagnosticsScreen()),
    _Item('DIAGNOSTIC', 'À propos', Icons.info_outline, () => const AboutScreen()),
  ];

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final wide = MediaQuery.of(context).size.width >= 760;
    final body = KeyedSubtree(key: ValueKey(_index), child: _items[_index].build());
    if (!wide) {
      return Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
            child: DropdownButton<int>(
              isExpanded: true,
              value: _index,
              items: [
                for (var i = 0; i < _items.length; i++)
                  DropdownMenuItem(value: i, child: Text('${_items[i].group} › ${_items[i].label}')),
              ],
              onChanged: (v) => _go(v ?? 0),
            ),
          ),
          Expanded(child: body),
        ],
      );
    }
    final children = <Widget>[];
    String? last;
    for (var i = 0; i < _items.length; i++) {
      final it = _items[i];
      if (it.group != last) {
        last = it.group;
        children.add(Padding(
          padding: const EdgeInsets.fromLTRB(14, 14, 14, 4),
          child: Text(it.group,
              style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: 0.6, color: cs.primary)),
        ));
      }
      final on = i == _index;
      children.add(InkWell(
        onTap: () => _go(i),
        child: Container(
          padding: const EdgeInsets.fromLTRB(14, 8, 14, 8),
          decoration: BoxDecoration(
            color: on ? cs.primary.withValues(alpha: 0.14) : Colors.transparent,
            border: Border(left: BorderSide(color: on ? cs.primary : Colors.transparent, width: 3)),
          ),
          child: Row(children: [
            Icon(it.icon, size: 17, color: on ? cs.primary : cs.onSurfaceVariant),
            const SizedBox(width: 10),
            Expanded(
              child: Text(it.label,
                  style: TextStyle(fontSize: 13, fontWeight: on ? FontWeight.w700 : FontWeight.w500)),
            ),
          ]),
        ),
      ));
    }
    return Row(
      children: [
        Container(
          width: 260,
          color: cs.surfaceContainerLow,
          child: ListView(children: children),
        ),
        VerticalDivider(width: 1, color: cs.outlineVariant),
        Expanded(child: body),
      ],
    );
  }
}
