import 'dart:convert';
import 'package:http/http.dart' as http;
import '../models/email_account.dart';
import 'account_storage.dart';
import 'gmail_auth_service.dart';

/// Petits outils pour lire la boîte Gmail du compte (lecture seule).
class GmailApi {
  static final _auth = GmailAuthService();
  static final _storage = AccountStorage();
  static final _emailRe = RegExp(r'[A-Za-z0-9._%+\-]+@[A-Za-z0-9\-]+(?:\.[A-Za-z0-9\-]+)*\.[A-Za-z]{2,}');

  static Future<Map<String, String>> headers(EmailAccount account) async {
    var acc = await _storage.freshest(account);
    if (acc.isAccessTokenExpired) {
      acc = await _auth.refreshAccessToken(acc);
      await _storage.addOrUpdateAccount(acc);
    }
    return {'Authorization': 'Bearer ${acc.accessToken}'};
  }

  /// Identifiants des messages correspondant à une recherche Gmail.
  static Future<List<String>> listMessageIds(Map<String, String> h, String query, {int max = 300}) async {
    final ids = <String>[];
    String? page;
    while (ids.length < max) {
      final uri = Uri.https('gmail.googleapis.com', '/gmail/v1/users/me/messages', {
        'q': query,
        'maxResults': '100',
        if (page != null) 'pageToken': page,
      });
      final resp = await http.get(uri, headers: h).timeout(const Duration(seconds: 30));
      if (resp.statusCode != 200) {
        throw Exception('Lecture de la boîte impossible (${resp.statusCode}). Si le message parle '
            'd\'autorisation, reconnectez le compte Gmail.');
      }
      final data = jsonDecode(resp.body) as Map<String, dynamic>;
      ids.addAll(((data['messages'] as List<dynamic>?) ?? []).map((m) => (m as Map<String, dynamic>)['id'] as String));
      page = data['nextPageToken'] as String?;
      if (page == null) break;
    }
    return ids.length > max ? ids.sublist(0, max) : ids;
  }

  /// En-têtes (From, Subject...) + aperçu d'un message.
  static Future<Map<String, dynamic>?> metadata(
    Map<String, String> h,
    String id, {
    List<String> wanted = const ['From', 'Subject'],
  }) async {
    final uri = Uri(
      scheme: 'https',
      host: 'gmail.googleapis.com',
      path: '/gmail/v1/users/me/messages/$id',
      queryParameters: {'format': 'metadata', 'metadataHeaders': wanted},
    );
    final resp = await http.get(uri, headers: h).timeout(const Duration(seconds: 30));
    if (resp.statusCode != 200) return null;
    return jsonDecode(resp.body) as Map<String, dynamic>;
  }

  /// Récupère les métadonnées de plusieurs messages, quelques-uns à la fois.
  static Future<List<Map<String, dynamic>>> metadataBatch(
    Map<String, String> h,
    List<String> ids, {
    List<String> wanted = const ['From', 'Subject'],
    int parallel = 8,
  }) async {
    final out = <Map<String, dynamic>>[];
    for (var i = 0; i < ids.length; i += parallel) {
      final chunk = ids.sublist(i, i + parallel > ids.length ? ids.length : i + parallel);
      final results = await Future.wait(chunk.map((id) => metadata(h, id, wanted: wanted)));
      out.addAll(results.whereType<Map<String, dynamic>>());
    }
    return out;
  }

  static String? headerValue(Map<String, dynamic> message, String name) {
    final hs = ((message['payload']?['headers'] as List<dynamic>?) ?? []).cast<Map<String, dynamic>>();
    for (final x in hs) {
      if ((x['name'] as String).toLowerCase() == name.toLowerCase()) return x['value'] as String?;
    }
    return null;
  }

  static String? extractEmail(String? from) => from == null ? null : _emailRe.firstMatch(from)?.group(0)?.toLowerCase();
}
