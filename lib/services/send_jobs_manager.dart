import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:wakelock_plus/wakelock_plus.dart';
import 'foreground_keepalive.dart';
import 'bulk_send_queue_service.dart';

class SendJob {
  final String id;
  final String label;
  final BulkSendQueueService queue;
  final DateTime startedAt;

  SendJob({required this.id, required this.label, required this.queue, required this.startedAt});
}

/// Garde la trace de tous les envois en masse en cours, même quand
/// l'utilisateur navigue ailleurs dans l'application. Chaque campagne
/// (par exemple une par compte) tourne indépendamment et reste
/// strictement séquentielle EN SON SEIN — seul le fait d'avoir
/// plusieurs campagnes différentes en parallèle est nouveau ici.
class SendJobsManager extends ChangeNotifier {
  SendJobsManager._();
  static final instance = SendJobsManager._();

  final List<SendJob> jobs = [];
  bool _awake = false;

  /// Tant qu'une campagne tourne, on empêche la mise en veille (PC et téléphone) :
  /// une veille interrompt l'envoi sans prévenir.
  @override
  void notifyListeners() {
    final shouldStayAwake = jobs.any((j) => j.queue.isRunning);
    final running = jobs.where((j) => j.queue.isRunning).toList();
    final progress = running.isEmpty
        ? ''
        : '${running.fold<int>(0, (n, j) => n + j.queue.sentCount)} envoyé(s) sur '
            '${running.fold<int>(0, (n, j) => n + j.queue.totalCount)}';
    if (shouldStayAwake != _awake) {
      _awake = shouldStayAwake;
      try {
        unawaited(shouldStayAwake ? WakelockPlus.enable() : WakelockPlus.disable());
        unawaited(shouldStayAwake ? ForegroundKeepAlive.start(progress) : ForegroundKeepAlive.stop());
      } catch (_) {}
    } else if (shouldStayAwake) {
      unawaited(ForegroundKeepAlive.update(progress));
    }
    super.notifyListeners();
  }

  void addJob(SendJob job) {
    jobs.add(job);
    notifyListeners();
    job.queue.addListener(notifyListeners);
  }

  void removeFinishedJobs() {
    for (final job in jobs.where((j) => !j.queue.isRunning)) {
      job.queue.removeListener(notifyListeners);
    }
    jobs.removeWhere((j) => !j.queue.isRunning);
    notifyListeners();
  }

  int get activeCount => jobs.where((j) => j.queue.isRunning).length;
}
