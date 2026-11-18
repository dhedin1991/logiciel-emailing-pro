import 'dart:convert';
import 'dart:io';
import 'package:path_provider/path_provider.dart';
import 'signature_renderer.dart' show escapeHtml;

/// Champs personnalisés définis par l'utilisateur (ville, secteur…). Chaque contact peut
/// avoir une valeur par champ ; le message l'utilise avec {{nom_du_champ}}.
class CustomFields {
  /// Noms réservés : déjà utilisés par l'application.
  static const reserved = {'nom', 'email', 'entreprise'};

  /// Met un nom au format utilisable dans {{ }} : minuscules, sans accents, chiffres et
  /// tiret bas uniquement. Retourne '' si rien d'exploitable ne reste.
  static String normalize(String input) {
    const from = 'àâäáãåçéèêëíìîïñóòôöõúùûüýÿ';
    const to = 'aaaaaaceeeeiiiinooooouuuuyy';
    final lower = input.trim().toLowerCase();
    final b = StringBuffer();
    for (final ch in lower.split('')) {
      final i = from.indexOf(ch);
      b.write(i >= 0 ? to[i] : ch);
    }
    return b
        .toString()
        .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
        .replaceAll(RegExp(r'^_+|_+$'), '');
  }

  Future<File> _file() async {
    final dir = await getApplicationSupportDirectory();
    return File('${dir.path}/custom_fields.json');
  }

  Future<List<String>> load() async {
    try {
      final f = await _file();
      if (!await f.exists()) return [];
      return (jsonDecode(await f.readAsString()) as List<dynamic>).cast<String>();
    } catch (_) {
      return [];
    }
  }

  Future<void> _save(List<String> names) async {
    final f = await _file();
    await f.writeAsString(jsonEncode(names));
  }

  /// Ajoute un champ. Retourne un message d'erreur, ou null si c'est fait.
  Future<String?> add(String rawName) async {
    final name = normalize(rawName);
    if (name.isEmpty) return 'Nom invalide : utilisez des lettres ou des chiffres.';
    if (reserved.contains(name)) return '« $name » est déjà utilisé par l\'application.';
    final names = await load();
    if (names.contains(name)) return 'Ce champ existe déjà.';
    names.add(name);
    await _save(names);
    return null;
  }

  Future<void> remove(String name) async {
    final names = await load();
    names.remove(name);
    await _save(names);
  }
}

/// Remplace {{champ}} par la valeur du contact pour chaque champ personnalisé renseigné.
/// Un champ sans valeur est remplacé par du vide.
String applyCustomFields(String text, Map<String, String> values, {bool html = false}) {
  var out = text;
  values.forEach((key, value) {
    out = out.replaceAll('{{$key}}', html ? escapeHtml(value) : value);
  });
  return out;
}
