// Version utilisée uniquement pour la compilation Windows : l'empreinte digitale
// n'existe que sur Android (le plugin Windows n'est pas compatible avec le
// compilateur actuel). Elle doit garder EXACTEMENT les mêmes noms publics que
// lib/services/biometric_service.dart (le test test/biometric_stub_test.dart le vérifie).

enum BiometricStatus { available, notAndroid, noHardware, notEnrolled }

enum BiometricScope {
  unlock('app_lock_biometric'),
  bulkSend('bio_bulk_send'),
  protectedZones('bio_protected_zones'),
  inactivityLock('bio_inactivity_lock');

  final String key;
  const BiometricScope(this.key);
}

class BiometricService {
  static const inactivityDelay = Duration(minutes: 1);
  static bool busy = false;

  Future<BiometricStatus> status() async => BiometricStatus.notAndroid;
  Future<bool> isSupported() async => false;

  static String explain(BiometricStatus s) =>
      'L\'empreinte fonctionne uniquement sur Android. Sur Windows, le mot de passe reste utilisé.';

  Future<bool> isEnabled([BiometricScope scope = BiometricScope.unlock]) async => false;
  Future<void> setEnabled(bool value, [BiometricScope scope = BiometricScope.unlock]) async {}
  Future<bool> authenticate({String reason = ''}) async => false;
  Future<bool> guard(BiometricScope scope, {required String reason}) async => true;
}
