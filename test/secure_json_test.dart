import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:logiciel_emailing_pro/services/secure_json.dart';

class _FakeSecure extends Fake implements FlutterSecureStorage {
  final Map<String, String> data = {};
  @override
  Future<String?> read({required String key, IOSOptions? iOptions, AndroidOptions? aOptions, LinuxOptions? lOptions, WebOptions? webOptions, MacOsOptions? mOptions, WindowsOptions? wOptions}) async => data[key];
  @override
  Future<void> write({required String key, required String? value, IOSOptions? iOptions, AndroidOptions? aOptions, LinuxOptions? lOptions, WebOptions? webOptions, MacOsOptions? mOptions, WindowsOptions? wOptions}) async {
    if (value != null) data[key] = value;
  }
}

String _name(Map<String, dynamic> j) => j['name'] as String;

void main() {
  test('liste valide : tout est lu', () async {
    final s = _FakeSecure()..data['k'] = '[{"name":"a"},{"name":"b"}]';
    expect(await readSecureModels<String>(s, 'k', _name), ['a', 'b']);
  });

  test('rien d\'enregistré : liste vide', () async {
    expect(await readSecureModels<String>(_FakeSecure(), 'k', _name), isEmpty);
  });

  test('données illisibles : liste vide, copie gardée, pas d\'erreur', () async {
    final s = _FakeSecure()..data['k'] = '{pas du json';
    expect(await readSecureModels<String>(s, 'k', _name), isEmpty);
    expect(s.data['k.copie-illisible'], '{pas du json');
  });

  test('un élément abîmé est ignoré, les autres restent', () async {
    final s = _FakeSecure()..data['k'] = '[{"name":"a"},{"autre":1},{"name":"c"}]';
    expect(await readSecureModels<String>(s, 'k', _name), ['a', 'c']);
    expect(s.data.containsKey('k.copie-illisible'), isTrue);
  });

  test('ce n\'est pas une liste : liste vide', () async {
    final s = _FakeSecure()..data['k'] = '{"name":"a"}';
    expect(await readSecureModels<String>(s, 'k', _name), isEmpty);
  });
}
