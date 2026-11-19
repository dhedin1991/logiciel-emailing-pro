import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Lit une liste JSON dans le coffre sécurisé sans jamais faire planter l'écran :
/// - délai maximal (le coffre peut rester bloqué) : l'erreur est remontée et l'écran propose « Réessayer » ;
/// - donnée illisible : une copie est gardée sous une autre clé (rien n'est perdu), on repart d'une liste vide ;
/// - un élément abîmé est ignoré, les autres sont conservés (une copie de l'original est gardée).
Future<List<T>> readSecureModels<T>(
  FlutterSecureStorage storage,
  String key,
  T Function(Map<String, dynamic>) fromJson,
) async {
  final raw = await storage.read(key: key).timeout(const Duration(seconds: 10));
  if (raw == null || raw.isEmpty) return <T>[];
  List<dynamic> list;
  try {
    final decoded = jsonDecode(raw);
    if (decoded is! List) throw const FormatException('liste attendue');
    list = decoded;
  } catch (e) {
    await _keepCopy(storage, key, raw, e);
    return <T>[];
  }
  final result = <T>[];
  var skipped = 0;
  for (final item in list) {
    try {
      result.add(fromJson(Map<String, dynamic>.from(item as Map)));
    } catch (_) {
      skipped++;
    }
  }
  if (skipped > 0) await _keepCopy(storage, key, raw, '$skipped élément(s) illisible(s)');
  return result;
}

Future<void> _keepCopy(FlutterSecureStorage storage, String key, String raw, Object error) async {
  debugPrint('Données "$key" abîmées ($error) : copie gardée.');
  try {
    // Une seule copie par clé : elle n'est écrasée que si le contenu change.
    final copyKey = '$key.copie-illisible';
    final existing = await storage.read(key: copyKey);
    if (existing != raw) await storage.write(key: copyKey, value: raw);
  } catch (_) {}
}
