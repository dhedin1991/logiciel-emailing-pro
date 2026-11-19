import 'dart:io';
import 'package:flutter/material.dart';
import '../services/theme_service.dart';

/// Logos proposés (A à F). Le logo E est celui par défaut.
const appLogoChoices = <(String, String)>[
  ('a', 'Enveloppe'),
  ('b', 'Avion papier'),
  ('c', 'Monogramme E'),
  ('d', 'Envoi vérifié'),
  ('e', 'Multi-comptes'),
  ('f', 'Hexagone Pro'),
];

String appLogoAsset(String id) => 'assets/logos/logo_${id.toLowerCase()}.png';

/// Logo de l'application : image personnalisée si elle existe, sinon le logo choisi dans Apparence.
class AppLogo extends StatelessWidget {
  final double size;
  const AppLogo({super.key, required this.size});

  @override
  Widget build(BuildContext context) {
    final theme = ThemeService.instance;
    final path = theme.customLogoPath;
    final radius = BorderRadius.circular(size * 0.22);
    if (path != null && File(path).existsSync()) {
      return ClipRRect(borderRadius: radius, child: Image.file(File(path), width: size, height: size, fit: BoxFit.cover));
    }
    return ClipRRect(
      borderRadius: radius,
      child: Image.asset(appLogoAsset(theme.appLogoId), width: size, height: size, fit: BoxFit.cover),
    );
  }
}
