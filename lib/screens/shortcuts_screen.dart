import 'package:flutter/material.dart';
import '../widgets/settings_card.dart';

/// Paramètres › Raccourcis clavier (Windows).
class ShortcutsScreen extends StatelessWidget {
  const ShortcutsScreen({super.key});

  static const _items = [
    ('Ctrl + K', 'Recherche globale : contacts, modèles, brouillons, envois'),
    ('Ctrl + N', 'Nouvelle campagne (ouvre Rédaction)'),
    ('Ctrl + W', 'Fermer l\'onglet ou la fenêtre active'),
    ('Ctrl + Tab', 'Passer à l\'onglet suivant'),
  ];

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 1400),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Raccourcis clavier', style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 16),
            SettingsCard(title: 'RACCOURCIS DISPONIBLES', icon: Icons.keyboard_outlined, children: [
              for (final it in _items)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Row(
                    children: [
                      Container(
                        width: 120,
                        padding: const EdgeInsets.symmetric(vertical: 6),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: cs.surfaceContainerHigh,
                          border: Border.all(color: cs.outlineVariant),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(it.$1, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5)),
                      ),
                      const SizedBox(width: 14),
                      Expanded(child: Text(it.$2)),
                    ],
                  ),
                ),
            ]),
            Text('Les raccourcis fonctionnent sur Windows. Ils ne sont pas modifiables pour le moment.',
                style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant)),
          ],
        ),
      ),
    );
  }
}
