import 'dart:io';
import 'package:flutter_test/flutter_test.dart';

/// La version Windows (ci/biometric_service_windows.dart) remplace la vraie à la compilation :
/// elle doit exposer les mêmes noms, sinon la compilation Windows casse.
void main() {
  test('le remplaçant Windows a les mêmes noms publics que le vrai service', () {
    final real = File('lib/services/biometric_service.dart').readAsStringSync();
    final stub = File('ci/biometric_service_windows.dart').readAsStringSync();
    const names = [
      'enum BiometricStatus', 'enum BiometricScope', 'class BiometricService',
      'inactivityDelay', 'busy', 'status()', 'isSupported()', 'explain(', 'isEnabled(',
      'setEnabled(', 'authenticate(', 'guard(',
    ];
    for (final n in names) {
      expect(real.contains(n), isTrue, reason: 'absent du vrai service : $n');
      expect(stub.contains(n), isTrue, reason: 'absent du remplaçant Windows : $n');
    }
  });
}
