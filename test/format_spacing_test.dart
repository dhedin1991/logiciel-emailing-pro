import 'package:flutter_test/flutter_test.dart';
import 'package:logiciel_emailing_pro/models/signature.dart';
import 'package:logiciel_emailing_pro/services/send_settings.dart';
import 'package:logiciel_emailing_pro/services/signature_renderer.dart';

void main() {
  tearDown(() {
    SendSettings.instance.boldBody = true;
    SendSettings.instance.lineSpacing = 0;
  });

  test('chaque paragraphe reçoit une marge nulle en mode serré', () {
    final out = applyParagraphSpacing('<p>Bonjour</p><p><br></p><p>Fin</p>', 0);
    expect(out, '<p style="margin:0 0 0px 0;">Bonjour</p><p style="margin:0 0 0px 0;"><br></p><p style="margin:0 0 0px 0;">Fin</p>');
  });

  test('un style existant est conservé, la marge est ajoutée', () {
    expect(applyParagraphSpacing('<p style="color:red">A</p>', 6), '<p style="color:red;margin:0 0 6px 0;">A</p>');
    expect(applyParagraphSpacing('<p class="x" style="color:red;">A</p>', 12), '<p class="x" style="color:red;margin:0 0 12px 0;">A</p>');
  });

  test('les autres balises ne sont pas touchées', () {
    expect(applyParagraphSpacing('<pre>x</pre><ul><li>a</li></ul>', 0), '<pre>x</pre><ul><li>a</li></ul>');
  });

  test('l\'espacement choisi se retrouve dans l\'e-mail envoyé', () {
    final cfg = SendSettings.instance;
    cfg.boldBody = false;
    cfg.lineSpacing = 0;
    var c = composeBody('a\nb', null, bodyHtml: '<p>a</p><p>b</p>');
    expect(c.html, contains('line-height:1.3'));
    expect(c.html, contains('margin:0 0 0px 0;'));
    cfg.lineSpacing = 2;
    c = composeBody('a\nb', null, bodyHtml: '<p>a</p><p>b</p>');
    expect(c.html, contains('line-height:1.8'));
    expect(c.html, contains('margin:0 0 12px 0;'));
  });

  test('serré sans gras ni signature : texte brut, lignes naturelles', () {
    final cfg = SendSettings.instance;
    cfg.boldBody = false;
    cfg.lineSpacing = 0;
    expect(composeBody('a\nb', null).html, isNull);
    cfg.lineSpacing = 1;
    expect(composeBody('a\nb', null).html, isNotNull);
  });

  test('gras permanent : le message est en gras, la signature non', () {
    final cfg = SendSettings.instance;
    cfg.boldBody = true;
    final c = composeBody('Salut', Signature(id: '1', name: 'S', content: 'Cordialement', format: 'text'), bodyHtml: null);
    expect(c.html, contains('font-weight:bold;'));
    cfg.boldBody = false;
    expect(composeBody('Salut', Signature(id: '1', name: 'S', content: 'Cordialement', format: 'text')).html, isNot(contains('font-weight:bold;')));
  });

  test('l\'espacement est conservé dans les réglages', () {
    final cfg = SendSettings.instance;
    cfg.lineSpacing = 2;
    expect(cfg.paragraphGapPx, 12);
    cfg.lineSpacing = 0;
    expect(cfg.paragraphGapPx, 0);
    expect(cfg.lineHeight, 1.3);
  });
}
