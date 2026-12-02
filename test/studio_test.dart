import 'package:flutter_test/flutter_test.dart';
import 'package:logiciel_emailing_pro/models/studio_brand.dart';
import 'package:logiciel_emailing_pro/models/studio_design.dart';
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

    test('les 12 designs existent et produisent un HTML valide', () {
      expect(studioDesigns.length, 12);
      expect(studioDesigns.map((d) => d.key).toSet().length, 12);
      for (final d in studioDesigns) {
        final doc = _doc()
          ..designKey = d.key
          ..accentColor = d.accent
          ..backgroundColor = d.background
          ..fontKey = d.fontKey;
        final r = renderStudio(doc);
        expect(r.hasBlocking, isFalse, reason: d.key);
        expect(r.html, contains('</html>'), reason: d.key);
      }
    });

    test('design minimaliste : bouton à contour ; design technologique : titre en majuscules', () {
      final mini = _doc()..designKey = 'minimaliste';
      expect(renderStudio(mini).html, contains('border:2px solid'));
      final tech = _doc()..designKey = 'technologique';
      expect(renderStudio(tech).html, contains('TITRE &lt;B&gt;'));
    });

    test('identité visuelle : en-tête, pied de page et logo intégré', () {
      final brand = StudioBrand(
        companyName: 'Garage Test',
        website: 'https://garage-test.fr',
        footerText: '1 rue Exemple\nCotonou',
        logo: const StudioImage(id: 'l', name: 'logo.png', mime: 'image/png', b64: 'AAAA'),
      );
      final doc = _doc()
        ..brandHeader = true
        ..brandFooter = true;
      final r = renderStudio(doc, brand: brand);
      expect(r.html, contains('Garage Test'));
      expect(r.html, contains('1 rue Exemple'));
      expect(r.html, contains('cid:studio-brand-logo'));
      expect(r.inlineImages.any((m) => m['cid'] == 'studio-brand-logo'), isTrue);
      expect(r.text, contains('Cotonou'));
      // sans les bascules, rien n'est ajouté
      final plain = renderStudio(_doc(), brand: brand);
      expect(plain.html, isNot(contains('Garage Test')));
      expect(plain.inlineImages, isEmpty);
    });

    test('identité vide : aucun en-tête, simple avertissement', () {
      final doc = _doc()..brandHeader = true;
      final r = renderStudio(doc, brand: StudioBrand());
      expect(r.hasBlocking, isFalse);
      expect(r.issues.any((i) => i.message.contains('identité')), isTrue);
    });

    test('le design et l\'identité se sauvegardent', () {
      final d = StudioDoc.fromJson((_doc()..designKey = 'luxe'..brandHeader = true).toJson());
      expect(d.designKey, 'luxe');
      expect(d.brandHeader, isTrue);
      final b = StudioBrand.fromJson(StudioBrand(companyName: 'X', designKey: 'nature', accentColor: 0xFF123456).toJson());
      expect(b.companyName, 'X');
      expect(b.accentColor, 0xFF123456);
    });

    test('les identifiants ne se répètent jamais, même créés au même instant', () {
      final ids = {for (var i = 0; i < 5000; i++) studioNewId()};
      expect(ids.length, 5000);
    });

    test('un ancien courrier avec des blocs au même identifiant est réparé à la lecture', () {
      final json = {
        'id': 'd',
        'blocks': [
          {'id': 'x', 'type': 'title', 'props': {'text': 'A'}},
          {'id': 'x', 'type': 'text', 'props': {'text': 'B'}},
          {'id': 'x', 'type': 'button', 'props': {'label': 'C', 'url': 'https://a.fr'}},
        ],
      };
      final doc = StudioDoc.fromJson(json);
      expect(doc.blocks.map((b) => b.id).toSet().length, 3);
      expect(doc.blocks[1].get('text'), 'B');
    });

    test('contrôle qualité : mots suspects, objet criard, lien http, champ inconnu', () {
      final d = StudioDoc(id: 'q', subject: 'Offre GRATUITE !!!', blocks: [
        StudioBlock(id: '1', type: StudioBlockType.text, props: {'text': 'Cliquez ici pour gagner, {{prenom}}, voici une offre assez longue pour le test.'}),
        StudioBlock(id: '2', type: StudioBlockType.button, props: {'label': 'Aller', 'url': 'http://exemple.fr'}),
      ]);
      final r = renderStudio(d);
      expect(r.hasBlocking, isFalse);
      final all = r.issues.map((i) => i.message).join(' | ');
      expect(all, contains('anti-spam'));
      expect(all, contains('signes répétés'));
      expect(all, contains('n\'est pas sécurisé'));
      expect(all, contains('{{prenom}}'));
    });

    test('contrôle qualité : un bon courrier ne déclenche aucun avertissement', () {
      final d = StudioDoc(id: 'ok', subject: 'Votre rendez-vous de jeudi', blocks: [
        StudioBlock(id: '1', type: StudioBlockType.text, props: {'text': 'Bonjour {{nom}}, je vous confirme notre rendez-vous de jeudi à dix heures dans nos locaux.'}),
      ]);
      expect(renderStudio(d).issues, isEmpty);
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
