import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

/// Réglages d'envoi enregistrés une fois pour toutes (Paramètres › Envoi) : ils servent de valeurs
/// de départ à chaque nouvelle campagne et à la protection des comptes.
class SendSettings extends ChangeNotifier {
  SendSettings._();
  static final SendSettings instance = SendSettings._();

  static const int defaultMinDelayMs = 1500;
  static const int defaultMaxDelayMs = 3000;
  static const int defaultMaxPerHour = 100;
  static const int defaultRetries = 1;
  static const int defaultDailyLimitGmail = 500;
  static const int defaultStopPercent = 95;

  int minDelayMs = defaultMinDelayMs;
  int maxDelayMs = defaultMaxDelayMs;
  int maxPerHour = defaultMaxPerHour;
  int maxRetries = defaultRetries;

  /// Pause plus longue toutes les [pauseEvery] adresses (0 = jamais).
  int pauseEvery = 0;
  int pauseSeconds = 30;

  /// Limite quotidienne par compte (0 = pas de limite). Gmail ≈ 500 mails/jour pour un compte gratuit.
  int dailyLimitGmail = defaultDailyLimitGmail;
  int dailyLimitOther = 0;

  /// La campagne s'arrête après N échecs d'affilée (0 = jamais) : un problème de compte ou de réseau
  /// ne doit pas continuer à consommer la liste.
  int failStreakStop = 5;

  /// La campagne s'arrête d'elle-même à ce pourcentage de la limite quotidienne.
  int stopPercent = defaultStopPercent;

  /// Pied de page « se désinscrire » ajouté aux envois en masse (désactivé par défaut).
  bool optOutFooter = false;
  String optOutText = 'Si vous ne souhaitez plus recevoir mes messages, répondez simplement « STOP » à cet e-mail.';

  /// Le texte du message part toujours en gras (la signature reste telle quelle).
  bool _boldBody = true;

  /// Sur Android le message part toujours en gras (pas de choix) ; sur Windows le réglage est libre.
  bool get boldBody => Platform.isAndroid ? true : _boldBody;
  set boldBody(bool v) => _boldBody = v;

  /// Espacement des lignes du message : 0 = serré, 1 = normal, 2 = aéré.
  int lineSpacing = 0;

  double get lineHeight => const [1.3, 1.5, 1.8][lineSpacing.clamp(0, 2)];

  /// Espace (px) entre deux paragraphes dans l'e-mail envoyé.
  int get paragraphGapPx => const [0, 6, 12][lineSpacing.clamp(0, 2)];

  bool _loaded = false;

  Future<File> _file() async {
    final dir = await getApplicationSupportDirectory();
    return File('${dir.path}/send_settings.json');
  }

  Future<void> load() async {
    if (_loaded) return;
    try {
      final f = await _file();
      if (await f.exists()) {
        final j = jsonDecode(await f.readAsString());
        if (j is Map) {
          int n(String k, int d) => (j[k] as num?)?.toInt() ?? d;
          minDelayMs = n('minDelayMs', minDelayMs);
          maxDelayMs = n('maxDelayMs', maxDelayMs);
          maxPerHour = n('maxPerHour', maxPerHour);
          maxRetries = n('maxRetries', maxRetries);
          pauseEvery = n('pauseEvery', pauseEvery);
          pauseSeconds = n('pauseSeconds', pauseSeconds);
          dailyLimitGmail = n('dailyLimitGmail', dailyLimitGmail);
          dailyLimitOther = n('dailyLimitOther', dailyLimitOther);
          stopPercent = n('stopPercent', stopPercent);
          failStreakStop = n('failStreakStop', failStreakStop);
          optOutFooter = j['optOutFooter'] == true;
          boldBody = j['boldBody'] != false;
          lineSpacing = n('lineSpacing', lineSpacing).clamp(0, 2);
          final t = j['optOutText'];
          if (t is String && t.trim().isNotEmpty) optOutText = t;
        }
      }
    } catch (_) {
      // Fichier illisible : valeurs par défaut.
    }
    _normalize();
    _loaded = true;
    notifyListeners();
  }

  void _normalize() {
    minDelayMs = minDelayMs.clamp(0, 600000);
    maxDelayMs = maxDelayMs.clamp(minDelayMs, 600000);
    maxPerHour = maxPerHour.clamp(0, 100000);
    maxRetries = maxRetries.clamp(0, 10);
    pauseEvery = pauseEvery.clamp(0, 100000);
    pauseSeconds = pauseSeconds.clamp(1, 3600);
    dailyLimitGmail = dailyLimitGmail.clamp(0, 1000000);
    dailyLimitOther = dailyLimitOther.clamp(0, 1000000);
    stopPercent = stopPercent.clamp(10, 100);
    failStreakStop = failStreakStop.clamp(0, 1000);
  }

  Future<void> save() async {
    _normalize();
    notifyListeners();
    try {
      final f = await _file();
      await f.writeAsString(jsonEncode({
        'minDelayMs': minDelayMs,
        'maxDelayMs': maxDelayMs,
        'maxPerHour': maxPerHour,
        'maxRetries': maxRetries,
        'pauseEvery': pauseEvery,
        'pauseSeconds': pauseSeconds,
        'dailyLimitGmail': dailyLimitGmail,
        'dailyLimitOther': dailyLimitOther,
        'stopPercent': stopPercent,
        'failStreakStop': failStreakStop,
        'optOutFooter': optOutFooter,
        'boldBody': boldBody,
        'lineSpacing': lineSpacing,
        'optOutText': optOutText,
      }));
    } catch (_) {
      // Non bloquant : les réglages restent valables jusqu'à la fermeture.
    }
  }

  Future<void> resetToDefaults() async {
    minDelayMs = defaultMinDelayMs;
    maxDelayMs = defaultMaxDelayMs;
    maxPerHour = defaultMaxPerHour;
    maxRetries = defaultRetries;
    pauseEvery = 0;
    pauseSeconds = 30;
    dailyLimitGmail = defaultDailyLimitGmail;
    dailyLimitOther = 0;
    stopPercent = defaultStopPercent;
    optOutFooter = false;
    boldBody = true;
    lineSpacing = 0;
    failStreakStop = 5;
    await save();
  }

  int dailyLimitFor(String provider) => provider == 'gmail' ? dailyLimitGmail : dailyLimitOther;
}
