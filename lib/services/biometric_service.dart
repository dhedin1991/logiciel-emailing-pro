import 'dart:io';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:local_auth/local_auth.dart';

/// Déverrouillage par empreinte (Android). Le mot de passe reste toujours disponible :
/// l'empreinte n'est qu'un raccourci, jamais le seul accès.
class BiometricService {
  static const _key = 'app_lock_biometric';
  final _auth = LocalAuthentication();
  final _storage = const FlutterSecureStorage();

  Future<bool> isSupported() async {
    if (!Platform.isAndroid) return false;
    try {
      if (!await _auth.canCheckBiometrics) return false;
      return (await _auth.getAvailableBiometrics()).isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  Future<bool> isEnabled() async => (await _storage.read(key: _key)) == 'true';

  Future<void> setEnabled(bool value) => _storage.write(key: _key, value: value ? 'true' : 'false');

  Future<bool> authenticate() async {
    try {
      return await _auth.authenticate(
        localizedReason: 'Déverrouillez Logiciel Emailing Pro',
        biometricOnly: true,
      );
    } on LocalAuthException {
      return false;
    } catch (_) {
      return false;
    }
  }
}
