import '../models/studio_brand.dart';
import '../models/studio_design.dart';
import '../models/studio_doc.dart';
import 'signature_renderer.dart' show studioMarker, studioSignatureSlot, escapeHtml;

/// Un point relevé par le contrôle qualité avant envoi.
class StudioIssue {
  /// true = bloquant (envoi impossible), false = simple avertissement.
  final bool blocking;
  final String message;
  const StudioIssue(this.message, {this.blocking = false});
}

/// Résultat de la fabrication d'un e-mail à partir d'un courrier du Studio.
class StudioRender {
  final String html;
  final String text;

  /// Images réellement utilisées : name, mime, cid, b64 (même forme que CampaignState.inlineImages).
  final List<Map<String, String>> inlineImages;
  final List<StudioIssue> issues;

  const StudioRender({required this.html, required this.text, required this.inlineImages, required this.issues});

  bool get hasBlocking => issues.any((i) => i.blocking);
}

String _hex(int argb) => '#${(argb & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}';

/// Texte lisible sur un fond donné (blanc sur fond foncé, quasi noir sur fond clair).
String _onColor(int argb) {
  final r = (argb >> 16) & 0xFF, g = (argb >> 8) & 0xFF, b = argb & 0xFF;
  final luminance = (0.299 * r + 0.587 * g + 0.114 * b) / 255;
  return luminance > 0.6 ? '#111827' : '#ffffff';
}

/// Un lien est accepté seulement en https, http ou mailto (jamais de script).
bool studioIsSafeUrl(String url) {
  final u = url.trim();
  if (u.isEmpty || RegExp(r'[\s"<>]').hasMatch(u)) return false;
  return RegExp(r'^(https?://[^\s/]+\.[^\s/]{2,}|mailto:[^\s@]+@[^\s@]+\.[^\s@]{2,})', caseSensitive: false).hasMatch(u);
}

String _multiline(String text) => escapeHtml(text.trim()).replaceAll(RegExp(r'\r?\n'), '<br>');

String _align(String v) => (v == 'center' || v == 'right') ? v : 'left';

/// Fabrique le HTML (compatible messageries : tableaux, styles en ligne, images « cid: »),
/// la version texte brut, la liste des images à joindre et les remarques de contrôle qualité.
StudioRender renderStudio(StudioDoc doc, {StudioBrand? brand}) {
  final font = studioFonts[doc.fontKey] ?? studioFonts['Arial']!;
  final accent = _hex(doc.accentColor);
  final design = studioDesignByKey(doc.designKey);
  final headColor = design?.headingColor != null ? _hex(design!.headingColor!) : accent;
  final textColor = _hex(design?.textColor ?? 0xFF1F2937);
  final calloutBg = _hex(design?.calloutBg ?? 0xFFF3F4F6);
  final btnRadius = (design?.buttonRadius ?? 6).round();
  final btnOutline = design?.buttonOutline ?? false;
  final cardRadius = (design?.cardRadius ?? 8).round();
  final headUpper = design?.headingUpper ?? false;
  final headSpacing = design?.headingSpacing ?? 0;
  final bd = brand ?? StudioBrand();
  final useBrand = !bd.isEmpty;
  final issues = <StudioIssue>[];
  final used = <String, StudioImage>{};
  final html = StringBuffer();
  final text = StringBuffer();

  var textChars = 0;
  var index = 0;
  for (final b in doc.blocks) {
    index++;
    final label = 'Bloc $index (${studioBlockLabel(b.type)})';
    switch (b.type) {
      case StudioBlockType.title:
        final t = b.get('text');
        if (t.trim().isEmpty) {
          issues.add(StudioIssue('$label est vide.'));
          break;
        }
        textChars += t.length;
        final big = b.get('size', 'h1') == 'h1';
        html.write('<table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0"><tr>'
            '<td align="${_align(b.get('align'))}" style="padding:12px 0 8px 0;font-family:$font;'
            'font-size:${big ? 26 : 20}px;line-height:1.25;font-weight:bold;color:${b.get('color').isEmpty ? headColor : b.get('color')};'
            '${headSpacing > 0 ? 'letter-spacing:${headSpacing}px;' : ''}">'
            '${_multiline(headUpper ? t.toUpperCase() : t)}</td></tr></table>');
        text.write('${t.trim()}\n\n');
        break;

      case StudioBlockType.text:
        final t = b.get('text');
        if (t.trim().isEmpty) {
          issues.add(StudioIssue('$label est vide.'));
          break;
        }
        textChars += t.length;
        html.write('<table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0"><tr>'
            '<td align="${_align(b.get('align'))}" style="padding:6px 0;font-family:$font;font-size:16px;'
            'line-height:1.6;color:$textColor;">${_multiline(t)}</td></tr></table>');
        text.write('${t.trim()}\n\n');
        break;

      case StudioBlockType.callout:
        final t = b.get('text');
        if (t.trim().isEmpty) {
          issues.add(StudioIssue('$label est vide.'));
          break;
        }
        textChars += t.length;
        html.write('<table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0" style="margin:10px 0;"><tr>'
            '<td style="padding:14px 18px;background:$calloutBg;border-left:4px solid $accent;font-family:$font;'
            'font-size:15px;line-height:1.55;color:#111827;">${_multiline(t)}</td></tr></table>');
        text.write('> ${t.trim().replaceAll(RegExp(r'\r?\n'), '\n> ')}\n\n');
        break;

      case StudioBlockType.button:
        final url = b.get('url').trim();
        final lbl = b.get('label').trim();
        if (lbl.isEmpty) {
          issues.add(StudioIssue('$label n\'a pas de texte.', blocking: true));
          break;
        }
        if (!studioIsSafeUrl(url)) {
          issues.add(StudioIssue('$label : le lien « $url » n\'est pas valide (il doit commencer par https://).', blocking: true));
          break;
        }
        final bg = b.get('color').isEmpty ? accent : b.get('color');
        final bgInt = int.tryParse('FF${bg.replaceFirst('#', '')}', radix: 16) ?? doc.accentColor;
        html.write('<table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0"><tr>'
            '<td align="${_align(b.get('align', 'center'))}" style="padding:14px 0;">'
            '<table role="presentation" cellpadding="0" cellspacing="0" border="0"><tr>'
            '<td ${btnOutline ? '' : 'bgcolor="$bg" '}style="${btnOutline ? 'border:2px solid $bg;' : 'background:$bg;'}border-radius:${btnRadius}px;">'
            '<a href="${escapeHtml(url)}" target="_blank" style="display:inline-block;padding:13px 28px;font-family:$font;'
            'font-size:16px;font-weight:bold;color:${btnOutline ? bg : _onColor(bgInt)};text-decoration:none;">${escapeHtml(lbl)}</a>'
            '</td></tr></table></td></tr></table>');
        text.write('$lbl : $url\n\n');
        break;

      case StudioBlockType.image:
        final img = doc.images[b.get('imageId')];
        if (img == null || img.b64.isEmpty) {
          issues.add(StudioIssue('$label : aucune image choisie (le bloc est ignoré).'));
          break;
        }
        final alt = b.get('alt').trim();
        if (alt.isEmpty) {
          issues.add(StudioIssue('$label : pas de description (utile quand les images sont bloquées).'));
        }
        used[img.id] = img;
        final pct = int.tryParse(b.get('width', '100')) ?? 100;
        final widthPct = pct.clamp(20, 100);
        html.write('<table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0"><tr>'
            '<td align="${_align(b.get('align', 'center'))}" style="padding:8px 0;">'
            '<img src="cid:studio-${img.id}" alt="${escapeHtml(alt)}" width="${(536 * widthPct / 100).round()}" '
            'style="display:block;width:$widthPct%;max-width:100%;height:auto;border:0;'
            '${_align(b.get('align', 'center')) == 'center' ? 'margin:0 auto;' : ''}"></td></tr></table>');
        if (alt.isNotEmpty) text.write('[Image : $alt]\n\n');
        break;

      case StudioBlockType.divider:
        html.write('<table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0"><tr>'
            '<td style="padding:14px 0;"><div style="border-top:1px solid #d1d5db;font-size:0;line-height:0;">&nbsp;</div></td></tr></table>');
        text.write('----------\n\n');
        break;

      case StudioBlockType.spacer:
        final h = (int.tryParse(b.get('height', '24')) ?? 24).clamp(4, 120);
        html.write('<div style="height:${h}px;line-height:${h}px;font-size:0;">&nbsp;</div>');
        break;
    }
  }

  // Contrôle qualité (étape 1 : les essentiels).
  if (doc.subject.trim().isEmpty) {
    issues.insert(0, const StudioIssue('L\'objet du message est vide.', blocking: true));
  }
  if (doc.blocks.isEmpty || (textChars == 0 && used.isEmpty)) {
    issues.insert(0, const StudioIssue('Le courrier est vide : ajoutez au moins un bloc avec du contenu.', blocking: true));
  }
  if (textChars == 0 && used.isNotEmpty) {
    issues.add(const StudioIssue('Le courrier ne contient que des images, sans texte : cela favorise le classement en indésirable.'));
  }
  if (doc.subject.trim().length > 90) {
    issues.add(const StudioIssue('L\'objet est long (plus de 90 caractères) : il sera coupé sur téléphone.'));
  }
  final upper = doc.subject.replaceAll(RegExp(r'[^A-Za-zÀ-ÿ]'), '');
  if (upper.length > 8 && upper == upper.toUpperCase()) {
    issues.add(const StudioIssue('L\'objet est entièrement en majuscules : mauvais signe pour les filtres anti-spam.'));
  }
  // --- Contrôle qualité renforcé (avertissements : ils n'empêchent jamais l'envoi) ---
  final scanned = '${doc.subject}\n${text.toString()}'.toLowerCase();
  const spamWords = [
    'gratuit', 'gagnez', 'gagner de l\'argent', 'urgent', 'offre limitée', 'cliquez ici', '100%', 'sans engagement',
    'félicitations', 'vous avez gagné', 'free', 'winner', 'click here', 'act now', 'viagra', 'crédit rapide',
  ];
  final foundSpam = [for (final w in spamWords) if (scanned.contains(w)) w];
  if (foundSpam.isNotEmpty) {
    issues.add(StudioIssue('Mots souvent jugés suspects par les filtres anti-spam : ${foundSpam.take(4).map((w) => '« $w »').join(', ')}.'));
  }
  if (RegExp(r'[!?]{3,}').hasMatch(doc.subject) || RegExp(r'[€\$]{2,}').hasMatch(doc.subject)) {
    issues.add(const StudioIssue('L\'objet contient des signes répétés (!!!, ???, €€) : à éviter, les filtres anti-spam les repèrent.'));
  }
  for (final b in doc.blocks) {
    if (b.type == StudioBlockType.button && b.get('url').trim().toLowerCase().startsWith('http://')) {
      issues.add(StudioIssue('Le lien « ${b.get('url').trim()} » n\'est pas sécurisé (http) : préférez https://.'));
    }
  }
  final known = {'nom', 'email', 'entreprise'};
  final unknown = <String>{
    for (final m in RegExp(r'\{\{\s*([^{}]+?)\s*\}\}').allMatches('${doc.subject}\n${text.toString()}'))
      if (!known.contains(m.group(1)!.toLowerCase())) m.group(1)!,
  };
  if (unknown.isNotEmpty) {
    issues.add(StudioIssue('Champs de personnalisation non standard : ${unknown.take(4).map((u) => '{{$u}}').join(', ')}. '
        'Vérifiez qu\'ils existent dans « Champs perso », sinon ils resteront tels quels dans le message.'));
  }
  if (used.length >= 3 && textChars < 200) {
    issues.add(const StudioIssue('Beaucoup d\'images pour très peu de texte : ajoutez du texte, c\'est mieux pour la réception.'));
  }
  if (textChars > 0 && textChars < 25 && !doc.blocks.any((b) => b.type == StudioBlockType.button)) {
    issues.add(const StudioIssue('Le message est très court : un message trop bref est parfois pris pour un indésirable.'));
  }

  final imageBytes = used.values.fold<int>(0, (s, i) => s + i.approxBytes);
  if (imageBytes > 2 * 1024 * 1024) {
    issues.add(StudioIssue(
        'Les images pèsent ${(imageBytes / 1048576).toStringAsFixed(1)} Mo : trop lourd, le message risque d\'être refusé ou classé en indésirable.',
        blocking: true));
  }

  final pre = doc.preheader.trim();
  final page = StringBuffer()
    ..write('<!DOCTYPE html><html lang="fr"><head><meta charset="utf-8">'
        '<meta name="viewport" content="width=device-width,initial-scale=1">'
        '<meta name="x-apple-disable-message-reformatting">'
        '<title>${escapeHtml(doc.subject.trim())}</title></head>'
        '<body style="margin:0;padding:0;background:${_hex(doc.backgroundColor)};">')
    ..write(studioMarker);
  if (pre.isNotEmpty) {
    page.write('<div style="display:none;max-height:0;overflow:hidden;opacity:0;font-size:1px;line-height:1px;">'
        '${escapeHtml(pre)}</div>');
  }
  final showHeader = doc.brandHeader && useBrand;
  final showFooter = doc.brandFooter && useBrand;
  if ((doc.brandHeader || doc.brandFooter) && !useBrand) {
    issues.add(const StudioIssue('L\'identité visuelle est vide : renseignez-la (bouton « Identité visuelle ») pour afficher l\'en-tête et le pied de page.'));
  }

  final brandName = useBrand ? bd.companyName.trim() : '';
  final logo = useBrand ? bd.logo : null;
  final band = design?.headerBand ?? false;
  final bandBg = _hex(design?.bandColor ?? doc.accentColor);
  final bandInt = design?.bandColor ?? doc.accentColor;

  String headerRow() {
    final cells = StringBuffer();
    if (logo != null && logo.b64.isNotEmpty) {
      cells.write('<td style="padding-right:${brandName.isEmpty ? 0 : 12}px;"><img src="cid:studio-brand-logo" alt="${escapeHtml(brandName)}" height="40" '
          'style="display:block;height:40px;width:auto;border:0;"></td>');
    }
    if (brandName.isNotEmpty) {
      cells.write('<td style="font-family:$font;font-size:18px;font-weight:bold;color:${band ? _onColor(bandInt) : accent};">${escapeHtml(brandName)}</td>');
    }
    final inner = '<table role="presentation" cellpadding="0" cellspacing="0" border="0"><tr>$cells</tr></table>';
    return band
        ? '<tr><td bgcolor="$bandBg" style="background:$bandBg;padding:18px 32px;">$inner</td></tr>'
        : '<tr><td style="padding:22px 32px 0 32px;">$inner</td></tr>';
  }

  String footerRow() {
    final lines = <String>[
      if (brandName.isNotEmpty) '<b>${escapeHtml(brandName)}</b>',
      for (final l in bd.footerText.split(RegExp(r'\r?\n'))) if (l.trim().isNotEmpty) escapeHtml(l.trim()),
      if (bd.website.trim().isNotEmpty)
        studioIsSafeUrl(bd.website.trim())
            ? '<a href="${escapeHtml(bd.website.trim())}" style="color:$accent;text-decoration:none;">${escapeHtml(bd.website.trim().replaceFirst(RegExp(r'^https?://', caseSensitive: false), ''))}</a>'
            : escapeHtml(bd.website.trim()),
    ];
    return '<tr><td style="padding:16px 32px 22px 32px;border-top:1px solid #e5e7eb;font-family:$font;font-size:12px;line-height:1.6;color:#6b7280;">'
        '${lines.join('<br>')}</td></tr>';
  }

  page
    ..write('<table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0" bgcolor="${_hex(doc.backgroundColor)}">'
        '<tr><td align="center" style="padding:24px 12px;">'
        '<table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0" '
        'style="max-width:600px;background:#ffffff;border-radius:${cardRadius}px;">')
    ..write(showHeader ? headerRow() : '')
    ..write('<tr><td style="padding:28px 32px 24px 32px;">')
    ..write(html)
    ..write(studioSignatureSlot)
    ..write('</td></tr>')
    ..write(showFooter ? footerRow() : '')
    ..write('</table></td></tr></table></body></html>');

  final images = [
    for (final img in used.values)
      {'name': img.name, 'mime': img.mime, 'cid': 'studio-${img.id}', 'b64': img.b64},
    if (showHeader && logo != null && logo.b64.isNotEmpty)
      {'name': logo.name, 'mime': logo.mime, 'cid': 'studio-brand-logo', 'b64': logo.b64},
  ];
  if (showFooter) {
    text.write('\n${[
      if (brandName.isNotEmpty) brandName,
      ...bd.footerText.split(RegExp(r'\r?\n')).map((l) => l.trim()).where((l) => l.isNotEmpty),
      if (bd.website.trim().isNotEmpty) bd.website.trim(),
    ].join('\n')}\n');
  }

  var plain = text.toString().trim();
  if (plain.isEmpty) plain = doc.subject.trim();
  if (page.length > 100 * 1024) {
    issues.add(StudioIssue(
        'Le code du message dépasse 100 Ko (${(page.length / 1024).round()} Ko) : Gmail le coupera avec « Voir le message entier ». Raccourcissez le texte.'));
  }

  return StudioRender(html: page.toString(), text: plain, inlineImages: images, issues: issues);
}
