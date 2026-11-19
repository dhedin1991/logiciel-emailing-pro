import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:logiciel_emailing_pro/widgets/app_logo.dart';

void main() {
  test('les six logos existent et sont déclarés', () {
    expect(appLogoChoices.map((e) => e.$1).join(), 'abcdef');
    for (final (id, _) in appLogoChoices) {
      expect(File(appLogoAsset(id)).existsSync(), isTrue, reason: 'logo $id manquant');
    }
    final pubspec = File('pubspec.yaml').readAsStringSync();
    expect(pubspec, contains('assets/logos/'));
  });
}
