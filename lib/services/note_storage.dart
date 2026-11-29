import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'app_dirs.dart';
import 'corrupt_file_guard.dart';

/// Une note libre du bloc-notes.
class Note {
  final String id;
  final String title;
  final String body;
  final bool pinned;
  final DateTime updatedAt;

  Note({required this.id, this.title = '', this.body = '', this.pinned = false, DateTime? updatedAt})
      : updatedAt = updatedAt ?? DateTime.now();

  Note copyWith({String? title, String? body, bool? pinned}) => Note(
        id: id,
        title: title ?? this.title,
        body: body ?? this.body,
        pinned: pinned ?? this.pinned,
        updatedAt: DateTime.now(),
      );

  /// Titre affiché : le titre saisi, sinon la première ligne du texte.
  String get displayTitle {
    if (title.trim().isNotEmpty) return title.trim();
    final first = body.trim().split('\n').first.trim();
    return first.isEmpty ? 'Note vide' : first;
  }

  bool matches(String q) {
    final n = q.trim().toLowerCase();
    return n.isEmpty || title.toLowerCase().contains(n) || body.toLowerCase().contains(n);
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'body': body,
        'pinned': pinned,
        'updatedAt': updatedAt.toIso8601String(),
      };

  static Note fromJson(Map<String, dynamic> j) => Note(
        id: j['id'] as String,
        title: j['title'] as String? ?? '',
        body: j['body'] as String? ?? '',
        pinned: j['pinned'] == true,
        updatedAt: DateTime.tryParse(j['updatedAt'] as String? ?? ''),
      );

  /// Épinglées d'abord, puis les plus récentes.
  static int compare(Note a, Note b) {
    if (a.pinned != b.pinned) return a.pinned ? -1 : 1;
    return b.updatedAt.compareTo(a.updatedAt);
  }
}

class NoteStorage {
  /// Change à chaque enregistrement (les écrans ouverts se rafraîchissent).
  static final ValueNotifier<int> changes = ValueNotifier<int>(0);

  Future<File> _file() async {
    final dir = await getApplicationSupportDirectory();
    return File('${dir.path}/notes.json');
  }

  Future<List<Note>> loadAll() async {
    final f = await _file();
    try {
      if (!await f.exists()) return [];
      final list = jsonDecode(await f.readAsString()) as List<dynamic>;
      final notes = list.map((e) => Note.fromJson(e as Map<String, dynamic>)).toList()..sort(Note.compare);
      return notes;
    } catch (e) {
      await quarantineCorruptFile(f, e);
      return [];
    }
  }

  Future<void> saveAll(List<Note> notes) async {
    final f = await _file();
    final tmp = File('${f.path}.tmp');
    // Écriture en deux temps : un arrêt brutal ne détruit jamais le fichier existant.
    await tmp.writeAsString(jsonEncode(notes.map((e) => e.toJson()).toList()), flush: true);
    await tmp.rename(f.path);
    changes.value++;
  }
}
