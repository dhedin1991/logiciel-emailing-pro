import 'dart:convert';
import 'dart:io';
import 'package:path_provider/path_provider.dart';

/// Un test A/B sur l'objet : deux objets envoyés à deux moitiés tirées au hasard de la liste.
class AbTest {
  final String id;
  final DateTime createdAt;
  final String accountEmail;
  final String subjectA;
  final String subjectB;
  final List<String> emailsA;
  final List<String> emailsB;

  AbTest({
    required this.id,
    required this.createdAt,
    required this.accountEmail,
    required this.subjectA,
    required this.subjectB,
    required this.emailsA,
    required this.emailsB,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'createdAt': createdAt.toIso8601String(),
        'accountEmail': accountEmail,
        'subjectA': subjectA,
        'subjectB': subjectB,
        'emailsA': emailsA,
        'emailsB': emailsB,
      };

  factory AbTest.fromJson(Map<String, dynamic> j) => AbTest(
        id: j['id'] as String,
        createdAt: DateTime.parse(j['createdAt'] as String),
        accountEmail: j['accountEmail'] as String? ?? '',
        subjectA: j['subjectA'] as String? ?? '',
        subjectB: j['subjectB'] as String? ?? '',
        emailsA: ((j['emailsA'] as List<dynamic>?) ?? const []).cast<String>(),
        emailsB: ((j['emailsB'] as List<dynamic>?) ?? const []).cast<String>(),
      );
}

class AbTestStorage {
  Future<File> _file() async {
    final dir = await getApplicationSupportDirectory();
    return File('${dir.path}/ab_tests.json');
  }

  Future<List<AbTest>> loadAll() async {
    try {
      final f = await _file();
      if (!await f.exists()) return [];
      final data = jsonDecode(await f.readAsString());
      if (data is! List) return [];
      final tests = <AbTest>[];
      for (final e in data) {
        try {
          tests.add(AbTest.fromJson(e as Map<String, dynamic>));
        } catch (_) {}
      }
      tests.sort((a, b) => b.createdAt.compareTo(a.createdAt));
      return tests;
    } catch (_) {
      return [];
    }
  }

  Future<void> _writeAll(List<AbTest> tests) async {
    final f = await _file();
    await f.writeAsString(jsonEncode(tests.map((t) => t.toJson()).toList()));
  }

  Future<void> add(AbTest test) async {
    final all = await loadAll();
    all.insert(0, test);
    await _writeAll(all);
  }

  Future<void> remove(String id) async {
    final all = await loadAll();
    all.removeWhere((t) => t.id == id);
    await _writeAll(all);
  }
}
