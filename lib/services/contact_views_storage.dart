import 'dart:convert';
import 'dart:io';
import 'package:path_provider/path_provider.dart';
import 'corrupt_file_guard.dart';

/// Une « vue » enregistrée de la liste des contacts : recherche, filtres et tri.
class ContactView {
  final String name;
  final String query;
  final String? tag;
  final String? status;
  final String? country;
  final String? date;
  final String sortField;
  final bool ascending;

  const ContactView({
    required this.name,
    this.query = '',
    this.tag,
    this.status,
    this.country,
    this.date,
    this.sortField = 'name',
    this.ascending = true,
  });

  Map<String, dynamic> toJson() => {
        'name': name,
        'query': query,
        'tag': tag,
        'status': status,
        'country': country,
        'date': date,
        'sortField': sortField,
        'ascending': ascending,
      };

  factory ContactView.fromJson(Map<String, dynamic> j) => ContactView(
        name: (j['name'] as String?) ?? 'Vue',
        query: (j['query'] as String?) ?? '',
        tag: j['tag'] as String?,
        status: j['status'] as String?,
        country: j['country'] as String?,
        date: j['date'] as String?,
        sortField: (j['sortField'] as String?) ?? 'name',
        ascending: j['ascending'] != false,
      );
}

/// Enregistre les vues dans un petit fichier local (comme le thème).
class ContactViewsStorage {
  Future<File> _file() async {
    final dir = await getApplicationSupportDirectory();
    return File('${dir.path}/contact_views.json');
  }

  Future<List<ContactView>> load() async {
    try {
      final f = await _file();
      if (!await f.exists()) return [];
      final data = jsonDecode(await f.readAsString());
      if (data is! List) return [];
      return data.whereType<Map>().map((e) => ContactView.fromJson(Map<String, dynamic>.from(e))).toList();
    } catch (e) {
      try {
        await quarantineCorruptFile(await _file(), e);
      } catch (_) {}
      return [];
    }
  }

  Future<void> save(List<ContactView> views) async {
    try {
      final f = await _file();
      await f.writeAsString(jsonEncode(views.map((v) => v.toJson()).toList()));
    } catch (_) {}
  }
}
