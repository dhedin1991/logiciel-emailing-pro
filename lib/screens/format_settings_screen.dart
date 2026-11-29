import 'package:flutter/material.dart';
import '../widgets/format_options.dart';
import '../widgets/settings_card.dart';

/// Paramètres › Mise en forme des messages (gras et espacement des lignes).
class FormatSettingsScreen extends StatelessWidget {
  const FormatSettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 1400),
        child: const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SettingsCard(title: 'GRAS ET ESPACEMENT DES LIGNES', icon: Icons.format_bold, children: [
              FormatOptions(),
              SizedBox(height: 8),
              Text('La signature de vos e-mails n\'est jamais modifiée par ces réglages.'),
            ]),
          ],
        ),
      ),
    );
  }
}
