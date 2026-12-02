import 'dart:convert';
import 'dart:io';
import '../models/studio_brand.dart';
import '../models/studio_doc.dart';
import 'app_dirs.dart';

/// Enregistrement local des courriers du Studio E-mail (brouillons, avec leurs images).
class StudioStorage {
  static Future<void> _queue = Future.value();

  Future<File> _file() async {
    final dir = await getApplicationSupportDirectory();
    if (!await dir.exists()) await dir.create(recursive: true);
    return File('${dir.path}${Platform.pathSeparator}studio_docs.json');
  }

  Future<T> _locked<T>(Future<T> Function() action) {
    final result = _queue.then((_) => action());
    _queue = result.then<void>((_) {}, onError: (_) {});
    return result;
  }

  Future<List<StudioDoc>> _load() async {
    final file = await _file();
    if (!await file.exists()) return [];
    final raw = await file.readAsString();
    if (raw.trim().isEmpty) return [];
    try {
      final list = jsonDecode(raw) as List<dynamic>;
      return list.map((e) => StudioDoc.fromJson(e as Map<String, dynamic>)).toList();
    } catch (_) {
      // Fichier abîmé : on le met de côté pour ne pas le perdre, et on repart d'une liste vide.
      await file.copy('${file.path}.abime-${DateTime.now().millisecondsSinceEpoch}');
      return [];
    }
  }

  Future<void> _save(List<StudioDoc> docs) async {
    final file = await _file();
    final tmp = File('${file.path}.tmp');
    await tmp.writeAsString(jsonEncode(docs.map((d) => d.toJson()).toList()), flush: true);
    await tmp.rename(file.path);
  }

  Future<List<StudioDoc>> loadAll() => _locked(() async {
        final docs = await _load();
        docs.sort((a, b) => b.savedAt.compareTo(a.savedAt));
        return docs;
      });

  Future<void> upsert(StudioDoc doc) => _locked(() async {
        final docs = await _load();
        doc.savedAt = DateTime.now();
        final i = docs.indexWhere((d) => d.id == doc.id);
        if (i >= 0) {
          docs[i] = doc;
        } else {
          docs.add(doc);
        }
        await _save(docs);
      });

  Future<void> remove(String id) => _locked(() async {
        final docs = await _load();
        docs.removeWhere((d) => d.id == id);
        await _save(docs);
      });
}

/// Enregistrement local de l'identité visuelle permanente (logo, nom, pied de page…).
class StudioBrandStorage {
  Future<File> _file() async {
    final dir = await getApplicationSupportDirectory();
    if (!await dir.exists()) await dir.create(recursive: true);
    return File('${dir.path}${Platform.pathSeparator}studio_brand.json');
  }

  Future<StudioBrand> load() async {
    try {
      final file = await _file();
      if (!await file.exists()) return StudioBrand();
      return StudioBrand.fromJson(jsonDecode(await file.readAsString()) as Map<String, dynamic>);
    } catch (_) {
      return StudioBrand();
    }
  }

  Future<void> save(StudioBrand brand) async {
    final file = await _file();
    final tmp = File('${file.path}.tmp');
    await tmp.writeAsString(jsonEncode(brand.toJson()), flush: true);
    await tmp.rename(file.path);
  }
}
