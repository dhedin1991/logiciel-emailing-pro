import 'package:flutter/material.dart';
import '../services/pre_send_checks.dart';

/// Affiche les contrôles avant envoi. Retourne true si l'utilisateur choisit d'envoyer quand même.
Future<bool> showPreSendChecks(BuildContext context, List<PreSendIssue> issues) async {
  final hasBlocking = issues.any((i) => i.blocking);
  final result = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(hasBlocking ? 'À corriger avant l\'envoi' : 'Vérifiez avant d\'envoyer'),
      content: SizedBox(
        width: 520,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final i in issues)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(i.blocking ? Icons.error : Icons.warning_amber_rounded,
                          size: 20, color: i.blocking ? Colors.red : Colors.orange),
                      const SizedBox(width: 8),
                      Expanded(child: Text(i.message)),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Corriger')),
        if (!hasBlocking)
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Envoyer quand même')),
      ],
    ),
  );
  return result ?? false;
}
