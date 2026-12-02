import 'package:flutter_test/flutter_test.dart';
import 'package:logiciel_emailing_pro/models/studio_doc.dart';
import 'package:logiciel_emailing_pro/services/mime_utils.dart';
import 'package:logiciel_emailing_pro/services/signature_renderer.dart';
import 'package:logiciel_emailing_pro/services/studio_html.dart';

StudioDoc _doc() => StudioDoc(
      id: 'd1',
      subject: 'Bonjour',
      blocks: [
        StudioBlock(id: 'a', type: StudioBlockType.title, props: {'text': 'Titre <b>', 'size': 'h1'}),
        StudioBlock(id: 'b', type: StudioBlockType.text, props: {'text': 'Salut {{nom}}\nà bientôt'}),
        StudioBlock(id: 'c', type: StudioBlockType.button, props: {'label': 'Voir', 'url': 'https://exemple.fr/x'}),
      ],
    );

void main() {
  group('Studio E-mail', () {
    test('un courrier 100 % texte fonctionne, sans aucune image', () {
      final r = renderStudio(_doc());
      expect(r.hasBlocking, isFalse);
      expect(r.inlineImages, isEmpty);
      expect(r.html, contains(studioMarker));
      expect(r.html, contains(studioSignatureSlot));
      expect(r.text, contains('Salut {{nom}}'));
      expect(r.text, contains('Voir : https://exemple.fr/x'));
    });

    test('le HTML échappe le texte saisi', () {
      final r = renderStudio(_doc());
      expect(r.html, contains('Titre &lt;b&gt;'));
      expect(r.html, isNot(contains('Titre <b>')));
    });

    test('un lien invalide ou dangereux bloque l\'envoi', () {
      final d = _doc();
      d.blocks[2].props['url'] = 'javascript:alert(1)';
      expect(renderStudio(d).hasBlocking, isTrue);
      expect(studioIsSafeUrl('https://exemple.fr'), isTrue);
      expect(studioIsSafeUrl('mailto:a@b.fr'), isTrue);
      expect(studioIsSafeUrl('javascript:alert(1)'), isFalse);
    });

    test('objet vide ou courrier vide : envoi bloqué', () {
      final d = _doc()..subject = '';
      expect(renderStudio(d).hasBlocking, isTrue);
      expect(renderStudio(StudioDoc(id: 'x', subject: 'Objet')).hasBlocking, isTrue);
    });

    test('une image utilisée est référencée par cid et jointe', () {
      final d = _doc();
      d.images['i1'] = const StudioImage(id: 'i1', name: 'logo.png', mime: 'image/png', b64: 'AAAA');
      d.blocks.add(StudioBlock(id: 'd', type: StudioBlockType.image, props: {'imageId': 'i1', 'alt': 'Logo'}));
      final r = renderStudio(d);
      expect(r.html, contains('cid:studio-i1'));
      expect(r.inlineImages.single['cid'], 'studio-i1');
    });

    test('la signature est insérée à son emplacement, sans cadre ni gras imposé', () {
      final d = _doc();
      final r = renderStudio(d);
      final composed = composeBody(r.text, null, bodyHtml: r.html);
      expect(composed.html, isNot(contains(studioSignatureSlot)));
      expect(composed.html, contains('<!DOCTYPE html>'));
    });

    test('le courrier se sauvegarde et se relit à l\'identique', () {
      final d = _doc();
      final copy = StudioDoc.fromJson(d.toJson());
      expect(copy.blocks.length, 3);
      expect(copy.blocks[1].get('text'), 'Salut {{nom}}\nà bientôt');
    });

    test('MIME : les images intégrées passent dans multipart/related', () {
      final msg = MimeUtils.buildMessage(
        from: 'a@b.fr',
        fromEmail: 'a@b.fr',
        to: ['c@d.fr'],
        subject: 'Test',
        textBody: 'texte',
        htmlBody: '<img src="cid:studio-i1">',
        inlineImages: [MimeAttachment(name: 'l.png', mimeType: 'image/png', base64Content: 'AAAA\r\n', contentId: 'studio-i1')],
      );
      expect(msg, contains('multipart/related'));
      expect(msg, contains('Content-ID: <studio-i1>'));
    });
  });
}
