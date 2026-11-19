import 'dart:async';
import 'package:flutter/material.dart';
import 'load_error_view.dart';

/// Chargement protégé pour un écran : délai maximal, message clair et bouton « Réessayer »
/// au lieu d'un écran vide qui ne se termine jamais.
mixin LoadGuard<T extends StatefulWidget> on State<T> {
  String? loadError;

  /// [body] charge les données et met l'écran à jour ; [stillLoading] dit si l'écran n'a encore rien affiché.
  Future<void> guardedLoad(Future<void> Function() body, {required bool Function() stillLoading}) async {
    if (loadError != null && mounted) setState(() => loadError = null);
    try {
      await body().timeout(const Duration(seconds: 30));
    } catch (e) {
      if (mounted && stillLoading()) {
        setState(() => loadError = e is TimeoutException ? 'Le chargement a pris trop de temps.' : '$e');
      }
    }
  }

  Widget loadErrorView(Future<void> Function() retry) => LoadErrorView(message: loadError ?? '', onRetry: retry);
}
