import 'package:flutter/material.dart';
import '../services/send_settings.dart';
import '../widgets/settings_card.dart';

/// Paramètres › Envoi : cadence et quotas, avec des valeurs de départ pour chaque campagne.
class SendSettingsScreen extends StatefulWidget {
  const SendSettingsScreen({super.key});

  @override
  State<SendSettingsScreen> createState() => _SendSettingsScreenState();
}

class _SendSettingsScreenState extends State<SendSettingsScreen> {
  final _cfg = SendSettings.instance;
  bool _ready = false;
  int _generation = 0; // change quand on restaure les valeurs : reconstruit les champs

  @override
  void initState() {
    super.initState();
    _cfg.load().then((_) {
      if (mounted) setState(() => _ready = true);
    });
  }

  Widget _row(String label, String hint, int value, String suffix, void Function(int) onChanged, {double scale = 1}) {
    final shown = (value / scale);
    final text = scale == 1 ? '$value' : (shown == shown.roundToDouble() ? '${shown.round()}' : shown.toStringAsFixed(1).replaceAll('.', ','));
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: const TextStyle(fontWeight: FontWeight.w600)),
                const SizedBox(height: 2),
                Text(hint, style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.onSurfaceVariant)),
              ],
            ),
          ),
          const SizedBox(width: 12),
          SizedBox(
            width: 130,
            child: TextFormField(
              key: ValueKey('$label-$_generation'),
              initialValue: text,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              textAlign: TextAlign.end,
              decoration: InputDecoration(isDense: true, border: const OutlineInputBorder(), suffixText: suffix),
              onChanged: (v) {
                final parsed = double.tryParse(v.trim().replaceAll(',', '.'));
                if (parsed == null) return;
                onChanged((parsed * scale).round());
                _cfg.save();
              },
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!_ready) return const Center(child: CircularProgressIndicator());
    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 820),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Limites et cadence', style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 4),
            Text(
              'Réglez la vitesse d\'envoi pour protéger la réputation de vos comptes. Ces valeurs sont proposées '
              'au début de chaque nouvelle campagne, et vous pouvez toujours les modifier pour une campagne précise.',
              style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant),
            ),
            const SizedBox(height: 16),
            SettingsCard(title: 'CADENCE', icon: Icons.speed, children: [
              _row('Mails maximum par heure', 'Au-delà, la campagne attend la prochaine heure (0 = pas de limite)', _cfg.maxPerHour, 'mails',
                  (v) => _cfg.maxPerHour = v),
              _row('Délai minimum entre deux mails', 'Le délai réel est tiré au hasard entre le minimum et le maximum', _cfg.minDelayMs, 's',
                  (v) => _cfg.minDelayMs = v, scale: 1000),
              _row('Délai maximum entre deux mails', 'Un délai variable ressemble moins à un envoi automatique', _cfg.maxDelayMs, 's',
                  (v) => _cfg.maxDelayMs = v, scale: 1000),
              _row('Pause longue toutes les', 'Une pause plus longue toutes les N adresses (0 = jamais)', _cfg.pauseEvery, 'mails',
                  (v) => _cfg.pauseEvery = v),
              _row('Durée de cette pause', 'Temps d\'attente à chaque pause longue', _cfg.pauseSeconds, 's', (v) => _cfg.pauseSeconds = v),
              _row('Nouvelles tentatives en cas d\'échec', 'Nombre d\'essais supplémentaires pour une adresse qui échoue', _cfg.maxRetries, 'fois',
                  (v) => _cfg.maxRetries = v),
              _row('Arrêt après des échecs d\'affilée', 'La campagne s\'arrête seule si autant d\'envois échouent à la suite (0 = jamais)', _cfg.failStreakStop, 'échecs',
                  (v) => _cfg.failStreakStop = v),
            ]),
            SettingsCard(title: 'QUOTAS PAR COMPTE', icon: Icons.shield_outlined, color: const Color(0xFFFF9800), children: [
              _row('Limite quotidienne Gmail', 'Environ 500 mails par jour pour un compte gratuit (0 = pas de limite)', _cfg.dailyLimitGmail, 'mails/jour',
                  (v) => _cfg.dailyLimitGmail = v),
              _row('Limite quotidienne des autres comptes', 'Messagerie professionnelle ou autre (0 = pas de limite)', _cfg.dailyLimitOther, 'mails/jour',
                  (v) => _cfg.dailyLimitOther = v),
              _row('Arrêter automatiquement à', 'La campagne s\'arrête à ce pourcentage de la limite, pour éviter le blocage du compte', _cfg.stopPercent, '%',
                  (v) => _cfg.stopPercent = v),
            ]),
            SettingsCard(title: 'MISE EN FORME', icon: Icons.format_bold, color: const Color(0xFF7E57C2), children: [
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Envoyer le texte du message en gras'),
                subtitle: const Text('S\'applique aux envois simples, en masse, programmés et aux tests. La signature reste telle quelle.'),
                value: _cfg.boldBody,
                onChanged: (v) async {
                  setState(() => _cfg.boldBody = v);
                  await _cfg.save();
                },
              ),
            ]),
            SettingsCard(title: 'DÉSINSCRIPTION', icon: Icons.unsubscribe_outlined, color: const Color(0xFF009688), children: [
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Ajouter une phrase de désinscription aux envois en masse'),
                subtitle: Text(_cfg.optOutText),
                value: _cfg.optOutFooter,
                onChanged: (v) async {
                  setState(() => _cfg.optOutFooter = v);
                  await _cfg.save();
                },
              ),
            ]),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: () async {
                  await _cfg.resetToDefaults();
                  if (mounted) setState(() => _generation++);
                },
                icon: const Icon(Icons.restore),
                label: const Text('Restaurer les valeurs par défaut'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
