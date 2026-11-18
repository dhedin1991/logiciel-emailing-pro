import 'dart:convert';
import 'dart:io';
import 'package:path_provider/path_provider.dart';
import 'corrupt_file_guard.dart';

/// Une note ou une date clé (anniversaire, échéance, « rappeler jeudi »).
class Reminder {
  final String id;
  final String title;
  final String note;
  final DateTime? due;
  final String contactEmail;
  final bool done;

  Reminder({
    required this.id,
    required this.title,
    this.note = '',
    this.due,
    this.contactEmail = '',
    this.done = false,
  });

  Reminder copyWith({String? title, String? note, DateTime? due, bool clearDue = false, String? contactEmail, bool? done}) =>
      Reminder(
        id: id,
        title: title ?? this.title,
        note: note ?? this.note,
        due: clearDue ? null : (due ?? this.due),
        contactEmail: contactEmail ?? this.contactEmail,
        done: done ?? this.done,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'note': note,
        'due': due?.toIso8601String(),
        'contactEmail': contactEmail,
        'done': done,
      };

  static Reminder fromJson(Map<String, dynamic> j) => Reminder(
        id: j['id'] as String,
        title: j['title'] as String? ?? '',
        note: j['note'] as String? ?? '',
        due: j['due'] == null ? null : DateTime.tryParse(j['due'] as String),
        contactEmail: j['contactEmail'] as String? ?? '',
        done: j['done'] == true,
      );
}

class ReminderStorage {
  Future<File> _file() async {
    final dir = await getApplicationSupportDirectory();
    return File('${dir.path}/reminders.json');
  }

  Future<List<Reminder>> loadAll() async {
    final f = await _file();
    try {
      if (!await f.exists()) return [];
      final list = jsonDecode(await f.readAsString()) as List<dynamic>;
      return list.map((e) => Reminder.fromJson(e as Map<String, dynamic>)).toList();
    } catch (e) {
      await quarantineCorruptFile(f, e);
      return [];
    }
  }

  Future<void> saveAll(List<Reminder> items) async {
    final f = await _file();
    await f.writeAsString(jsonEncode(items.map((e) => e.toJson()).toList()));
  }

  /// Rappels non terminés dont la date est aujourd'hui ou déjà passée.
  Future<List<Reminder>> dueNow() async {
    final now = DateTime.now();
    final endOfToday = DateTime(now.year, now.month, now.day, 23, 59, 59);
    final all = await loadAll();
    return all.where((r) => !r.done && r.due != null && !r.due!.isAfter(endOfToday)).toList();
  }
}
