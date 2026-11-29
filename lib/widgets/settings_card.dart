import 'package:flutter/material.dart';

/// Bloc titré pour les écrans de paramètres : en-tête coloré (icône + titre en capitales)
/// puis le contenu. [color] sert aux zones sensibles (rouge) ou à un thème particulier.
class SettingsCard extends StatelessWidget {
  final String title;
  final IconData icon;
  final List<Widget> children;
  final Color? color;

  const SettingsCard({super.key, required this.title, required this.icon, required this.children, this.color});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final accent = color ?? cs.primary;
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 16),
      decoration: BoxDecoration(
        color: Color.alphaBlend(accent.withValues(alpha: color == null ? 0.0 : 0.05), cs.surfaceContainerLow),
        border: Border.all(color: color == null ? cs.outlineVariant : accent.withValues(alpha: 0.6)),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            decoration: BoxDecoration(
              color: accent.withValues(alpha: 0.14),
              borderRadius: const BorderRadius.vertical(top: Radius.circular(11)),
            ),
            child: Row(
              children: [
                Icon(icon, size: 17, color: accent),
                const SizedBox(width: 8),
                Text(title, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, letterSpacing: 0.6, color: accent)),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: children),
          ),
        ],
      ),
    );
  }
}

/// Place des cartes sur deux colonnes quand la place le permet (Windows, grand écran),
/// sur une seule colonne sinon (téléphone). L'ordre se lit de gauche à droite.
class CardGrid extends StatelessWidget {
  final List<Widget> children;
  final double breakpoint;
  const CardGrid({super.key, required this.children, this.breakpoint = 960});

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, c) {
      if (c.maxWidth < breakpoint || children.length < 2) {
        return Column(crossAxisAlignment: CrossAxisAlignment.start, children: children);
      }
      final left = <Widget>[];
      final right = <Widget>[];
      for (var i = 0; i < children.length; i++) {
        (i.isEven ? left : right).add(children[i]);
      }
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: left)),
          const SizedBox(width: 20),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: right)),
        ],
      );
    });
  }
}

/// Colonne de page de réglages : les cartes qui se suivent passent automatiquement sur deux colonnes
/// en grand écran ; les autres éléments (titres, textes, avertissements) gardent toute la largeur.
class SettingsColumn extends StatelessWidget {
  final List<Widget> children;
  const SettingsColumn({super.key, required this.children});

  @override
  Widget build(BuildContext context) {
    final out = <Widget>[];
    var run = <Widget>[];
    void flush() {
      if (run.isEmpty) return;
      out.add(run.length == 1 ? run.first : CardGrid(children: List<Widget>.of(run)));
      run = <Widget>[];
    }

    for (final w in children) {
      if (w is SettingsCard) {
        run.add(w);
      } else {
        flush();
        out.add(w);
      }
    }
    flush();
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: out);
  }
}
