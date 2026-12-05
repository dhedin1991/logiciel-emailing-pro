import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import '../services/biometric_service.dart';
import '../services/app_auth_service.dart';
import '../widgets/password_field.dart';

class LoginGateScreen extends StatefulWidget {
  final Widget child;
  const LoginGateScreen({super.key, required this.child});

  @override
  State<LoginGateScreen> createState() => _LoginGateScreenState();
}

class _LoginGateScreenState extends State<LoginGateScreen> {
  final _authService = AppAuthService();
  final _passwordFocusNode = FocusNode();

  bool _loading = true;
  String? _storageError;
  bool _hasCredentials = false;
  final _biometric = BiometricService();
  bool _biometricReady = false;
  bool _authenticated = false;
  String? _savedUsername;

  final _usernameController = TextEditingController();
  final _passwordController = TextEditingController();
  final _confirmController = TextEditingController();
  String? _errorMessage;
  bool _submitting = false;

  @override
  void initState() {
    super.initState();
    _check();
  }

  @override
  void dispose() {
    _passwordFocusNode.dispose();
    _usernameController.dispose();
    _passwordController.dispose();
    _confirmController.dispose();
    super.dispose();
  }

  /// Le mot de passe est désormais TOUJOURS redemandé au démarrage : pas de
  /// session persistante. On récupère juste l'identifiant mémorisé pour le
  /// pré-remplir.
  Future<void> _check() async {
    if (_storageError != null || !_loading) {
      setState(() {
        _storageError = null;
        _loading = true;
      });
    }
    bool has;
    String? username;
    try {
      // Le coffre sécurisé du téléphone peut rester bloqué ou devenir illisible (réinstallation, restauration
      // automatique d'Android) : sans ce garde-fou l'application tournait indéfiniment sans rien afficher.
      has = await _authService.hasCredentials().timeout(const Duration(seconds: 30));
      username = has ? await _authService.getUsername().timeout(const Duration(seconds: 30)) : null;
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _storageError = e.toString();
        _loading = false;
      });
      return;
    }
    if (!mounted) return;
    setState(() {
      _hasCredentials = has;
      _savedUsername = username;
      _authenticated = false;
      _loading = false;
    });
    if (has) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _passwordFocusNode.requestFocus();
      });
      final ready = await _biometric.isSupported() && await _biometric.isEnabled();
      if (mounted) setState(() => _biometricReady = ready);
      if (ready) _unlockWithFingerprint();
    }
  }

  Future<void> _unlockWithFingerprint() async {
    final ok = await _biometric.authenticate();
    if (ok && mounted) setState(() => _authenticated = true);
  }

  Future<void> _createCredentials() async {
    if (_usernameController.text.trim().isEmpty || _passwordController.text.isEmpty) {
      setState(() => _errorMessage = 'Remplissez tous les champs.');
      return;
    }
    if (_passwordController.text.length < 4) {
      setState(() => _errorMessage = 'Le mot de passe doit contenir au moins 4 caractères.');
      return;
    }
    if (_passwordController.text != _confirmController.text) {
      setState(() => _errorMessage = 'Les mots de passe ne correspondent pas.');
      return;
    }
    setState(() => _submitting = true);
    await _authService.setCredentials(_usernameController.text, _passwordController.text);
    if (!mounted) return;
    setState(() {
      _hasCredentials = true;
      _authenticated = true;
      _errorMessage = null;
      _submitting = false;
    });
  }

  Future<void> _login() async {
    if (_passwordController.text.isEmpty) {
      setState(() => _errorMessage = 'Saisissez votre mot de passe.');
      return;
    }
    final locked = await _authService.remainingLockSeconds();
    if (!mounted) return;
    if (locked > 0) {
      setState(() => _errorMessage = 'Trop d\'essais. Réessayez dans $locked s.');
      return;
    }
    setState(() => _submitting = true);
    final ok = await _authService.verifyPassword(_passwordController.text);
    if (!mounted) return;
    if (ok) {
      setState(() {
        _authenticated = true;
        _submitting = false;
      });
    } else {
      setState(() {
        _errorMessage = 'Mot de passe incorrect.';
        _submitting = false;
        _passwordController.clear();
      });
      _passwordFocusNode.requestFocus();
    }
  }

  Widget _buildStorageError(BuildContext context) {
    return Scaffold(
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.lock_reset, size: 48),
                const SizedBox(height: 12),
                const Text('Le coffre sécurisé du téléphone ne répond pas', textAlign: TextAlign.center, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                const SizedBox(height: 10),
                const Text(
                  'Réessayez d\'abord. Si le message revient, les données protégées de cette installation sont illisibles '
                  '(souvent après une réinstallation) : vous pouvez les réinitialiser. Les contacts, modèles et comptes de CE '
                  'téléphone seront alors vides ; ils reviendront par la synchronisation ou une sauvegarde.',
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 8),
                Text(_storageError ?? '', textAlign: TextAlign.center, maxLines: 3, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11)),
                const SizedBox(height: 16),
                FilledButton.icon(onPressed: _check, icon: const Icon(Icons.refresh), label: const Text('Réessayer')),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  onPressed: () async {
                    final ok = await showDialog<bool>(
                      context: context,
                      builder: (ctx) => AlertDialog(
                        title: const Text('Réinitialiser les données sécurisées ?'),
                        content: const Text('Tout ce qui est stocké dans le coffre de ce téléphone sera effacé (contacts, comptes, mot de passe de l\'application). Cette action est définitive.'),
                        actions: [
                          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Annuler')),
                          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Réinitialiser')),
                        ],
                      ),
                    );
                    if (ok != true) return;
                    try {
                      await const FlutterSecureStorage().deleteAll().timeout(const Duration(seconds: 12));
                    } catch (_) {}
                    if (mounted) await _check();
                  },
                  icon: const Icon(Icons.delete_forever_outlined),
                  label: const Text('Réinitialiser les données sécurisées'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }

    if (_storageError != null) return _buildStorageError(context);

    if (_authenticated) {
      return widget.child;
    }

    final colorScheme = Theme.of(context).colorScheme;

    return Scaffold(
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 400),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  padding: const EdgeInsets.all(18),
                  decoration: BoxDecoration(
                    color: colorScheme.primaryContainer,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(Icons.mark_email_read_outlined, size: 36, color: colorScheme.onPrimaryContainer),
                ),
                const SizedBox(height: 20),
                Text(
                  _hasCredentials ? 'Connexion' : 'Créer un accès sécurisé',
                  style: Theme.of(context).textTheme.headlineSmall,
                ),
                const SizedBox(height: 8),
                if (!_hasCredentials)
                  Text(
                    "Choisissez un identifiant et un mot de passe pour protéger l'accès à ce logiciel.",
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Colors.grey.shade600),
                  )
                else
                  Text(
                    'Mot de passe requis à chaque ouverture du logiciel.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Colors.grey.shade600),
                  ),
                const SizedBox(height: 28),

                if (_hasCredentials) ...[
                  // Identifiant déjà connu : affiché en lecture seule,
                  // seul le mot de passe est à saisir.
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                    decoration: BoxDecoration(
                      color: colorScheme.surfaceContainerLow,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Row(
                      children: [
                        Icon(Icons.person_outline, size: 20, color: colorScheme.onSurfaceVariant),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            _savedUsername ?? '',
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  PasswordField(
                    controller: _passwordController,
                    focusNode: _passwordFocusNode,
                    autofocus: true,
                    labelText: 'Mot de passe',
                    border: const OutlineInputBorder(),
                    onSubmitted: (_) => _submitting ? null : _login(),
                  ),
                  if (_biometricReady)
                    Padding(
                      padding: const EdgeInsets.only(top: 12),
                      child: OutlinedButton.icon(
                        onPressed: _unlockWithFingerprint,
                        icon: const Icon(Icons.fingerprint),
                        label: const Text('Utiliser l\'empreinte'),
                      ),
                    ),
                ] else ...[
                  TextField(
                    controller: _usernameController,
                    decoration: const InputDecoration(labelText: 'Identifiant', border: OutlineInputBorder()),
                  ),
                  const SizedBox(height: 12),
                  PasswordField(
                    controller: _passwordController,
                    labelText: 'Mot de passe',
                    border: const OutlineInputBorder(),
                  ),
                  const SizedBox(height: 12),
                  PasswordField(
                    controller: _confirmController,
                    labelText: 'Confirmer le mot de passe',
                    border: const OutlineInputBorder(),
                    onSubmitted: (_) => _submitting ? null : _createCredentials(),
                  ),
                ],

                if (_errorMessage != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Text(_errorMessage!, style: const TextStyle(color: Colors.red)),
                  ),
                const SizedBox(height: 20),
                FilledButton(
                  onPressed: _submitting ? null : (_hasCredentials ? _login : _createCredentials),
                  style: FilledButton.styleFrom(minimumSize: const Size(double.infinity, 48)),
                  child: _submitting
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                        )
                      : Text(_hasCredentials ? 'Se connecter' : 'Créer et continuer'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
