import 'dart:convert';
import 'dart:io';
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';

/// Un fichier gardé dans la bibliothèque de pièces jointes (copié dans le dossier de l'application).
class LibraryFile {
  final String id;
  final String name;
  final String path;
  final int size;
  final DateTime addedAt;

  LibraryFile({required this.id, required this.name, required this.path, required this.size, required this.addedAt});

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'path': path,
        'size': size,
        'addedAt': addedAt.toIso8601String(),
      };

  static LibraryFile fromJson(Map<String, dynamic> j) => LibraryFile(
        id: j['id'] as String,
        name: j['name'] as String,
        path: j['path'] as String,
        size: (j['size'] as num?)?.toInt() ?? 0,
        addedAt: DateTime.tryParse(j['addedAt'] as String? ?? '') ?? DateTime.now(),
      );
}

/// Bibliothèque de fichiers réutilisables (catalogue, tarifs…). Chaque fichier est copié :
/// si l'original est déplacé ou supprimé, la bibliothèque reste intacte.
class AttachmentLibrary {
  Future<Directory> _dir() async {
    final base = await getApplicationSupportDirectory();
    final d = Directory('${base.path}/bibliotheque');
    if (!await d.exists()) await d.create(recursive: true);
    return d;
  }

  Future<File> _index() async {
    final base = await getApplicationSupportDirectory();
    return File('${base.path}/attachment_library.json');
  }

  Future<List<LibraryFile>> loadAll() async {
    try {
      final f = await _index();
      if (!await f.exists()) return [];
      final list = jsonDecode(await f.readAsString()) as List<dynamic>;
      final items = list.map((e) => LibraryFile.fromJson(e as Map<String, dynamic>)).toList();
      items.sort((a, b) => b.addedAt.compareTo(a.addedAt));
      return items;
    } catch (_) {
      return [];
    }
  }

  Future<void> _save(List<LibraryFile> items) async {
    final f = await _index();
    await f.writeAsString(jsonEncode(items.map((e) => e.toJson()).toList()));
  }

  /// Copie [sourcePath] dans la bibliothèque. Lève une exception si la copie échoue.
  Future<LibraryFile> add(String sourcePath, String displayName) async {
    final src = File(sourcePath);
    if (!await src.exists()) throw FileSystemException('Fichier introuvable', sourcePath);
    final id = const Uuid().v4();
    final dir = await _dir();
    final safe = displayName.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
    final target = File('${dir.path}/${id}_$safe');
    await src.copy(target.path);
    final item = LibraryFile(
      id: id,
      name: displayName,
      path: target.path,
      size: await target.length(),
      addedAt: DateTime.now(),
    );
    final items = await loadAll();
    items.add(item);
    await _save(items);
    return item;
  }

  Future<void> remove(String id) async {
    final items = await loadAll();
    for (final it in items.where((e) => e.id == id)) {
      try {
        final f = File(it.path);
        if (await f.exists()) await f.delete();
      } catch (_) {
        // Le fichier copié n'a pas pu être supprimé : on retire quand même l'entrée.
      }
    }
    await _save(items.where((e) => e.id != id).toList());
  }
}
