import 'dart:convert';
import 'package:crypto/crypto.dart';

/// Résultat d'une fusion entre les données de cet appareil et celles du cloud.
class MergeOutcome {
  /// Liste fusionnée complète (à enregistrer ici et à envoyer au cloud).
  final List<Map<String, dynamic>> items;
  final int added;
  final int updated;
  final int removed;
  final int removedRemote;

  /// Non nul : la fusion a été arrêtée par sécurité (rien n'est modifié).
  final String? warning;

  const MergeOutcome({
    required this.items,
    this.added = 0,
    this.updated = 0,
    this.removed = 0,
    this.removedRemote = 0,
    this.warning,
  });

  bool get changedLocal => added + updated + removed > 0;
}

dynamic _canonical(dynamic v) {
  if (v is Map) {
    final keys = v.keys.map((k) => k.toString()).toList()..sort();
    return {for (final k in keys) k: _canonical(v[k])};
  }
  if (v is List) return v.map(_canonical).toList();
  return v;
}

/// Empreinte stable d'un élément (indépendante de l'ordre des champs).
String itemHash(Map<String, dynamic> item) =>
    sha1.convert(utf8.encode(jsonEncode(_canonical(item)))).toString();

/// Fusion à trois voies (appareil / cloud / dernière synchronisation) :
/// - ce qui est ajouté ou modifié d'un côté est repris de l'autre ;
/// - ce qui est supprimé d'un côté est supprimé de l'autre ;
/// - modifié ici ET supprimé là : l'élément modifié est conservé ;
/// - modifié des deux côtés : la version de cet appareil l'emporte.
/// Sans historique de synchronisation (première fois), c'est une simple réunion :
/// rien n'est jamais supprimé par erreur.
class SyncMerge {
  static MergeOutcome merge({
    required List<Map<String, dynamic>> local,
    required List<Map<String, dynamic>>? remote,
    required Map<String, String>? base,
    required String Function(Map<String, dynamic>) idOf,
    Map<String, dynamic> Function(Map<String, dynamic>)? normalize,
  }) {
    String hash(Map<String, dynamic> m) => itemHash(normalize == null ? m : normalize(m));

    final localMap = {for (final i in local) idOf(i): i};
    final remoteKnown = remote != null;
    final remoteMap = {for (final i in remote ?? const <Map<String, dynamic>>[]) idOf(i): i};
    final baseMap = base ?? const <String, String>{};

    final ids = <String>{...localMap.keys, ...remoteMap.keys, ...baseMap.keys};
    final result = <String, Map<String, dynamic>>{};

    for (final id in ids) {
      final l = localMap[id];
      final r = remoteMap[id];
      final b = baseMap[id];
      if (l == null && r == null) continue;

      if (b == null || !remoteKnown) {
        // Jamais synchronisé, ou cloud sans données : réunion, aucune suppression.
        if (l != null) {
          result[id] = l;
        } else if (r != null) {
          result[id] = r;
        }
        continue;
      }

      if (l != null && r != null) {
        final hl = hash(l);
        final hr = hash(r);
        if (hl == hr) {
          result[id] = l;
        } else if (hl != b && hr == b) {
          result[id] = l;
        } else if (hr != b && hl == b) {
          result[id] = r;
        } else {
          result[id] = l; // modifié des deux côtés : cet appareil l'emporte
        }
      } else if (l != null && r == null) {
        // supprimé sur le cloud : on garde seulement si modifié ici depuis
        if (hash(l) != b) result[id] = l;
      } else if (l == null && r != null) {
        // supprimé ici : on garde seulement si modifié sur le cloud depuis
        if (hash(r) != b) result[id] = r;
      }
    }

    var added = 0, updated = 0, removed = 0, removedRemote = 0;
    for (final id in result.keys) {
      final l = localMap[id];
      if (l == null) {
        added++;
      } else if (hash(l) != hash(result[id]!)) {
        updated++;
      }
    }
    for (final id in localMap.keys) {
      if (!result.containsKey(id)) removed++;
    }
    for (final id in remoteMap.keys) {
      if (!result.containsKey(id)) removedRemote++;
    }

    // Garde-fou : une suppression massive est presque toujours une erreur
    // (cloud vidé, fichier abîmé...). On s'arrête et on prévient.
    final baseCount = baseMap.length;
    final limit = baseCount < 20 ? 10 : baseCount ~/ 2;
    if (removed > limit) {
      return MergeOutcome(
        items: local,
        warning: '$removed éléments seraient supprimés sur cet appareil : synchronisation arrêtée par sécurité.',
      );
    }
    if (removedRemote > limit) {
      return MergeOutcome(
        items: local,
        warning: '$removedRemote éléments seraient supprimés sur le cloud : synchronisation arrêtée par sécurité.',
      );
    }

    return MergeOutcome(
      items: result.values.toList(),
      added: added,
      updated: updated,
      removed: removed,
      removedRemote: removedRemote,
    );
  }

  /// Empreintes de la liste fusionnée = nouvelle référence « dernière synchronisation ».
  static Map<String, String> baseOf(
    List<Map<String, dynamic>> items,
    String Function(Map<String, dynamic>) idOf, {
    Map<String, dynamic> Function(Map<String, dynamic>)? normalize,
  }) =>
      {for (final i in items) idOf(i): itemHash(normalize == null ? i : normalize(i))};
}

class DedupeResult {
  final List<Map<String, dynamic>> items;

  /// ancien identifiant -> identifiant conservé
  final Map<String, String> idMap;
  const DedupeResult(this.items, this.idMap);
}

bool _isEmptyValue(dynamic v) => v == null || (v is String && v.trim().isEmpty) || (v is List && v.isEmpty);

/// Fusionne les contacts qui ont la même adresse e-mail mais des identifiants différents
/// (cas typique après avoir ajouté le même contact sur deux appareils). Le survivant est
/// toujours celui dont l'identifiant est le plus petit : les deux appareils font le même choix.
DedupeResult dedupeContactsByEmail(List<Map<String, dynamic>> items) {
  final groups = <String, List<Map<String, dynamic>>>{};
  for (final i in items) {
    final key = ((i['email'] as String?) ?? '').trim().toLowerCase();
    groups.putIfAbsent(key.isEmpty ? '\u0000${i['id']}' : key, () => []).add(i);
  }
  final idMap = <String, String>{};
  final out = <Map<String, dynamic>>[];
  for (final group in groups.values) {
    if (group.length == 1) {
      out.add(group.first);
      continue;
    }
    group.sort((a, b) => (a['id'] as String).compareTo(b['id'] as String));
    final survivor = Map<String, dynamic>.from(group.first);
    for (final other in group.skip(1)) {
      idMap[other['id'] as String] = survivor['id'] as String;
      for (final e in other.entries) {
        if (e.key == 'id') continue;
        if (_isEmptyValue(survivor[e.key]) && !_isEmptyValue(e.value)) {
          survivor[e.key] = e.value;
        } else if (e.value is List && survivor[e.key] is List) {
          final merged = <dynamic>{...(survivor[e.key] as List), ...(e.value as List)}.toList();
          survivor[e.key] = merged;
        }
      }
    }
    out.add(survivor);
  }
  return DedupeResult(out, idMap);
}

/// Remplace dans les listes de contacts les identifiants fusionnés par celui conservé.
List<Map<String, dynamic>> remapListContactIds(List<Map<String, dynamic>> lists, Map<String, String> idMap) {
  if (idMap.isEmpty) return lists;
  return lists.map((l) {
    final ids = ((l['contactIds'] as List<dynamic>?) ?? const []).map((x) => idMap[x] ?? x as String).toSet().toList();
    return {...l, 'contactIds': ids};
  }).toList();
}
