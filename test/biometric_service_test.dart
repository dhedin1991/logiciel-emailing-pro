import 'package:flutter_test/flutter_test.dart';
import 'package:logiciel_emailing_pro/services/biometric_service.dart';

void main() {
  test('chaque état a une explication claire', () {
    for (final s in BiometricStatus.values) {
      expect(BiometricService.explain(s), isNotEmpty);
    }
    expect(BiometricService.explain(BiometricStatus.notEnrolled), contains('Aucune empreinte'));
  });

  test('les options d\'empreinte ont des clés distinctes', () {
    final keys = BiometricScope.values.map((s) => s.key).toSet();
    expect(keys.length, BiometricScope.values.length);
    expect(BiometricScope.unlock.key, 'app_lock_biometric'); // compatibilité avec l'existant
  });
}
