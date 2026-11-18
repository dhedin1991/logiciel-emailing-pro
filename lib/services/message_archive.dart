import 'dart:convert';
import 'dart:io';
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';
import 'corrupt_file_guard.dart';

/// Un message tel qu'il a été écrit (avant personnalisation), gardé une seule fois par envoi
/// ou par campagne. Sert à réutiliser un message et à chercher dans le texte envoyé.
class ArchivedMessage {
  final String id;
  final String subject;
  final String body;
  final String? deltaJson;
  final String accountEmail;
  final DateTime sentAt;
  final int recipientCount;

  ArchivedMessage({
    required this.id,
    required this.subject,
    required this.body,
    this.deltaJson,
    required this.accountEmail,
    required this.sentAt,
    required this.recipientCount,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'subject': subject,
        'body': body,
        'deltaJson': deltaJson,
        'accountEmail': accountEmail,
        'sentAt': sentAt.toIso8601String(),
        'recipientCount': recipientCount,
      };

  static ArchivedMessage fromJson(Map<String, dynamic> j) => ArchivedMessage(
        id: j['id'] as String,
        subject: j['subject'] as String? ?? '',
        body: j['body'] as String? ?? '',
        deltaJson: j['deltaJson'] as String?,
        accountEmail: j['accountEmail'] as String? ?? '',
        sentAt: DateTime.tryParse(j['sentAt'] as String? ?? '') ?? DateTime.now(),
        recipientCount: (j['recipientCount'] as num?)?.toInt() ?? 1,
      );
}

class MessageArchive {
  static const int maxMessages = 300;
  static Future<void> _queue = Future.value();

  Future<T> _locked<T>(Future<T> Function() action) {
    final result = _queue.then((_) => action());
    _queue = result.then((_) {}, onError: (_) {});
    return result;
  }

  Future<File> _file() async {
    final dir = await getApplicationSupportDirectory();
    return File('${dir.path}/message_archive.json');
  }

  Future<List<ArchivedMessage>> _read() async {
    final f = await _file();
    try {
      if (!await f.exists()) return [];
      final list = jsonDecode(await f.readAsString()) as List<dynamic>;
      return list.map((e) => ArchivedMessage.fromJson(e as Map<String, dynamic>)).toList();
    } catch (e) {
      await quarantineCorruptFile(f, e);
      return [];
    }
  }

  /// Tous les messages gardés, par identifiant.
  Future<Map<String, ArchivedMessage>> loadMap() => _locked(() async {
        return {for (final m in await _read()) m.id: m};
      });

  /// Garde un message et retourne son identifiant (à mémoriser dans l'historique).
  /// Ne lève jamais d'exception : l'archive ne doit jamais empêcher un envoi.
  Future<String?> add({
    required String subject,
    required String body,
    String? deltaJson,
    required String accountEmail,
    required int recipientCount,
  }) async {
    try {
      return await _locked(() async {
        final items = await _read();
        final id = const Uuid().v4();
        items.add(ArchivedMessage(
          id: id,
          subject: subject,
          body: body,
          deltaJson: deltaJson,
          accountEmail: accountEmail,
          sentAt: DateTime.now(),
          recipientCount: recipientCount,
        ));
        final kept = items.length > maxMessages ? items.sublist(items.length - maxMessages) : items;
        final f = await _file();
        await f.writeAsString(jsonEncode(kept.map((e) => e.toJson()).toList()));
        return id;
      });
    } catch (_) {
      return null;
    }
  }
}
