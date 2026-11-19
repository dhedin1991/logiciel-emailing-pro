import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:path_provider/path_provider.dart';
import '../models/sent_email_log.dart';
import 'trash_service.dart';

/// Historique des envois, stocké dans un fichier (une ligne JSON par envoi).
///
/// Avant : tout l'historique (500 entrées) était relu, décodé puis réécrit
/// dans le coffre sécurisé À CHAQUE e-mail, et deux campagnes en parallèle
/// pouvaient s'écraser mutuellement. Maintenant : ajout d'une seule ligne
/// (rapide), file d'attente interne pour que les écritures ne se chevauchent
/// jamais, et capacité largement supérieure (le compteur journalier Gmail
/// reste exact).
class HistoryStorage {
  static const _legacyKey = 'sent_email_history';
  static const _fileName = 'sent_email_history.jsonl';
  static const _maxEntries = 20000;
  static const _compactThreshold = 25000;

  static Future<void> _queue = Future.value();
  static bool _migrated = false;

  /// Historique complet en mémoire (le plus récent en premier). Il est lu et décodé UNE SEULE FOIS
  /// (hors de l'écran, dans un processus séparé), puis tenu à jour à chaque ajout. Avant, chaque
  /// e-mail envoyé et chaque écran relisaient et décodaient tout le fichier sur le fil principal,
  /// ce qui figeait l'application (écrans vides, lenteur) dès que l'historique grossissait.
  static List<SentEmailLog>? _cache;

  /// Incrémenté à chaque changement de l'historique : les écrans s'actualisent seuls.
  static final ValueNotifier<int> changes = ValueNotifier<int>(0);

  @visibleForTesting
  static void resetCacheForTests() {
    _cache = null;
    _migrated = false;
  }

  final _secure = const FlutterSecureStorage();

  /// Exécute [action] après toutes les opérations précédentes (verrou).
  Future<T> _locked<T>(Future<T> Function() action) {
    final completer = Completer<T>();
    _queue = _queue.then((_) async {
      try {
        completer.complete(await action().timeout(const Duration(seconds: 40)));
      } catch (e, st) {
        completer.completeError(e, st);
      }
    });
    return completer.future;
  }

  Future<File> _file() async {
    final dir = await getApplicationSupportDirectory();
    if (!await dir.exists()) await dir.create(recursive: true);
    return File('${dir.path}${Platform.pathSeparator}$_fileName');
  }

  /// Reprend l'ancien historique du coffre sécurisé (une seule fois).
  Future<void> _migrateIfNeeded(File file) async {
    if (_migrated) return;
    _migrated = true;
    final marker = File('${file.path}.migre');
    try {
      // Déjà fait une fois : on ne touche plus jamais au coffre sécurisé (lecture parfois très lente ou bloquée).
      if (await marker.exists()) return;
    } catch (_) {}
    try {
      final raw = await _secure.read(key: _legacyKey).timeout(const Duration(seconds: 5));
      try {
        await marker.writeAsString('1');
      } catch (_) {}
      if (raw == null || raw.isEmpty) return;
      final list = (jsonDecode(raw) as List<dynamic>)
          .map((e) => SentEmailLog.fromJson(e as Map<String, dynamic>))
          .toList()
          .reversed; // ancien format : plus récent en premier
      final existing = await file.exists() ? await file.readAsString() : '';
      final buffer = StringBuffer();
      for (final e in list) {
        buffer.writeln(jsonEncode(e.toJson()));
      }
      await file.writeAsString('$buffer$existing');
      await _secure.delete(key: _legacyKey);
    } catch (_) {
      // Migration impossible (coffre bloqué ou illisible) : on n'insiste plus, plutôt que de bloquer l'application à chaque démarrage.
      try {
        await marker.writeAsString('1');
      } catch (_) {}
    }
  }

  static List<SentEmailLog> _parse(List<String> lines) {
    final result = <SentEmailLog>[];
    for (final line in lines) {
      if (line.trim().isEmpty) continue;
      try {
        result.add(SentEmailLog.fromJson(jsonDecode(line) as Map<String, dynamic>));
      } catch (_) {
        // Ligne abîmée (arrêt brutal pendant l'écriture) : ignorée.
      }
    }
    return result;
  }

  /// Toutes les entrées, la plus récente en premier (copie : l'appelant peut la modifier).
  Future<List<SentEmailLog>> loadAll() => _locked(() async => List.of(await _entries()));

  /// Entrées d'aujourd'hui seulement (très rapide : sert au compteur et à la règle anti-doublon).
  Future<List<SentEmailLog>> loadToday() => _locked(() async {
        final all = await _entries();
        final now = DateTime.now();
        final start = DateTime(now.year, now.month, now.day);
        final result = <SentEmailLog>[];
        for (final e in all) {
          if (e.sentAt.isBefore(start)) break; // trié du plus récent au plus ancien
          result.add(e);
        }
        return result;
      });

  /// À appeler dans le verrou.
  Future<List<SentEmailLog>> _entries() async {
    final cached = _cache;
    if (cached != null) return cached;
    final file = await _file();
    await _migrateIfNeeded(file);
    if (!await file.exists()) return _cache = <SentEmailLog>[];
    var lineCount = 0;
    List<SentEmailLog> entries;
    try {
      // Lecture + décodage dans un processus séparé : l'écran ne se fige pas.
      final res = await compute(_readAndParse, file.path);
      entries = res.entries;
      lineCount = res.lineCount;
    } catch (_) {
      final lines = await file.readAsLines();
      lineCount = lines.length;
      entries = _parse(lines)..sort((a, b) => b.sentAt.compareTo(a.sentAt));
    }
    if (lineCount > _compactThreshold) {
      entries = entries.sublist(0, _maxEntries);
      await _writeAll(file, entries.reversed.toList());
    }
    return _cache = entries;
  }

  Future<void> _writeAll(File file, List<SentEmailLog> oldestFirst) async {
    final buffer = StringBuffer();
    for (final e in oldestFirst) {
      buffer.writeln(jsonEncode(e.toJson()));
    }
    await file.writeAsString(buffer.toString(), flush: true);
  }

  /// Ajoute une entrée. Ne lève jamais d'erreur : un problème d'historique ne
  /// doit JAMAIS faire croire qu'un e-mail n'est pas parti (ni le faire renvoyer).
  Future<void> add(SentEmailLog entry) => _locked(() async {
        try {
          final file = await _file();
          await _migrateIfNeeded(file);
          await file.writeAsString('${jsonEncode(entry.toJson())}\n',
              mode: FileMode.append, flush: true);
          final cached = _cache;
          if (cached != null) {
            final idx = cached.indexWhere((e) => !e.sentAt.isAfter(entry.sentAt));
            cached.insert(idx < 0 ? cached.length : idx, entry);
          }
        } catch (_) {}
        _notifyChanged();
      });

  /// Nombre d'envois réussis aujourd'hui par ce compte (compteur exact,
  /// non limité aux dernières entrées affichées).
  Future<int> countSuccessToday(String accountEmail) async {
    final today = await loadToday();
    return today.where((e) => e.success && e.accountEmail == accountEmail).length;
  }

  static void _notifyChanged() => changes.value++;

  Future<void> clearAll() => _locked(() async {
        final file = await _file();
        if (await file.exists()) {
          // Les 1 000 entrées les plus récentes vont dans la corbeille.
          final entries = _parse(await file.readAsLines());
          final recent = entries.length > 1000 ? entries.sublist(entries.length - 1000) : entries;
          if (recent.isNotEmpty) {
            await TrashService.instance.add(
              type: 'history',
              label: '${recent.length} entrées d\'historique',
              payloads: recent.map((e) => e.toJson()).toList(),
            );
          }
          await file.delete();
        }
        _cache = <SentEmailLog>[];
        try {
          await _secure.delete(key: _legacyKey).timeout(const Duration(seconds: 5));
        } catch (_) {}
        _notifyChanged();
      });

  Future<void> removeEntries(Set<String> ids) => _locked(() async {
        final file = await _file();
        await _migrateIfNeeded(file);
        if (!await file.exists()) return;
        final entries = _parse(await file.readAsLines());
        final removed = entries.where((e) => ids.contains(e.id)).toList();
        entries.removeWhere((e) => ids.contains(e.id));
        await _writeAll(file, entries);
        _cache = null; // rechargé au prochain besoin
        _notifyChanged();
        if (removed.isNotEmpty) {
          await TrashService.instance.add(
            type: 'history',
            label: removed.length == 1
                ? 'Envoi à ${removed.first.to}'
                : '${removed.length} entrées d\'historique',
            payloads: removed.map((e) => e.toJson()).toList(),
          );
        }
      });
}

class _ParsedHistory {
  final List<SentEmailLog> entries;
  final int lineCount;
  _ParsedHistory(this.entries, this.lineCount);
}

/// Exécuté dans un processus séparé (compute).
_ParsedHistory _readAndParse(String path) {
  final lines = File(path).readAsLinesSync();
  final result = <SentEmailLog>[];
  for (final line in lines) {
    if (line.trim().isEmpty) continue;
    try {
      result.add(SentEmailLog.fromJson(jsonDecode(line) as Map<String, dynamic>));
    } catch (_) {}
  }
  result.sort((a, b) => b.sentAt.compareTo(a.sentAt));
  return _ParsedHistory(result, lines.length);
}
