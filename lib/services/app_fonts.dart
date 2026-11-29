import 'dart:io';

/// Une police proposée dans Paramètres > Apparence.
/// Inter est intégrée à l'application ; les autres sont des polices du système
/// (aucun téléchargement) : le nom exact dépend de Windows ou d'Android.
class AppFontChoice {
  final String id;
  final String label;
  final String? windows; // null = police intégrée Inter
  final String? android;
  const AppFontChoice(this.id, this.label, this.windows, this.android);

  bool get isInter => windows == null && android == null;

  String? get family => isInter ? null : (Platform.isAndroid ? android : windows);
}

class AppFonts {
  static const defaultId = 'inter';

  static const choices = <AppFontChoice>[
    AppFontChoice('inter', 'Inter (par défaut)', null, null),
    AppFontChoice('moderne', 'Moderne', 'Segoe UI', 'sans-serif'),
    AppFontChoice('douce', 'Douce et lisible', 'Calibri', 'sans-serif-light'),
    AppFontChoice('large', 'Large et claire', 'Verdana', 'sans-serif-medium'),
    AppFontChoice('classique', 'Classique (avec empattements)', 'Georgia', 'serif'),
    AppFontChoice('condensee', 'Condensée', 'Arial Narrow', 'sans-serif-condensed'),
    AppFontChoice('machine', 'Machine à écrire', 'Consolas', 'monospace'),
  ];

  static AppFontChoice byId(String? id) =>
      choices.firstWhere((c) => c.id == id, orElse: () => choices.first);

  static bool isValid(String? id) => choices.any((c) => c.id == id);
}
