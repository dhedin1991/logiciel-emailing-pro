import 'dart:io';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';

/// Android : maintient l'application vivante (service au premier plan avec
/// notification « Envoi en cours ») pendant une campagne, même écran verrouillé.
/// Sur les autres plateformes, ne fait rien. Toute erreur est ignorée : l'envoi
/// continue de fonctionner sans ce service.
class ForegroundKeepAlive {
  static bool _initialized = false;
  static bool _running = false;
  static DateTime _lastUpdate = DateTime.fromMillisecondsSinceEpoch(0);

  static void _init() {
    if (_initialized) return;
    FlutterForegroundTask.init(
      androidNotificationOptions: AndroidNotificationOptions(
        channelId: 'envoi_en_cours',
        channelName: 'Envoi en cours',
        channelDescription: 'Affichée pendant un envoi en masse pour qu\'il ne soit pas interrompu.',
        onlyAlertOnce: true,
      ),
      iosNotificationOptions: const IOSNotificationOptions(showNotification: false, playSound: false),
      foregroundTaskOptions: ForegroundTaskOptions(
        eventAction: ForegroundTaskEventAction.nothing(),
        autoRunOnBoot: false,
        allowWakeLock: true,
        allowWifiLock: true,
      ),
    );
    _initialized = true;
  }

  static Future<void> start(String text) async {
    if (!Platform.isAndroid || _running) return;
    try {
      _init();
      final permission = await FlutterForegroundTask.checkNotificationPermission();
      if (permission != NotificationPermission.granted) {
        await FlutterForegroundTask.requestNotificationPermission();
      }
      await FlutterForegroundTask.startService(
        serviceId: 4121,
        notificationTitle: 'Envoi en cours',
        notificationText: text,
      );
      _running = true;
    } catch (_) {}
  }

  /// Met à jour le texte de la notification (au plus toutes les 5 secondes).
  static Future<void> update(String text) async {
    if (!Platform.isAndroid || !_running) return;
    final now = DateTime.now();
    if (now.difference(_lastUpdate).inSeconds < 5) return;
    _lastUpdate = now;
    try {
      await FlutterForegroundTask.updateService(notificationTitle: 'Envoi en cours', notificationText: text);
    } catch (_) {}
  }

  static Future<void> stop() async {
    if (!Platform.isAndroid || !_running) return;
    _running = false;
    try {
      await FlutterForegroundTask.stopService();
    } catch (_) {}
  }
}
