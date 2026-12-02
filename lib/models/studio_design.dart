/// Un « design » du Studio : l'allure générale du courrier (couleurs, police, formes).
/// Choisir un design règle d'un coup couleur, fond et police ; chacun reste modifiable ensuite.
class StudioDesign {
  final String key;
  final String label;
  final String description;
  final int accent;
  final int background;
  final String fontKey;

  /// Arrondi du cadre du message et des boutons.
  final double cardRadius;
  final double buttonRadius;

  /// Bandeau coloré en haut (logo + nom) quand l'identité visuelle est activée.
  final bool headerBand;
  final int? bandColor;

  /// Titres en majuscules espacées.
  final bool headingUpper;
  final double headingSpacing;
  final int? headingColor;

  /// Bouton « vide » (contour) au lieu de plein.
  final bool buttonOutline;
  final int calloutBg;
  final int textColor;

  const StudioDesign({
    required this.key,
    required this.label,
    required this.description,
    required this.accent,
    required this.background,
    required this.fontKey,
    this.cardRadius = 8,
    this.buttonRadius = 6,
    this.headerBand = false,
    this.bandColor,
    this.headingUpper = false,
    this.headingSpacing = 0,
    this.headingColor,
    this.buttonOutline = false,
    this.calloutBg = 0xFFF3F4F6,
    this.textColor = 0xFF1F2937,
  });
}

const studioDesigns = <StudioDesign>[
  StudioDesign(key: 'institutionnel', label: 'Institutionnel', description: 'Sobre et rassurant, bandeau bleu',
      accent: 0xFF1E3A8A, background: 0xFFF3F4F6, fontKey: 'Arial', cardRadius: 4, buttonRadius: 4, headerBand: true),
  StudioDesign(key: 'bancaire', label: 'Bancaire', description: 'Vert profond, sérieux, police à empattements',
      accent: 0xFF0B3D2E, background: 0xFFEEF2F0, fontKey: 'Georgia', cardRadius: 2, buttonRadius: 2, headerBand: true),
  StudioDesign(key: 'minimaliste', label: 'Minimaliste', description: 'Noir et blanc, aucun décor',
      accent: 0xFF111827, background: 0xFFFFFFFF, fontKey: 'Arial', cardRadius: 0, buttonRadius: 0, buttonOutline: true),
  StudioDesign(key: 'elegant', label: 'Élégant', description: 'Bordeaux doux, titres espacés',
      accent: 0xFF7C2D52, background: 0xFFFAF5F7, fontKey: 'Georgia', cardRadius: 6, headingSpacing: 1, calloutBg: 0xFFFAF5F7),
  StudioDesign(key: 'chaleureux', label: 'Chaleureux', description: 'Orange, formes arrondies',
      accent: 0xFFC2410C, background: 0xFFFFF7ED, fontKey: 'Trebuchet', cardRadius: 14, buttonRadius: 26, calloutBg: 0xFFFFF7ED),
  StudioDesign(key: 'technologique', label: 'Technologique', description: 'Bleu vif, titres en majuscules',
      accent: 0xFF2563EB, background: 0xFFF1F5F9, fontKey: 'Verdana', cardRadius: 8, headerBand: true, headingUpper: true, headingSpacing: 1),
  StudioDesign(key: 'nature', label: 'Nature', description: 'Vert frais, doux',
      accent: 0xFF15803D, background: 0xFFF0FDF4, fontKey: 'Trebuchet', cardRadius: 10, buttonRadius: 20, calloutBg: 0xFFF0FDF4),
  StudioDesign(key: 'luxe', label: 'Luxe', description: 'Fond sombre, or, titres espacés',
      accent: 0xFFB08D57, background: 0xFF1F2937, fontKey: 'Georgia', cardRadius: 0, buttonRadius: 0, headerBand: true,
      bandColor: 0xFF111827, headingUpper: true, headingSpacing: 2, headingColor: 0xFF111827, calloutBg: 0xFFF8F5EE),
  StudioDesign(key: 'creatif', label: 'Créatif', description: 'Violet, très arrondi',
      accent: 0xFF7C3AED, background: 0xFFF5F3FF, fontKey: 'Trebuchet', cardRadius: 18, buttonRadius: 30, calloutBg: 0xFFF5F3FF),
  StudioDesign(key: 'medical', label: 'Médical', description: 'Vert d\'eau, clair et propre',
      accent: 0xFF0F766E, background: 0xFFF0FDFA, fontKey: 'Arial', cardRadius: 8, headerBand: true, calloutBg: 0xFFF0FDFA),
  StudioDesign(key: 'education', label: 'Éducation', description: 'Cyan, lisible',
      accent: 0xFF0E7490, background: 0xFFECFEFF, fontKey: 'Verdana', cardRadius: 8, calloutBg: 0xFFECFEFF),
  StudioDesign(key: 'evenement', label: 'Événement', description: 'Rose vif, bandeau, titres marqués',
      accent: 0xFFBE185D, background: 0xFFFDF2F8, fontKey: 'Arial', cardRadius: 10, headerBand: true, headingUpper: true, headingSpacing: 1, calloutBg: 0xFFFDF2F8),
];

StudioDesign? studioDesignByKey(String? key) {
  for (final d in studioDesigns) {
    if (d.key == key) return d;
  }
  return null;
}
