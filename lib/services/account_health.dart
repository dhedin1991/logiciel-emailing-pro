import 'dart:async';
import 'package:flutter/foundation.dart';
import 'account_storage.dart';
import 'gmail_auth_service.dart';

/// Suit les comptes Gmail dont la connexion a expiré (Google a révoqué le jeton) pour afficher
/// un bandeau « Reconnecter » dès que c'est détecté, au lieu d'attendre une erreur à l'envoi.
class AccountHealth {
  AccountHealth._();

  static final ValueNotifier<Set<String>> expired = ValueNotifier<Set<String>>(<String>{});
  static Timer? _timer;

  static void markExpired(String email) {
    if (!expired.value.contains(email)) expired.value = {...expired.value, email};
  }

  static void markOk(String email) {
    if (expired.value.contains(email)) {
      expired.value = expired.value.where((e) => e != email).toSet();
    }
  }

  /// Vérifie les comptes Gmail dont le jeton d'accès est périmé en tentant de le renouveler.
  static Future<void> check() async {
    try {
      final storage = AccountStorage();
      final auth = GmailAuthService();
      for (final account in await storage.loadAccounts()) {
        if (account.provider != 'gmail') continue;
        if (!account.isAccessTokenExpired) continue;
        try {
          final renewed = await auth.refreshAccessToken(account);
          await storage.addOrUpdateAccount(renewed);
          markOk(account.email);
        } on GmailReauthRequiredException {
          markExpired(account.email);
        } catch (_) {
          // Réseau indisponible : on ne conclut rien.
        }
      }
    } catch (_) {
      // Lecture des comptes impossible : on réessaiera au prochain passage.
    }
  }

  /// Contrôle au démarrage puis toutes les 20 minutes.
  static void startWatching() {
    _timer?.cancel();
    Future.delayed(const Duration(seconds: 4), check);
    _timer = Timer.periodic(const Duration(minutes: 20), (_) => check());
  }
}
