import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'app_dirs.dart';
import 'campaign_recovery_service.dart';
import 'corrupt_file_guard.dart';

/// Une campagne d'envoi en masse programmée à une date précise.
/// Elle ne part que si le logiciel est ouvert à ce moment-là.
class ScheduledCampaign {
  final String id;
  final DateTime sendAt;
  final String label;
  final CampaignState state;

  ScheduledCampaign({required this.id, required this.sendAt, required this.label, required this.state});

  Map<String, dynamic> toJson() => {
        'id': id,
        'sendAt': sendAt.toIso8601String(),
        'label': label,
        'state': state.toJson(),
      };

  factory ScheduledCampaign.fromJson(Map<String, dynamic> j) => ScheduledCampaign(
        id: j['id'] as String,
        sendAt: DateTime.parse(j['sendAt'] as String),
        label: j['label'] as String,
        state: CampaignState.fromJson(Map<String, dynamic>.from(j['state'] as Map)),
      );
}

class ScheduledCampaignService {
  static Future<void> _queue = Future.value();

  Future<T> _locked<T>(Future<T> Function() action) {
    final completer = Completer<T>();
    _queue = _queue.then((_) async {
      try {
        completer.complete(await action());
      } catch (e, st) {
        completer.completeError(e, st);
      }
    });
    return completer.future;
  }

  Future<File> _file() async {
    final dir = await getApplicationSupportDirectory();
    if (!await dir.exists()) await dir.create(recursive: true);
    return File('${dir.path}${Platform.pathSeparator}scheduled_campaigns.json');
  }

  Future<List<ScheduledCampaign>> _read() async {
    try {
      final f = await _file();
      if (!await f.exists()) return [];
      final list = jsonDecode(await f.readAsString()) as List<dynamic>;
      // Une entrée abîmée est ignorée seule : les autres campagnes programmées ne sont pas perdues.
      final out = <ScheduledCampaign>[];
      for (final e in list) {
        try {
          out.add(ScheduledCampaign.fromJson(Map<String, dynamic>.from(e as Map)));
        } catch (_) {}
      }
      return out;
    } catch (e) {
      try {
        await quarantineCorruptFile(await _file(), e);
      } catch (_) {}
      return [];
    }
  }

  Future<void> _write(List<ScheduledCampaign> items) async {
    final f = await _file();
    await f.writeAsString(jsonEncode(items.map((e) => e.toJson()).toList()), flush: true);
  }

  Future<List<ScheduledCampaign>> loadAll() => _locked(() async {
        final items = await _read();
        items.sort((a, b) => a.sendAt.compareTo(b.sendAt));
        return items;
      });

  Future<void> add(ScheduledCampaign c) => _locked(() async {
        final items = await _read();
        items.add(c);
        await _write(items);
      });

  Future<void> remove(String id) => _locked(() async {
        final items = await _read();
        items.removeWhere((c) => c.id == id);
        await _write(items);
      });

  /// Campagnes dont l'heure est passée : retirées de la liste puis rendues pour lancement.
  Future<List<ScheduledCampaign>> takeDue() => _locked(() async {
        final items = await _read();
        final now = DateTime.now();
        final due = items.where((c) => !c.sendAt.isAfter(now)).toList();
        if (due.isNotEmpty) {
          items.removeWhere((c) => !c.sendAt.isAfter(now));
          await _write(items);
        }
        return due;
      });
}
