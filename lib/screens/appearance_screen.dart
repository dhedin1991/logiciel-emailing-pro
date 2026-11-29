import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import '../widgets/settings_card.dart';
import '../services/app_fonts.dart';
import '../services/app_dirs.dart';
import '../services/theme_service.dart';
import '../widgets/app_logo.dart';
import '../widgets/format_options.dart';

class AppearanceScreen extends StatefulWidget {
  const AppearanceScreen({super.key});

  @override
  State<AppearanceScreen> createState() => _AppearanceScreenState();
}

class _AppearanceScreenState extends State<AppearanceScreen> {
  bool _busy = false;

  Future<void> _pickLogo() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.image,
      withData: true,
    );
    if (result == null || result.files.single.bytes == null) return;
    if (!mounted) return;
    setState(() => _busy = true);
    try {
      final dir = await getApplicationSupportDirectory();
      final ext = (result.files.single.extension ?? 'png').toLowerCase();
      final dest = File('${dir.path}/custom_logo.$ext');
      await dest.writeAsBytes(result.files.single.bytes!);
      await ThemeService.instance.setCustomLogoPath(dest.path);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _removeLogo() async {
    await ThemeService.instance.setCustomLogoPath(null);
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: ThemeService.instance,
      builder: (context, _) {
        final theme = ThemeService.instance;
        return Padding(
          padding: const EdgeInsets.all(24),
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text("Choisissez l'aspect du logiciel : couleurs, taille, police et logo. Tout s'applique immédiatement.",
                    style: TextStyle(color: Colors.grey.shade600)),
                const SizedBox(height: 16),
                CardGrid(children: [
                  SettingsCard(title: 'AFFICHAGE', icon: Icons.tune, children: [
                  Text('Mode d\'affichage', style: Theme.of(context).textTheme.titleMedium),
                  const SizedBox(height: 12),
                  SegmentedButton<AppBrightnessMode>(
                    segments: const [
                      ButtonSegment(
                        value: AppBrightnessMode.system,
                        label: Text('Système'),
                        icon: Icon(Icons.brightness_auto_outlined),
                      ),
                      ButtonSegment(
                        value: AppBrightnessMode.light,
                        label: Text('Clair'),
                        icon: Icon(Icons.light_mode_outlined),
                      ),
                      ButtonSegment(
                        value: AppBrightnessMode.dark,
                        label: Text('Sombre'),
                        icon: Icon(Icons.dark_mode_outlined),
                      ),
                    ],
                    selected: {theme.mode},
                    onSelectionChanged: (selection) => theme.setMode(selection.first),
                  ),
                  
                  const SizedBox(height: 18),
                  Text('Densité', style: Theme.of(context).textTheme.titleMedium),
                  const SizedBox(height: 10),
                  SegmentedButton<AppDensity>(
                    showSelectedIcon: false,
                    segments: const [
                      ButtonSegment(value: AppDensity.dense, label: Text('Dense')),
                      ButtonSegment(value: AppDensity.compact, label: Text('Compacte')),
                      ButtonSegment(value: AppDensity.comfortable, label: Text('Confortable')),
                    ],
                    selected: {theme.density},
                    onSelectionChanged: (v) => theme.setDensity(v.first),
                  ),
                  
                  const SizedBox(height: 18),
                  Text('Zoom : ${(theme.zoom * 100).round()} %', style: Theme.of(context).textTheme.titleMedium),
                  Slider(
                    value: theme.zoom,
                    min: ThemeService.minZoom,
                    max: ThemeService.maxZoom,
                    divisions: 15,
                    label: '${(theme.zoom * 100).round()} %',
                    onChanged: (v) => theme.setZoom(v),
                  ),
                  
                  const SizedBox(height: 18),
                  Text('Organisation des sections', style: Theme.of(context).textTheme.titleMedium),
                  const SizedBox(height: 4),
                  Text('Onglets alignés comme un navigateur, fenêtres flottantes, colonnes ou mosaïque (Windows).',
                      style: TextStyle(color: Colors.grey.shade600, fontSize: 12.5)),
                  const SizedBox(height: 10),
                  SingleChildScrollView(scrollDirection: Axis.horizontal, child: SegmentedButton<AppLayoutMode>(
                    showSelectedIcon: false,
                    segments: const [
                      ButtonSegment(value: AppLayoutMode.tabs, label: Text('Onglets'), icon: Icon(Icons.tab)),
                      ButtonSegment(value: AppLayoutMode.floating, label: Text('Flottantes'), icon: Icon(Icons.filter_none)),
                      ButtonSegment(value: AppLayoutMode.columns, label: Text('Colonnes'), icon: Icon(Icons.view_column_outlined)),
                      ButtonSegment(value: AppLayoutMode.mosaic, label: Text('Mosaïque'), icon: Icon(Icons.grid_view_outlined)),
                    ],
                    selected: {theme.layoutMode},
                    onSelectionChanged: (v) => theme.setLayoutMode(v.first),
                  )),
                  
                  ]),
                  SettingsCard(title: 'POLICE', icon: Icons.text_fields, children: [
                  Text('Police de l\'application', style: Theme.of(context).textTheme.titleMedium),
                  const SizedBox(height: 4),
                  Text('S\'applique partout, tout de suite. La signature de vos e-mails n\'est jamais modifiée.',
                      style: Theme.of(context).textTheme.bodySmall),
                  const SizedBox(height: 8),
                  Wrap(spacing: 8, runSpacing: 8, children: [
                    for (final f in AppFonts.choices)
                      ChoiceChip(
                        selected: theme.fontId == f.id,
                        onSelected: (_) => theme.setFontId(f.id),
                        label: Text(f.label, style: f.isInter ? null : TextStyle(fontFamily: f.family)),
                      ),
                  ]),
                  const SizedBox(height: 8),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text('Bonjour, ceci est un aperçu de la police choisie. 0123456789',
                        style: Theme.of(context).textTheme.bodyLarge),
                  ),
                  
                  ]),
                  SettingsCard(title: 'MISE EN FORME DES MESSAGES', icon: Icons.format_bold, children: [
                  if (Platform.isWindows) ...[
                    Text('Page de rédaction', style: Theme.of(context).textTheme.titleMedium),
                    const SizedBox(height: 8),
                    SegmentedButton<bool>(
                      segments: const [
                        ButtonSegment(value: true, label: Text('Deux colonnes'), icon: Icon(Icons.view_column_outlined)),
                        ButtonSegment(value: false, label: Text('Une colonne'), icon: Icon(Icons.view_agenda_outlined)),
                      ],
                      selected: {theme.composeColumns},
                      onSelectionChanged: (v) => theme.setComposeColumns(v.first),
                    ),
                    const SizedBox(height: 16),
                  ],
                  Text('Mise en forme des messages', style: Theme.of(context).textTheme.titleMedium),
                  const SizedBox(height: 10),
                  const FormatOptions(),
                  
                  ]),
                  SettingsCard(title: 'PALETTE DE COULEURS', icon: Icons.palette_outlined, children: [
                  Text('Palette de couleurs', style: Theme.of(context).textTheme.titleMedium),
                  const SizedBox(height: 4),
                  Text(
                    'Le thème choisi s\'applique immédiatement à tout le logiciel.',
                    style: TextStyle(color: Colors.grey.shade600, fontSize: 13),
                  ),
                  const SizedBox(height: 16),
                  GridView.builder(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    itemCount: appThemePresets.length,
                    gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                      maxCrossAxisExtent: 190,
                      mainAxisExtent: 84,
                      crossAxisSpacing: 12,
                      mainAxisSpacing: 12,
                    ),
                    itemBuilder: (context, index) {
                      final p = appThemePresets[index];
                      final selected = p.id == theme.presetId;
                      return _ThemeSwatchCard(
                        preset: p,
                        selected: selected,
                        onTap: () => theme.setPreset(p.id),
                      );
                    },
                  ),
                  
                  ]),
                  SettingsCard(title: 'LOGO DE L\'APPLICATION', icon: Icons.image_outlined, children: [
                  Text('Logo de l\'application', style: Theme.of(context).textTheme.titleMedium),
                  const SizedBox(height: 4),
                  Text(
                    'Choisissez et changez le logo quand vous voulez : il s\'affiche dans le menu, la barre du haut et l\'écran de démarrage. '
                    'L\'icône installée (barre des tâches, écran d\'accueil du téléphone) reste le logo E.',
                    style: TextStyle(color: Colors.grey.shade600, fontSize: 13),
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 12,
                    runSpacing: 12,
                    children: [
                      for (final (id, name) in appLogoChoices)
                        _LogoChoice(
                          id: id,
                          name: name,
                          selected: theme.customLogoPath == null && theme.appLogoId == id,
                          onTap: () => theme.setAppLogoId(id),
                        ),
                    ],
                  ),
                  
                  const SizedBox(height: 18),
                  Text('Logo personnalisé', style: Theme.of(context).textTheme.titleMedium),
                  const SizedBox(height: 4),
                  Text(
                    'Votre propre image, affichée à la place des logos ci-dessus.',
                    style: TextStyle(color: Colors.grey.shade600, fontSize: 13),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      if (theme.customLogoPath != null && File(theme.customLogoPath!).existsSync())
                        ClipRRect(
                          borderRadius: BorderRadius.circular(10),
                          child: Image.file(File(theme.customLogoPath!), width: 48, height: 48, fit: BoxFit.cover),
                        )
                      else
                        Container(
                          width: 48,
                          height: 48,
                          decoration: BoxDecoration(
                            color: Theme.of(context).colorScheme.primaryContainer,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Icon(Icons.mark_email_read_outlined, color: Theme.of(context).colorScheme.onPrimaryContainer),
                        ),
                      const SizedBox(width: 16),
                      OutlinedButton.icon(
                        onPressed: _busy ? null : _pickLogo,
                        icon: const Icon(Icons.upload_outlined),
                        label: Text(_busy ? 'Chargement...' : 'Choisir une image'),
                      ),
                      if (theme.customLogoPath != null) ...[
                        const SizedBox(width: 8),
                        TextButton(onPressed: _removeLogo, child: const Text('Retirer')),
                      ],
                    ],
                  ),
                  ]),
                ]),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _ThemeSwatchCard extends StatelessWidget {
  final AppThemePreset preset;
  final bool selected;
  final VoidCallback onTap;

  const _ThemeSwatchCard({required this.preset, required this.selected, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: selected ? preset.seedColor : Theme.of(context).colorScheme.outlineVariant,
              width: selected ? 2 : 1,
            ),
            color: selected ? preset.seedColor.withValues(alpha: 0.08) : null,
          ),
          child: Row(
            children: [
              Container(
                width: 32,
                height: 32,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: preset.seedColor,
                  boxShadow: [
                    BoxShadow(color: preset.seedColor.withValues(alpha: 0.4), blurRadius: 6, offset: const Offset(0, 2)),
                  ],
                ),
                child: selected ? const Icon(Icons.check, color: Colors.white, size: 18) : null,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  preset.label,
                  style: TextStyle(
                    fontWeight: selected ? FontWeight.w600 : FontWeight.normal,
                    fontSize: 13,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _LogoChoice extends StatelessWidget {
  final String id;
  final String name;
  final bool selected;
  final VoidCallback onTap;
  const _LogoChoice({required this.id, required this.name, required this.selected, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      selected: selected,
      label: 'Logo ${id.toUpperCase()} : $name',
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Container(
          width: 104,
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: selected ? cs.primary : cs.outlineVariant, width: selected ? 2.5 : 1),
          ),
          child: Column(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(14),
                child: Image.asset(appLogoAsset(id), width: 64, height: 64),
              ),
              const SizedBox(height: 6),
              Text('${id.toUpperCase()} · $name',
                  textAlign: TextAlign.center, style: const TextStyle(fontSize: 11.5), maxLines: 2),
            ],
          ),
        ),
      ),
    );
  }
}
