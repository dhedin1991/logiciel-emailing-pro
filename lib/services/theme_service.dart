import 'app_fonts.dart';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'app_dirs.dart';

/// Mode d'affichage choisi par l'utilisateur (indépendant du thème système).
enum AppBrightnessMode { system, light, dark }

/// Densité de l'interface : plus elle est forte, plus on voit de choses à l'écran.
enum AppDensity { dense, compact, comfortable }

/// Façon d'organiser les sections ouvertes (Windows) : onglets alignés comme dans un
/// navigateur, fenêtres flottantes, colonnes côte à côte ou mosaïque.
enum AppLayoutMode { tabs, floating, columns, mosaic }

/// Une palette de couleurs proposée dans "Apparence".
class AppThemePreset {
  final String id;
  final String label;
  final Color seedColor;

  /// Pour les thèmes « signature » : clair ou sombre imposé (sinon null = au choix).
  final Brightness? fixedBrightness;
  const AppThemePreset({required this.id, required this.label, required this.seedColor, this.fixedBrightness});
}

/// Identifiant du thème « Terminal » (sombre, inspiré de MT5 / TradingView).
const String terminalThemeId = 'terminal';
const String lightProThemeId = 'lightpro';
const String goldThemeId = 'gold';

const List<AppThemePreset> appThemePresets = [
  AppThemePreset(
      id: terminalThemeId, label: 'Terminal Nuit (coloré)', seedColor: Color(0xFF2962FF), fixedBrightness: Brightness.dark),
  AppThemePreset(
      id: lightProThemeId, label: 'Clair Professionnel', seedColor: Color(0xFF2457E6), fixedBrightness: Brightness.light),
  AppThemePreset(
      id: goldThemeId, label: 'Anthracite et Or', seedColor: Color(0xFFE0B04A), fixedBrightness: Brightness.dark),
  AppThemePreset(id: 'blue', label: 'Bleu professionnel', seedColor: Color(0xFF2563EB)),
  AppThemePreset(id: 'indigo', label: 'Indigo nuit', seedColor: Color(0xFF4F46E5)),
  AppThemePreset(id: 'emerald', label: 'Émeraude', seedColor: Color(0xFF059669)),
  AppThemePreset(id: 'teal', label: 'Sarcelle moderne', seedColor: Color(0xFF0D9488)),
  AppThemePreset(id: 'amber', label: 'Ambre chaleureux', seedColor: Color(0xFFD97706)),
  AppThemePreset(id: 'rose', label: 'Rose élégant', seedColor: Color(0xFFE11D48)),
  AppThemePreset(id: 'violet', label: 'Violet créatif', seedColor: Color(0xFF7C3AED)),
  AppThemePreset(id: 'slate', label: 'Graphite sobre', seedColor: Color(0xFF334155)),
];

/// Service global (singleton) qui gère le thème de couleur choisi et le mode
/// clair/sombre/système. Persisté dans un simple fichier local (même
/// approche que la session, fiable sur Windows/Android).
class ThemeService extends ChangeNotifier {
  ThemeService._();
  static final ThemeService instance = ThemeService._();

  String _presetId = terminalThemeId;
  AppBrightnessMode _mode = AppBrightnessMode.system;
  String? _customLogoPath;
  String _appLogoId = 'e';
  String _fontId = AppFonts.defaultId;
  bool _composeColumns = true; // page Rédaction : deux colonnes par défaut (Windows)
  bool _loaded = false;
  AppDensity _density = AppDensity.compact;
  double _zoom = 1.0;
  AppLayoutMode _layoutMode = AppLayoutMode.tabs;

  static const double minZoom = 0.75;
  static const double maxZoom = 1.5;

  AppDensity get density => _density;
  double get zoom => _zoom;
  AppLayoutMode get layoutMode => _layoutMode;

  String get presetId => _presetId;
  AppBrightnessMode get mode => _mode;
  String? get customLogoPath => _customLogoPath;
  String get appLogoId => _appLogoId;
  String get fontId => _fontId;
  bool get composeColumns => _composeColumns;

  AppThemePreset get preset =>
      appThemePresets.firstWhere((p) => p.id == _presetId, orElse: () => appThemePresets.first);

  bool get isTerminal => _presetId == terminalThemeId;

  ThemeMode get themeMode {
    final fixed = preset.fixedBrightness;
    if (fixed != null) return fixed == Brightness.dark ? ThemeMode.dark : ThemeMode.light;
    switch (_mode) {
      case AppBrightnessMode.light:
        return ThemeMode.light;
      case AppBrightnessMode.dark:
        return ThemeMode.dark;
      case AppBrightnessMode.system:
        return ThemeMode.system;
    }
  }

  Future<File> _file() async {
    final dir = await getApplicationSupportDirectory();
    return File('${dir.path}/theme_prefs.json');
  }

  /// À appeler une fois au démarrage, avant le premier build.
  Future<void> load() async {
    if (_loaded) return;
    try {
      final file = await _file();
      if (await file.exists()) {
        final data = jsonDecode(await file.readAsString()) as Map<String, dynamic>;
        final id = data['presetId'] as String?;
        // Première ouverture avec la nouvelle interface : thème Terminal par défaut.
        final uiVersion = (data['uiVersion'] as num?)?.toInt() ?? 1;
        if (uiVersion < 3) {
          _presetId = terminalThemeId;
        } else if (id != null && appThemePresets.any((p) => p.id == id)) {
          _presetId = id;
        }
        _mode = AppBrightnessMode.values.firstWhere(
          (m) => m.name == data['mode'],
          orElse: () => AppBrightnessMode.system,
        );
        _customLogoPath = data['customLogoPath'] as String?;
        if (data['composeColumns'] is bool) _composeColumns = data['composeColumns'] as bool;
        final fontId = data['fontId'];
        if (fontId is String && AppFonts.isValid(fontId)) _fontId = fontId;
        final logoId = data['appLogoId'];
        if (logoId is String && 'abcdef'.contains(logoId) && logoId.length == 1) _appLogoId = logoId;
        _density = AppDensity.values.firstWhere(
          (d) => d.name == data['density'],
          orElse: () => AppDensity.compact,
        );
        _layoutMode = AppLayoutMode.values.firstWhere(
          (m) => m.name == data['layoutMode'],
          orElse: () => AppLayoutMode.tabs,
        );
        final z = (data['zoom'] as num?)?.toDouble();
        if (z != null) _zoom = z.clamp(minZoom, maxZoom).toDouble();
      }
    } catch (_) {
      // Valeurs par défaut si le fichier est absent ou corrompu.
    }
    _loaded = true;
    notifyListeners();
  }

  Future<void> _save() async {
    try {
      final file = await _file();
      await file.writeAsString(jsonEncode({
        'presetId': _presetId,
        'uiVersion': 3,
        'density': _density.name,
        'layoutMode': _layoutMode.name,
        'zoom': _zoom,
        'mode': _mode.name,
        'customLogoPath': _customLogoPath,
        'appLogoId': _appLogoId,
        'fontId': _fontId,
        'composeColumns': _composeColumns,
      }));
    } catch (_) {
      // Non bloquant : le choix reste actif pour la session en cours.
    }
  }

  Future<void> setPreset(String id) async {
    if (_presetId == id) return;
    _presetId = id;
    notifyListeners();
    await _save();
  }

  Future<void> setDensity(AppDensity d) async {
    if (_density == d) return;
    _density = d;
    notifyListeners();
    await _save();
  }

  Future<void> setLayoutMode(AppLayoutMode m) async {
    if (_layoutMode == m) return;
    _layoutMode = m;
    notifyListeners();
    await _save();
  }

  /// Zoom de toute l'interface, de 75 % à 150 % (par pas de 5 %).
  Future<void> setZoom(double z) async {
    final v = ((z.clamp(minZoom, maxZoom) as double) * 20).round() / 20;
    if ((v - _zoom).abs() < 0.001) return;
    _zoom = v;
    notifyListeners();
    await _save();
  }

  Future<void> setMode(AppBrightnessMode mode) async {
    if (_mode == mode) return;
    _mode = mode;
    notifyListeners();
    await _save();
  }

  /// Enregistre le chemin d'un logo personnalisé (image déjà copiée dans le
  /// dossier de l'application) à afficher à la place de l'icône par défaut.
  Future<void> setCustomLogoPath(String? path) async {
    _customLogoPath = path;
    notifyListeners();
    await _save();
  }

  /// Choisit un des logos proposés (A à F) ; il remplace une image personnalisée éventuelle.
  Future<void> setAppLogoId(String id) async {
    if (id.length != 1 || !'abcdef'.contains(id)) return;
    _appLogoId = id;
    _customLogoPath = null;
    notifyListeners();
    await _save();
  }

  /// Choisit la police de toute l'application.
  Future<void> setFontId(String id) async {
    if (!AppFonts.isValid(id) || id == _fontId) return;
    _fontId = id;
    notifyListeners();
    await _save();
  }

  /// Page Rédaction sous Windows : true = deux colonnes (défaut), false = une seule.
  Future<void> setComposeColumns(bool v) async {
    if (v == _composeColumns) return;
    _composeColumns = v;
    notifyListeners();
    await _save();
  }
}
