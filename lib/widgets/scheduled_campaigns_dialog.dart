import 'package:flutter/material.dart';
import '../services/scheduled_campaign_service.dart';

/// Liste des campagnes programmées, avec annulation.
Future<void> showScheduledCampaigns(BuildContext context) {
  return showDialog<void>(context: context, builder: (context) => const _ScheduledCampaignsDialog());
}

class _ScheduledCampaignsDialog extends StatefulWidget {
  const _ScheduledCampaignsDialog();

  @override
  State<_ScheduledCampaignsDialog> createState() => _ScheduledCampaignsDialogState();
}

class _ScheduledCampaignsDialogState extends State<_ScheduledCampaignsDialog> {
  final _service = ScheduledCampaignService();
  List<ScheduledCampaign> _items = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final items = await _service.loadAll();
    if (mounted) {
      setState(() {
        _items = items;
        _loading = false;
      });
    }
  }

  String _when(DateTime d) =>
      '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year} à '
      '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Campagnes programmées'),
      content: SizedBox(
        width: 520,
        child: _loading
            ? const SizedBox(height: 80, child: Center(child: CircularProgressIndicator()))
            : _items.isEmpty
                ? const Text('Aucune campagne programmée.')
                : Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (final c in _items)
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          title: Text(c.label),
                          subtitle: Text(_when(c.sendAt)),
                          trailing: IconButton(
                            icon: const Icon(Icons.delete_outline),
                            tooltip: 'Annuler cette campagne',
                            onPressed: () async {
                              await _service.remove(c.id);
                              await _load();
                            },
                          ),
                        ),
                      const SizedBox(height: 8),
                      const Text(
                        'Une campagne programmée ne part que si le logiciel est ouvert à l\'heure prévue.',
                        style: TextStyle(fontSize: 12, color: Colors.grey),
                      ),
                    ],
                  ),
      ),
      actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Fermer'))],
    );
  }
}
