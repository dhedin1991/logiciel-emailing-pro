import 'dart:async';
import 'dart:io';
import 'package:http/http.dart' as http;

/// Relance une opération réseau en cas de coupure ou de délai dépassé
/// (3 essais, pause croissante). À n'utiliser que pour des opérations
/// qui peuvent être répétées sans effet secondaire (jamais l'envoi d'un e-mail).
Future<T> withRetry<T>(
  Future<T> Function() action, {
  int tries = 3,
  Duration delay = const Duration(seconds: 2),
}) async {
  Object? lastError;
  for (var attempt = 1; attempt <= tries; attempt++) {
    try {
      return await action();
    } on TimeoutException catch (e) {
      lastError = e;
    } on SocketException catch (e) {
      lastError = e;
    } on http.ClientException catch (e) {
      lastError = e;
    }
    if (attempt < tries) await Future.delayed(delay * attempt);
  }
  throw lastError ?? Exception('Opération réseau impossible.');
}

/// Délai maximum standard pour un appel réseau simple.
const networkTimeout = Duration(seconds: 30);
