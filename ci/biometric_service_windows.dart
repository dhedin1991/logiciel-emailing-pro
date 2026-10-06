// Version utilisée uniquement pour la compilation Windows : l'empreinte digitale
// n'existe que sur Android (le plugin Windows n'est pas compatible avec le
// compilateur actuel). Mêmes méthodes que la vraie version.
class BiometricService {
  Future<bool> isSupported() async => false;
  Future<bool> isEnabled() async => false;
  Future<void> setEnabled(bool value) async {}
  Future<bool> authenticate() async => false;
}
