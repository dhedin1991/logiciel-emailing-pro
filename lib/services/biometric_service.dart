import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:local_auth/local_auth.dart';

/// Pourquoi l'empreinte est (ou n'est pas) utilisable sur cet appareil.
enum BiometricStatus { available, notAndroid, noHardware, notEnrolled }

/// Les endroits où l'on peut exiger l'empreinte.
enum BiometricScope {
  unlock('app_lock_biometric'),
  bulkSend('bio_bulk_send'),
  protectedZones('bio_protected_zones'),
  inactivityLock('bio_inactivity_lock');

  final String key;
  const BiometricScope(this.key);
}

/// Empreinte digitale (Android). Le mot de passe reste toujours disponible :
/// l'empreinte n'est qu'un raccourci / une confirmation, jamais le seul accès.
class BiometricService {
  /// Délai d'inactivité (en arrière-plan) avant reverrouillage.
  static const inactivityDelay = Duration(minutes: 1);

  /// Quand l'écran de verrouillage est déjà en train de demander l'empreinte,
  /// on ne la redemande pas en doublon (ex. retour de la boîte système).
  static bool busy = false;

  final _auth = LocalAuthentication();
  final _storage = const FlutterSecureStorage();

  /// Android : capteur d'empreinte. Windows : Windows Hello (empreinte de l'ordinateur, visage ou code PIN).
  Future<BiometricStatus> status() async {
    if (!Platform.isAndroid && !Platform.isWindows) return BiometricStatus.notAndroid;
    try {
      if (Platform.isWindows) {
        // Windows Hello ne liste pas les empreintes : on demande seulement s'il est configuré.
        return await _auth.isDeviceSupported() ? BiometricStatus.available : BiometricStatus.notEnrolled;
      }
      if (!await _auth.isDeviceSupported() && !await _auth.canCheckBiometrics) {
        return BiometricStatus.noHardware;
      }
      if (!await _auth.canCheckBiometrics) return BiometricStatus.noHardware;
      final list = await _auth.getAvailableBiometrics();
      return list.isEmpty ? BiometricStatus.notEnrolled : BiometricStatus.available;
    } catch (_) {
      return BiometricStatus.noHardware;
    }
  }

  Future<bool> isSupported() async => (await status()) == BiometricStatus.available;

  static String explain(BiometricStatus s) {
    switch (s) {
      case BiometricStatus.available:
        return Platform.isWindows
            ? 'Windows Hello est prêt : empreinte de l\'ordinateur, visage ou code PIN selon votre appareil.'
            : 'Empreinte prête à l\'emploi sur ce téléphone.';
      case BiometricStatus.notAndroid:
        return 'L\'empreinte n\'est pas disponible sur ce système. Le mot de passe reste utilisé.';
      case BiometricStatus.noHardware:
        return 'Ce téléphone n\'a pas de lecteur d\'empreinte utilisable par l\'application.';
      case BiometricStatus.notEnrolled:
        return Platform.isWindows
            ? 'Windows Hello n\'est pas configuré sur cet ordinateur. Ouvrez Paramètres Windows > Comptes > '
                'Options de connexion, ajoutez votre empreinte (ou un code PIN), puis revenez ici.'
            : 'Aucune empreinte n\'est enregistrée sur ce téléphone. Ajoutez-en une dans '
                'Réglages Android > Sécurité > Empreinte digitale, puis revenez ici.';
    }
  }

  Future<bool> isEnabled([BiometricScope scope = BiometricScope.unlock]) async =>
      (await _storage.read(key: scope.key)) == 'true';

  Future<void> setEnabled(bool value, [BiometricScope scope = BiometricScope.unlock]) =>
      _storage.write(key: scope.key, value: value ? 'true' : 'false');

  Future<bool> authenticate({String reason = 'Déverrouillez Logiciel Emailing Pro'}) async {
    try {
      // Sous Windows, Windows Hello gère lui-même empreinte / visage / PIN (le mode « biométrie seule » n'existe pas).
      return await _auth.authenticate(localizedReason: reason, biometricOnly: Platform.isAndroid);
    } on LocalAuthException {
      return false;
    } catch (_) {
      return false;
    }
  }

  /// Porte de sécurité : renvoie true si l'option [scope] est désactivée
  /// (rien à demander) ou si l'empreinte a été validée.
  /// Si l'empreinte n'est plus utilisable (supprimée du téléphone), on laisse passer :
  /// l'utilisateur ne doit jamais être bloqué dehors par sa propre option.
  Future<bool> guard(BiometricScope scope, {required String reason}) async {
    try {
      if (!await isEnabled(scope).timeout(const Duration(seconds: 4))) return true;
      if (!await isSupported().timeout(const Duration(seconds: 4))) return true;
    } catch (_) {
      // Coffre ou capteur illisible : on ne bloque jamais l'utilisateur dehors.
      return true;
    }
    busy = true;
    try {
      return await authenticate(reason: reason);
    } finally {
      busy = false;
    }
  }

  @visibleForTesting
  static String keyFor(BiometricScope s) => s.key;
}
