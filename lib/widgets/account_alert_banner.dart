import 'package:flutter/material.dart';
import '../services/account_health.dart';
import '../services/account_storage.dart';
import '../services/gmail_auth_service.dart';

/// Bandeau affiché tant qu'un compte Gmail a besoin d'être reconnecté.
class AccountAlertBanner extends StatefulWidget {
  const AccountAlertBanner({super.key});

  @override
  State<AccountAlertBanner> createState() => _AccountAlertBannerState();
}

class _AccountAlertBannerState extends State<AccountAlertBanner> {
  bool _busy = false;
  String? _error;

  Future<void> _reconnect(String email) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final account = await GmailAuthService().connectAccount();
      if (account.email != email) {
        _error = 'Vous vous êtes connecté(e) avec ${account.email} au lieu de $email. Recommencez avec le bon compte Google.';
      } else {
        await AccountStorage().addOrUpdateAccount(account);
        AccountHealth.markOk(email);
      }
    } catch (e) {
      _error = 'Reconnexion impossible : $e';
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<Set<String>>(
      valueListenable: AccountHealth.expired,
      builder: (context, expired, _) {
        if (expired.isEmpty) return const SizedBox.shrink();
        final email = expired.first;
        final more = expired.length > 1 ? ' (+${expired.length - 1} autre${expired.length > 2 ? 's' : ''})' : '';
        return Material(
          color: const Color(0xFFB3261E),
          child: SafeArea(
            bottom: false,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              child: Row(
                children: [
                  const Icon(Icons.warning_amber_rounded, color: Colors.white, size: 20),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      _error ?? 'La connexion de $email a expiré$more. Reconnectez ce compte pour pouvoir envoyer.',
                      style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w600),
                    ),
                  ),
                  const SizedBox(width: 10),
                  FilledButton(
                    onPressed: _busy ? null : () => _reconnect(email),
                    style: FilledButton.styleFrom(backgroundColor: Colors.white, foregroundColor: const Color(0xFFB3261E)),
                    child: Text(_busy ? 'Connexion…' : 'Reconnecter'),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
