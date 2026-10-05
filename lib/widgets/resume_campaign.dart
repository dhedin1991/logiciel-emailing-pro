import 'package:flutter/material.dart';
import '../screens/bulk_send_progress_panel.dart';
import '../services/campaign_launcher.dart';
import '../services/campaign_recovery_service.dart';

/// Au démarrage : si une campagne a été interrompue (application fermée,
/// coupure, plantage), propose de la reprendre là où elle s'était arrêtée.
Future<void> offerCampaignResume(BuildContext context) async {
  final state = await CampaignRecoveryService.loadInterrupted();
  if (state == null || !context.mounted) return;

  final sentSoFar = state.totalCount - state.remainingContactIds.length;
  final resume = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (context) => AlertDialog(
      title: const Text('Campagne interrompue'),
      content: Text(
        'Un envoi en masse depuis ${state.accountEmail} s\'est arrêté avant la fin.\n\n'
        '$sentSoFar traité(s) sur ${state.totalCount}. '
        '${state.remainingContactIds.length} destinataire(s) restent à envoyer.\n\n'
        'Les destinataires déjà traités ne recevront rien une seconde fois.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('Abandonner'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, true),
          child: const Text('Reprendre l\'envoi'),
        ),
      ],
    ),
  );

  if (resume != true) {
    await CampaignRecoveryService.clear();
    return;
  }

  try {
    final queue = await launchCampaign(state, skipAlreadySent: true);
    if (!context.mounted) return;
    await showDialog<void>(
      context: context,
      builder: (context) => BulkSendProgressPanel(queue: queue),
    );
  } on CampaignLaunchException catch (e) {
    await CampaignRecoveryService.clear();
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Reprise impossible : ${e.message}')));
    }
  }
}
