import 'package:flutter/material.dart';
import '../widgets/settings_card.dart';

/// Paramètres › Règles d'envoi : ce que le logiciel applique toujours, en clair.
/// (Les réglages chiffrés se trouvent dans « Limites et cadence ».)
class SendRulesScreen extends StatelessWidget {
  const SendRulesScreen({super.key});

  static const _rules = <(IconData, String, String)>[
    (Icons.block, 'Jamais le même message deux fois le même jour',
        'Un message identique (même objet, même texte) n\'est jamais renvoyé à la même adresse dans la journée. '
            'Cette règle est vérifiée au moment exact de l\'envoi et ne peut pas être désactivée.'),
    (Icons.person_off_outlined, 'Contacts « Ne plus contacter »',
        'Ils sont exclus de tous les envois en masse.'),
    (Icons.speed, 'Limite quotidienne par compte',
        'La campagne s\'arrête avant que le fournisseur ne bloque le compte. Le seuil se règle dans « Limites et cadence ».'),
    (Icons.warning_amber_rounded, 'Arrêt après des échecs répétés',
        'Si trop d\'envois échouent d\'affilée, la campagne s\'arrête. Le nombre se règle dans « Limites et cadence ».'),
    (Icons.history_toggle_off, 'Historique illisible',
        'Si l\'historique du jour ne peut pas être lu, l\'envoi en masse ne démarre pas (la limite ne pourrait pas être vérifiée).'),
  ];

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 1400),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SettingsCard(title: 'RÈGLES TOUJOURS APPLIQUÉES', icon: Icons.verified_user_outlined, children: [
              for (final r in _rules)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(r.$1, size: 20, color: cs.primary),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(r.$2, style: const TextStyle(fontWeight: FontWeight.w700)),
                            const SizedBox(height: 2),
                            Text(r.$3, style: TextStyle(fontSize: 13, color: cs.onSurfaceVariant)),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
            ]),
          ],
        ),
      ),
    );
  }
}
