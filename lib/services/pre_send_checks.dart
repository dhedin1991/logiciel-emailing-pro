import 'dart:io';
import '../models/contact.dart';
import 'custom_fields.dart';

class PreSendIssue {
  final String message;
  final bool blocking;
  const PreSendIssue(this.message, {this.blocking = false});
}

/// Contrôles avant envoi : erreurs probables à corriger avant de partir.
class PreSendChecks {
  static const knownVariables = {'nom', 'email', 'entreprise'};
  static const gmailSafeAttachmentBytes = 18 * 1024 * 1024; // ~25 Mo une fois encodé
  static const heavyAttachmentBytes = 8 * 1024 * 1024;

  /// Domaines mal orthographiés fréquents -> domaine probable.
  static const _domainTypos = {
    'gmial.com': 'gmail.com', 'gmal.com': 'gmail.com', 'gmail.con': 'gmail.com', 'gnail.com': 'gmail.com',
    'gmail.fr': 'gmail.com', 'gamil.com': 'gmail.com', 'gmaill.com': 'gmail.com', 'gmail.co': 'gmail.com',
    'hotmal.com': 'hotmail.com', 'hotmail.con': 'hotmail.com', 'hotmial.com': 'hotmail.com', 'hotmai.com': 'hotmail.com',
    'yahooo.fr': 'yahoo.fr', 'yaho.fr': 'yahoo.fr', 'yahoo.con': 'yahoo.com', 'yahou.fr': 'yahoo.fr', 'yahoo.fe': 'yahoo.fr',
    'outlok.com': 'outlook.com', 'outlook.con': 'outlook.com', 'outloo.com': 'outlook.com',
    'orage.fr': 'orange.fr', 'orange.com.fr': 'orange.fr', 'wanadoo.com': 'wanadoo.fr', 'free.com': 'free.fr',
  };

  static Future<List<PreSendIssue>> run({
    required String subject,
    required String body,
    required List<String> attachmentPaths,
    required List<Contact> recipients,
    bool bulk = false,
  }) async {
    final issues = <PreSendIssue>[];
    final text = '$subject\n$body';
    final customNames = await CustomFields().load();

    // Pièces jointes : taille totale
    var total = 0;
    for (final path in attachmentPaths) {
      try {
        total += await File(path).length();
      } catch (_) {
        issues.add(PreSendIssue('Pièce jointe introuvable : ${path.split(Platform.pathSeparator).last}', blocking: true));
      }
    }
    if (total > gmailSafeAttachmentBytes) {
      issues.add(PreSendIssue(
        'Les pièces jointes pèsent ${(total / 1048576).toStringAsFixed(1)} Mo : Gmail refuse au-delà d\'environ 18 Mo '
        'de fichiers (25 Mo une fois encodés). Réduisez-les ou envoyez un lien.',
        blocking: true,
      ));
    } else if (total > heavyAttachmentBytes) {
      issues.add(PreSendIssue(
        'Pièces jointes lourdes (${(total / 1048576).toStringAsFixed(1)} Mo) : risque de lenteur et de classement en indésirable.',
      ));
    }

    // Mention d'une pièce jointe sans fichier
    final mentionsAttachment = RegExp(r'(ci[\s-]?joint|pi[eè]ce[s]? jointe|en annexe|attached|attachment|veuillez trouver)', caseSensitive: false);
    if (attachmentPaths.isEmpty && mentionsAttachment.hasMatch(text)) {
      issues.add(const PreSendIssue('Le message parle d\'une pièce jointe, mais aucun fichier n\'est joint.'));
    }

    // Variables
    final doubleBraces = RegExp(r'\{\{\s*([^{}]*?)\s*\}\}');
    final unknown = <String>{};
    for (final m in doubleBraces.allMatches(text)) {
      final name = (m.group(1) ?? '').toLowerCase();
      if (!knownVariables.contains(name) && !customNames.contains(name)) unknown.add(m.group(0)!);
    }
    if (unknown.isNotEmpty) {
      issues.add(PreSendIssue(
        'Variable(s) inconnue(s) : ${unknown.join(', ')}. Elles seraient envoyées telles quelles. '
        'Variables possibles : {{nom}}, {{email}}, {{entreprise}}${customNames.map((n) => ', {{$n}}').join()}.',
        blocking: true,
      ));
    }
    final singleBrace = RegExp(r'(?<!\{)\{(nom|email|entreprise)\}(?!\})', caseSensitive: false);
    if (singleBrace.hasMatch(text)) {
      issues.add(const PreSendIssue('Une variable est écrite avec une seule accolade (ex. {nom}) : '
          'elle ne sera pas remplacée. Écrivez {{nom}}.', blocking: true));
    }

    // Variables vides pour certains contacts
    if (recipients.isNotEmpty) {
      bool uses(String v) => RegExp('\\{\\{\\s*$v\\s*\\}\\}', caseSensitive: false).hasMatch(text);
      if (uses('nom')) {
        final n = recipients.where((c) => c.name.trim().isEmpty).length;
        if (n > 0) issues.add(PreSendIssue('$n contact(s) n\'ont pas de nom : « {{nom}} » restera vide pour eux.'));
      }
      for (final field in customNames) {
        if (!uses(field)) continue;
        final n = recipients.where((c) => (c.custom[field] ?? '').trim().isEmpty).length;
        if (n > 0) issues.add(PreSendIssue('$n contact(s) n\'ont pas de valeur pour « {{$field}} » : il restera vide pour eux.'));
      }
      if (uses('entreprise')) {
        final n = recipients.where((c) => c.company.trim().isEmpty).length;
        if (n > 0) issues.add(PreSendIssue('$n contact(s) n\'ont pas d\'entreprise : « {{entreprise}} » restera vide pour eux.'));
      }
    }

    // Fautes de frappe probables dans le domaine des adresses (ex. gmial.com)
    if (recipients.isNotEmpty) {
      final typos = <String>[];
      for (final c in recipients) {
        final at = c.email.lastIndexOf('@');
        if (at < 0) continue;
        final domain = c.email.substring(at + 1).trim().toLowerCase();
        if (_domainTypos.containsKey(domain)) typos.add('${c.email} (→ ${_domainTypos[domain]} ?)');
      }
      if (typos.isNotEmpty) {
        final shown = typos.take(5).join(', ');
        final more = typos.length > 5 ? ' et ${typos.length - 5} autre(s)' : '';
        issues.add(PreSendIssue(
          '${typos.length} adresse(s) ont probablement une faute dans le domaine : $shown$more. '
          'Le serveur peut accepter le message puis le refuser : corrigez-les avant l\'envoi.',
        ));
      }
    }

    // Objet
    final letters = subject.replaceAll(RegExp(r'[^A-Za-zÀ-ÿ]'), '');
    if (letters.length >= 6) {
      final upper = letters.replaceAll(RegExp(r'[^A-ZÀ-Þ]'), '').length;
      if (upper / letters.length > 0.7) {
        issues.add(const PreSendIssue('L\'objet est presque entièrement en MAJUSCULES : les filtres anti-spam n\'aiment pas.'));
      }
    }
    if (subject.trim().length > 90) {
      issues.add(const PreSendIssue('L\'objet est très long (plus de 90 caractères) : il sera coupé à l\'affichage.'));
    }
    if (RegExp(r'[!?]{3,}').hasMatch(subject)) {
      issues.add(const PreSendIssue('Plusieurs points d\'exclamation ou d\'interrogation de suite dans l\'objet : risque de spam.'));
    }

    // Contenu
    final links = RegExp(r'https?://', caseSensitive: false).allMatches(body).length;
    if (links > 3) {
      issues.add(PreSendIssue('$links liens dans le message : au-delà de 3, le risque de classement en spam augmente.'));
    }
    if (body.trim().length < 20) {
      issues.add(const PreSendIssue('Le message est très court.'));
    }

    issues.sort((a, b) => (b.blocking ? 1 : 0) - (a.blocking ? 1 : 0));
    return issues;
  }
}
