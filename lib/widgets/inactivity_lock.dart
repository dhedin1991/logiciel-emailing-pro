import 'package:flutter/material.dart';
import '../services/biometric_service.dart';
import 'app_logo.dart';

/// Reverrouille l'application avec l'empreinte quand elle revient au premier plan
/// après [BiometricService.inactivityDelay] passée en arrière-plan.
/// Actif seulement si l'option « Verrouillage après inactivité » est cochée (Android).
class InactivityLock extends StatefulWidget {
  final Widget child;
  const InactivityLock({super.key, required this.child});

  @override
  State<InactivityLock> createState() => _InactivityLockState();
}

class _InactivityLockState extends State<InactivityLock> with WidgetsBindingObserver {
  final _bio = BiometricService();
  DateTime? _leftAt;
  bool _locked = false;
  bool _asking = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused || state == AppLifecycleState.hidden) {
      // La boîte d'empreinte du système met brièvement l'appli en pause : on l'ignore.
      if (!BiometricService.busy && !_locked) _leftAt ??= DateTime.now();
    } else if (state == AppLifecycleState.resumed) {
      final left = _leftAt;
      _leftAt = null;
      if (left != null && DateTime.now().difference(left) >= BiometricService.inactivityDelay) {
        _lockIfEnabled();
      }
    }
  }

  Future<void> _lockIfEnabled() async {
    if (!await _bio.isEnabled(BiometricScope.inactivityLock)) return;
    if (!await _bio.isSupported()) return;
    if (!mounted) return;
    setState(() => _locked = true);
    await _ask();
  }

  Future<void> _ask() async {
    if (_asking) return;
    _asking = true;
    BiometricService.busy = true;
    final ok = await _bio.authenticate(reason: 'Déverrouillez Logiciel Emailing Pro');
    BiometricService.busy = false;
    _asking = false;
    if (ok && mounted) setState(() => _locked = false);
  }

  @override
  Widget build(BuildContext context) {
    return Stack(children: [
      widget.child,
      if (_locked)
        Positioned.fill(
          child: Material(
            color: Theme.of(context).colorScheme.surface,
            child: Center(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                const AppLogo(size: 72),
                const SizedBox(height: 16),
                const Text('Application verrouillée', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                const SizedBox(height: 6),
                const Text('Posez votre doigt sur le lecteur d\'empreinte.'),
                const SizedBox(height: 20),
                FilledButton.icon(
                  onPressed: _ask,
                  icon: const Icon(Icons.fingerprint),
                  label: const Text('Utiliser l\'empreinte'),
                ),
              ]),
            ),
          ),
        ),
    ]);
  }
}
