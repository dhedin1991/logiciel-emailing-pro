import 'package:flutter/material.dart';
import '../widgets/settings_card.dart';
import '../services/biometric_service.dart';
import '../services/app_auth_service.dart';
import '../widgets/password_field.dart';

class SecurityScreen extends StatefulWidget {
  const SecurityScreen({super.key});

  @override
  State<SecurityScreen> createState() => _SecurityScreenState();
}

class _SecurityScreenState extends State<SecurityScreen> {
  final _authService = AppAuthService();
  final _usernameController = TextEditingController();
  final _passwordController = TextEditingController();
  final _confirmController = TextEditingController();
  String? _statusMessage;
  bool _statusIsError = false;
  final _biometric = BiometricService();
  bool _biometricSupported = false;
  bool _biometricEnabled = false;

  @override
  void initState() {
    super.initState();
    _loadBiometric();
  }

  Future<void> _loadBiometric() async {
    final supported = await _biometric.isSupported();
    final enabled = supported && await _biometric.isEnabled();
    if (mounted) {
      setState(() {
        _biometricSupported = supported;
        _biometricEnabled = enabled;
      });
    }
  }

  @override
  void dispose() {
    _usernameController.dispose();
    _passwordController.dispose();
    _confirmController.dispose();
    super.dispose();
  }

  Future<void> _updateCredentials() async {
    if (_usernameController.text.trim().isEmpty || _passwordController.text.isEmpty) {
      setState(() {
        _statusMessage = 'Remplissez tous les champs.';
        _statusIsError = true;
      });
      return;
    }
    if (_passwordController.text.length < 4) {
      setState(() {
        _statusMessage = 'Le mot de passe doit contenir au moins 4 caractères.';
        _statusIsError = true;
      });
      return;
    }
    if (_passwordController.text != _confirmController.text) {
      setState(() {
        _statusMessage = 'Les mots de passe ne correspondent pas.';
        _statusIsError = true;
      });
      return;
    }
    await _authService.setCredentials(_usernameController.text, _passwordController.text);
    if (!mounted) return;
    setState(() {
      _statusMessage = 'Identifiant et mot de passe mis à jour.';
      _statusIsError = false;
      _usernameController.clear();
      _passwordController.clear();
      _confirmController.clear();
    });
  }

  Future<void> _removeLock() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Désactiver la protection'),
        content: const Text('N\'importe qui pourra ouvrir le logiciel sans mot de passe. Continuer ?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Annuler')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Désactiver')),
        ],
      ),
    );
    if (confirmed == true) {
      await _authService.removeLock();
      if (!mounted) return;
      setState(() {
        _statusMessage = 'Protection désactivée. Redémarrez l\'application pour une nouvelle configuration.';
        _statusIsError = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(24),
      child: SingleChildScrollView(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 820),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Sécurité de l\'application', style: Theme.of(context).textTheme.headlineSmall),
              const SizedBox(height: 8),
              Text(
                'Changez l\'identifiant et le mot de passe demandés à l\'ouverture du logiciel.',
                style: TextStyle(color: Colors.grey.shade600),
              ),
              const SizedBox(height: 16),
              SettingsCard(title: 'VERROUILLAGE', icon: Icons.lock_outline, children: [
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.primaryContainer.withValues(alpha: 0.4),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: const Row(
                  children: [
                    Icon(Icons.verified_user_outlined, size: 20),
                    SizedBox(width: 8),
                    Expanded(
                      child: Text('Le mot de passe est désormais redemandé à chaque ouverture du logiciel.'),
                    ),
                  ],
                ),
              ),
              if (_biometricSupported) ...[
                const SizedBox(height: 12),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  secondary: const Icon(Icons.fingerprint),
                  title: const Text('Déverrouiller avec l\'empreinte'),
                  subtitle: const Text('Le mot de passe reste toujours possible.'),
                  value: _biometricEnabled,
                  onChanged: (v) async {
                    if (v && !await _biometric.authenticate()) return; // il faut réussir une première fois
                    await _biometric.setEnabled(v);
                    if (!mounted) return;
                    setState(() => _biometricEnabled = v);
                  },
                ),
              ],
              ]),
              SettingsCard(title: 'IDENTIFIANT ET MOT DE PASSE', icon: Icons.badge_outlined, children: [
              TextField(
                controller: _usernameController,
                decoration: const InputDecoration(labelText: 'Nouvel identifiant', border: OutlineInputBorder()),
              ),
              const SizedBox(height: 12),
              PasswordField(
                controller: _passwordController,
                labelText: 'Nouveau mot de passe',
                border: const OutlineInputBorder(),
              ),
              const SizedBox(height: 12),
              PasswordField(
                controller: _confirmController,
                labelText: 'Confirmer',
                border: const OutlineInputBorder(),
              ),
              if (_statusMessage != null)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Text(_statusMessage!, style: TextStyle(color: _statusIsError ? Colors.red : Colors.green)),
                ),
              const SizedBox(height: 16),
              FilledButton(onPressed: _updateCredentials, child: const Text('Mettre à jour')),
              ]),
              SettingsCard(title: 'ZONE SENSIBLE', icon: Icons.warning_amber_rounded, color: Colors.red, children: [
              OutlinedButton(
                onPressed: _removeLock,
                style: OutlinedButton.styleFrom(foregroundColor: Colors.red),
                child: const Text('Désactiver la protection par mot de passe'),
              ),
              ]),
            ],
          ),
        ),
      ),
    );
  }
}
