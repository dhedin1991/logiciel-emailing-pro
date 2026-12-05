import 'dart:convert';
import 'dart:io';
import 'package:csv/csv.dart';
import 'package:excel/excel.dart';
import 'package:uuid/uuid.dart';
import '../models/contact.dart';
import 'custom_fields.dart';

/// Une ligne du fichier qui n'a pas pu être importée, avec la raison.
class RejectedRow {
  final int line;
  final String value;
  final String reason;
  const RejectedRow(this.line, this.value, this.reason);
}

/// Résultat d'une lecture de fichier : contacts valides + lignes rejetées.
class ImportResult {
  final List<Contact> contacts;
  final List<RejectedRow> rejected;
  final int totalRows;
  const ImportResult({required this.contacts, required this.rejected, required this.totalRows});

  int get duplicatesInFile => rejected.where((r) => r.reason.startsWith('Doublon')).length;
}

/// Lit un fichier .csv, .xlsx ou .txt et en extrait les contacts.
///
/// Gère les particularités des fichiers créés avec Excel en français :
/// séparateur « ; » (ou virgule, tabulation), encodage UTF-8 ou ANSI
/// (accents), fins de ligne Windows. Chaque adresse est vérifiée ; les
/// lignes refusées sont listées avec la raison au lieu d'être importées
/// de travers.
class ContactImportService {
  final _uuid = const Uuid();

  /// Champs personnalisés connus pendant l'import (chargés avant la lecture du fichier).
  List<String> customFieldNames = const [];

  static final _emailRe = RegExp(r'^[A-Za-z0-9._%+\-]+@[A-Za-z0-9\-]+(\.[A-Za-z0-9\-]+)*\.[A-Za-z]{2,}$');
  static final _emailSearch = RegExp(r'[A-Za-z0-9._%+\-]+@[A-Za-z0-9\-]+(?:\.[A-Za-z0-9\-]+)*\.[A-Za-z]{2,}');

  /// Compatibilité : renvoie seulement les contacts valides.
  Future<List<Contact>> importFromFile(String path) async => (await importFromFileDetailed(path)).contacts;

  Future<ImportResult> importFromFileDetailed(String path) async {
    customFieldNames = await CustomFields().load();
    final extension = path.split('.').last.toLowerCase();
    if (extension == 'csv') return _fromCsv(path);
    if (extension == 'xlsx') return _fromExcel(path);
    if (extension == 'txt') return _fromTxt(path);
    throw Exception('Format non pris en charge. Utilisez un fichier .csv, .xlsx ou .txt.');
  }

  // ---------- lecture du texte (encodage) ----------

  Future<String> _readText(String path) async {
    var bytes = await File(path).readAsBytes();
    // UTF-16 (Excel « Texte Unicode »)
    if (bytes.length >= 2 && bytes[0] == 0xFF && bytes[1] == 0xFE) {
      final units = <int>[];
      for (var i = 2; i + 1 < bytes.length; i += 2) {
        units.add(bytes[i] | (bytes[i + 1] << 8));
      }
      return String.fromCharCodes(units);
    }
    // BOM UTF-8
    if (bytes.length >= 3 && bytes[0] == 0xEF && bytes[1] == 0xBB && bytes[2] == 0xBF) {
      bytes = bytes.sublist(3);
    }
    try {
      return utf8.decode(bytes);
    } on FormatException {
      // Fichier enregistré en ANSI (Windows) : les accents sont lus correctement ainsi.
      return latin1.decode(bytes);
    }
  }

  String _normalizeNewlines(String text) => text.replaceAll('\r\n', '\n').replaceAll('\r', '\n');

  // ---------- détection du séparateur ----------

  String _detectDelimiter(String text) {
    final lines = text.split('\n').where((l) => l.trim().isNotEmpty).take(8).toList();
    const candidates = [';', ',', '\t', '|'];
    var best = ',';
    var bestScore = 0;
    for (final c in candidates) {
      var score = 0;
      for (final line in lines) {
        var inQuotes = false;
        for (var i = 0; i < line.length; i++) {
          final ch = line[i];
          if (ch == '"') {
            inQuotes = !inQuotes;
          } else if (!inQuotes && ch == c) {
            score++;
          }
        }
      }
      if (score > bestScore) {
        bestScore = score;
        best = c;
      }
    }
    return best;
  }

  // ---------- formats ----------

  Future<ImportResult> _fromCsv(String path) async {
    final text = _normalizeNewlines(await _readText(path));
    final delimiter = _detectDelimiter(text);
    final rows = CsvToListConverter(fieldDelimiter: delimiter, eol: '\n', shouldParseNumbers: false).convert(text);
    return _rowsToResult(rows);
  }

  Future<ImportResult> _fromExcel(String path) async {
    final bytes = await File(path).readAsBytes();
    final workbook = Excel.decodeBytes(bytes);
    if (workbook.tables.isEmpty) return const ImportResult(contacts: [], rejected: [], totalRows: 0);
    final sheet = workbook.tables[workbook.tables.keys.first];
    if (sheet == null) return const ImportResult(contacts: [], rejected: [], totalRows: 0);
    final rows = sheet.rows.map((row) => row.map((cell) => cell?.value?.toString() ?? '').toList()).toList();
    return _rowsToResult(rows);
  }

  Future<ImportResult> _fromTxt(String path) async {
    final text = _normalizeNewlines(await _readText(path));
    final contacts = <Contact>[];
    final rejected = <RejectedRow>[];
    final seen = <String>{};
    var lineNo = 0;
    var total = 0;
    for (final raw in text.split('\n')) {
      lineNo++;
      final line = raw.trim();
      if (line.isEmpty) continue;
      total++;
      final match = _emailSearch.firstMatch(line);
      if (match == null) {
        rejected.add(RejectedRow(lineNo, line, 'Aucune adresse e-mail trouvée'));
        continue;
      }
      final email = match.group(0)!;
      final key = email.toLowerCase();
      if (!seen.add(key)) {
        rejected.add(RejectedRow(lineNo, email, 'Doublon dans le fichier'));
        continue;
      }
      final name = line
          .replaceFirst(email, '')
          .replaceAll(RegExp(r'[,;\t<>"|]'), ' ')
          .replaceAll(RegExp(r'\s+'), ' ')
          .trim();
      contacts.add(Contact(id: _uuid.v4(), name: name.isEmpty ? email.split('@').first : name, email: email));
    }
    return ImportResult(contacts: contacts, rejected: rejected, totalRows: total);
  }

  // ---------- tableau -> contacts ----------

  String _fold(String s) {
    const from = 'àâäáãåçéèêëíìîïñóòôöõúùûüýÿ';
    const to = 'aaaaaaceeeeiiiinooooouuuuyy';
    var out = s.trim().toLowerCase();
    for (var i = 0; i < from.length; i++) {
      out = out.replaceAll(from[i], to[i]);
    }
    return out;
  }

  String _cell(List<dynamic> row, int index) => index >= 0 && index < row.length ? row[index].toString().trim() : '';

  /// Nettoie une cellule d'adresse : « Nom <a@b.fr> », « mailto:a@b.fr », guillemets, espaces.
  String? _extractEmail(String raw) {
    var v = raw.trim().replaceAll('"', '');
    if (v.toLowerCase().startsWith('mailto:')) v = v.substring(7);
    final m = _emailSearch.firstMatch(v);
    if (m == null) return null;
    final email = m.group(0)!;
    return _emailRe.hasMatch(email) ? email : null;
  }

  ImportResult _rowsToResult(List<List<dynamic>> rows) {
    rows = rows.where((r) => r.any((c) => c.toString().trim().isNotEmpty)).toList();
    if (rows.isEmpty) return const ImportResult(contacts: [], rejected: [], totalRows: 0);

    final firstHasEmail = rows.first.any((c) => c.toString().contains('@'));
    final hasHeader = !firstHasEmail;
    final header = hasHeader ? rows.first.map((e) => _fold(e.toString())).toList() : <String>[];
    final dataRows = hasHeader ? rows.sublist(1) : rows;

    int findHeader(bool Function(String h) test, {Set<int> exclude = const {}}) {
      for (var i = 0; i < header.length; i++) {
        if (!exclude.contains(i) && test(header[i])) return i;
      }
      return -1;
    }

    var emailIdx = findHeader((h) => h.contains('mail') || h.contains('courriel'));
    if (emailIdx == -1) {
      // Pas d'en-tête reconnu : on prend la colonne qui contient le plus d'adresses valides.
      final width = dataRows.fold<int>(0, (m, r) => r.length > m ? r.length : m);
      var bestCol = -1;
      var bestCount = 0;
      for (var c = 0; c < width; c++) {
        var count = 0;
        for (final r in dataRows.take(100)) {
          if (_extractEmail(_cell(r, c)) != null) count++;
        }
        if (count > bestCount) {
          bestCount = count;
          bestCol = c;
        }
      }
      emailIdx = bestCol;
    }
    if (emailIdx == -1) {
      throw Exception('Aucune colonne d\'adresses e-mail trouvée dans le fichier.');
    }

    final used = {emailIdx};
    final firstNameIdx = findHeader((h) => h.contains('prenom') || h.contains('first'), exclude: used);
    if (firstNameIdx != -1) used.add(firstNameIdx);
    final nameIdx = findHeader((h) => h == 'nom' || h.startsWith('nom ') || h.contains('name') || h == 'contact' || h.contains('nom'), exclude: used);
    if (nameIdx != -1) used.add(nameIdx);
    final companyIdx = findHeader((h) => h.contains('entreprise') || h.contains('societe') || h.contains('company') || h.contains('organisation'), exclude: used);
    final phoneIdx = findHeader((h) => h.contains('tel') || h.contains('phone') || h.contains('mobile'), exclude: used);
    // Colonnes dont l'en-tête correspond à un champ personnalisé (ville, secteur…).
    final customColumns = <String, int>{};
    for (final field in customFieldNames) {
      final idx = findHeader((h) => CustomFields.normalize(h) == field, exclude: used);
      if (idx != -1) {
        customColumns[field] = idx;
        used.add(idx);
      }
    }

    final contacts = <Contact>[];
    final rejected = <RejectedRow>[];
    final seen = <String>{};
    final offset = hasHeader ? 2 : 1; // numéro de ligne affiché comme dans Excel
    for (var i = 0; i < dataRows.length; i++) {
      final row = dataRows[i];
      final lineNo = i + offset;
      final rawEmail = _cell(row, emailIdx);
      if (rawEmail.isEmpty) {
        rejected.add(RejectedRow(lineNo, '(vide)', 'Adresse e-mail manquante'));
        continue;
      }
      final email = _extractEmail(rawEmail);
      if (email == null) {
        rejected.add(RejectedRow(lineNo, rawEmail, 'Adresse e-mail invalide'));
        continue;
      }
      if (!seen.add(email.toLowerCase())) {
        rejected.add(RejectedRow(lineNo, email, 'Doublon dans le fichier'));
        continue;
      }
      final first = _cell(row, firstNameIdx);
      final last = _cell(row, nameIdx);
      var name = [first, last].where((p) => p.isNotEmpty).join(' ');
      if (name.isEmpty) name = email.split('@').first;
      contacts.add(Contact(
        id: _uuid.v4(),
        name: name,
        email: email,
        company: _cell(row, companyIdx),
        phone: _cell(row, phoneIdx),
        custom: {
          for (final e in customColumns.entries)
            if (_cell(row, e.value).isNotEmpty) e.key: _cell(row, e.value),
        },
      ));
    }
    return ImportResult(contacts: contacts, rejected: rejected, totalRows: dataRows.length);
  }
}
