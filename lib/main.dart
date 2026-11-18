import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_quill/flutter_quill.dart' show FlutterQuillLocalizations;
import 'package:google_fonts/google_fonts.dart';
import 'screens/compose_screen.dart';
import 'screens/contacts_home_screen.dart';
import 'screens/dashboard_screen.dart';
import 'screens/history_home_screen.dart';
import 'screens/templates_screen.dart';
import 'screens/settings_screen.dart';
import 'screens/statistics_screen.dart';
import 'screens/bulk_send_progress_panel.dart';
import 'screens/login_gate_screen.dart';
import 'services/scheduler_service.dart';
import 'services/send_jobs_manager.dart';
import 'services/theme_service.dart';
import 'services/local_backup_service.dart';
import 'services/onboarding_service.dart';
import 'screens/onboarding_dialog.dart';
import 'screens/drafts_screen.dart';
import 'screens/trash_screen.dart';
import 'services/trash_service.dart';
import 'widgets/resume_campaign.dart';
import 'widgets/workspace_shell.dart';
import 'widgets/account_alert_banner.dart';
import 'widgets/global_search.dart';
import 'widgets/toast.dart';
import 'services/account_health.dart';
import 'services/follow_up_reminder.dart';
import 'services/reminder_storage.dart';
import 'screens/attachments_screen.dart';
import 'screens/reminders_screen.dart';
import 'screens/custom_fields_screen.dart';
import 'services/sync_service.dart';
import 'services/trash_restorers.dart';

void main() {
  // Police Inter intégrée à l'application (assets/google_fonts) : plus de
  // téléchargement à l'exécution, démarrage plus rapide et affichage hors ligne.
  GoogleFonts.config.allowRuntimeFetching = false;
  runApp(const EmailingProApp());
}

/// Terminal Nuit : sombre, coloré, inspiré de MT5 / TradingView.
const ColorScheme _terminalScheme = ColorScheme.dark(
  primary: Color(0xFF2962FF),
  onPrimary: Colors.white,
  primaryContainer: Color(0xFF1E3A8A),
  onPrimaryContainer: Colors.white,
  secondary: Color(0xFF26C6A0),
  onSecondary: Color(0xFF07281F),
  error: Color(0xFFF23645),
  onError: Colors.white,
  surface: Color(0xFF0E1220),
  onSurface: Color(0xFFE4E7F2),
  onSurfaceVariant: Color(0xFF9AA0B4),
  outline: Color(0xFF4A4F6A),
  outlineVariant: Color(0xFF2A2F45),
  surfaceContainerLowest: Color(0xFF0B0E18),
  surfaceContainerLow: Color(0xFF161B2E),
  surfaceContainer: Color(0xFF161B2E),
  surfaceContainerHigh: Color(0xFF1D2236),
  surfaceContainerHighest: Color(0xFF232842),
);

/// Clair Professionnel : fond gris très clair, cartes blanches, bleu soutenu.
const ColorScheme _lightProScheme = ColorScheme.light(
  primary: Color(0xFF2457E6),
  onPrimary: Colors.white,
  primaryContainer: Color(0xFFDCE5FF),
  onPrimaryContainer: Color(0xFF14192B),
  secondary: Color(0xFF0A8F6A),
  onSecondary: Colors.white,
  error: Color(0xFFD62839),
  onError: Colors.white,
  surface: Color(0xFFFFFFFF),
  onSurface: Color(0xFF14192B),
  onSurfaceVariant: Color(0xFF5B6378),
  outline: Color(0xFF9AA3B8),
  outlineVariant: Color(0xFFD9DEEA),
  surfaceContainerLowest: Color(0xFFF3F5F9),
  surfaceContainerLow: Color(0xFFFFFFFF),
  surfaceContainer: Color(0xFFF7F8FC),
  surfaceContainerHigh: Color(0xFFE9EDF5),
  surfaceContainerHighest: Color(0xFFDDE3F0),
);

/// Anthracite et Or : fond charbon, accents dorés.
const ColorScheme _goldScheme = ColorScheme.dark(
  primary: Color(0xFFE0B04A),
  onPrimary: Color(0xFF1A1405),
  primaryContainer: Color(0xFF4A3A14),
  onPrimaryContainer: Color(0xFFF5F1E6),
  secondary: Color(0xFF3FBF8F),
  onSecondary: Color(0xFF06241A),
  error: Color(0xFFEF5B5B),
  onError: Colors.white,
  surface: Color(0xFF15171C),
  onSurface: Color(0xFFF5F1E6),
  onSurfaceVariant: Color(0xFFA6A091),
  outline: Color(0xFF5A606E),
  outlineVariant: Color(0xFF343944),
  surfaceContainerLowest: Color(0xFF101216),
  surfaceContainerLow: Color(0xFF1D2027),
  surfaceContainer: Color(0xFF1D2027),
  surfaceContainerHigh: Color(0xFF262A33),
  surfaceContainerHighest: Color(0xFF2E323C),
);

ColorScheme _schemeFor(AppThemePreset p, Brightness brightness) {
  switch (p.id) {
    case terminalThemeId:
      return _terminalScheme;
    case lightProThemeId:
      return _lightProScheme;
    case goldThemeId:
      return _goldScheme;
  }
  return ColorScheme.fromSeed(seedColor: p.seedColor, brightness: brightness);
}

Color _onColor(Color c) =>
    ThemeData.estimateBrightnessForColor(c) == Brightness.dark ? Colors.white : const Color(0xFF14192B);

/// Construit le thème complet : palette, densité et (facultatif) couleur d'accent
/// propre à une section.
ThemeData buildAppTheme(Brightness brightness, AppThemePreset preset, AppDensity density, {Color? accent}) {
  var scheme = _schemeFor(preset, brightness);
  if (accent != null) {
    final isDark = scheme.brightness == Brightness.dark;
    scheme = scheme.copyWith(
      primary: accent,
      onPrimary: _onColor(accent),
      primaryContainer: Color.alphaBlend(accent.withValues(alpha: isDark ? 0.30 : 0.18), scheme.surface),
      onPrimaryContainer: scheme.onSurface,
    );
  }
  final base = ThemeData(colorScheme: scheme, useMaterial3: true, brightness: scheme.brightness);
  final isDark = scheme.brightness == Brightness.dark;
  final vPad = density == AppDensity.dense ? 8.0 : (density == AppDensity.compact ? 11.0 : 14.0);
  final hPad = density == AppDensity.dense ? 14.0 : (density == AppDensity.compact ? 16.0 : 20.0);
  final cardMargin = density == AppDensity.dense ? 2.0 : (density == AppDensity.compact ? 3.0 : 4.0);
  final visual = density == AppDensity.dense
      ? const VisualDensity(horizontal: -3, vertical: -3)
      : (density == AppDensity.compact ? VisualDensity.compact : VisualDensity.standard);
  final pageBg = isDark ? scheme.surface : scheme.surfaceContainerLowest;
  final textTheme = GoogleFonts.interTextTheme(base.textTheme);
  return base.copyWith(
    textTheme: textTheme,
    visualDensity: visual,
    materialTapTargetSize: density == AppDensity.comfortable ? MaterialTapTargetSize.padded : MaterialTapTargetSize.shrinkWrap,
    scaffoldBackgroundColor: accent == null ? pageBg : Color.alphaBlend(accent.withValues(alpha: 0.05), pageBg),
    appBarTheme: AppBarTheme(
      backgroundColor: scheme.surfaceContainerLow,
      foregroundColor: scheme.onSurface,
      elevation: 0,
      scrolledUnderElevation: 1,
      centerTitle: false,
      titleTextStyle: GoogleFonts.inter(
        fontSize: 20,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.2,
        color: scheme.onSurface,
      ),
    ),
    cardTheme: CardThemeData(
      elevation: 1,
      shadowColor: scheme.shadow.withValues(alpha: isDark ? 0.4 : 0.12),
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.8)),
      ),
      margin: EdgeInsets.symmetric(vertical: cardMargin),
    ),
    inputDecorationTheme: InputDecorationTheme(
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: BorderSide.none,
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: BorderSide(color: scheme.primary, width: 1.5),
      ),
      filled: true,
      fillColor: scheme.surfaceContainerHigh,
      isDense: density != AppDensity.comfortable,
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        padding: EdgeInsets.symmetric(horizontal: hPad, vertical: vPad),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        textStyle: const TextStyle(fontWeight: FontWeight.w600),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        padding: EdgeInsets.symmetric(horizontal: hPad, vertical: vPad),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
    ),
    chipTheme: base.chipTheme.copyWith(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      side: BorderSide(color: scheme.outlineVariant),
    ),
    dialogTheme: DialogThemeData(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
    ),
    navigationRailTheme: NavigationRailThemeData(
      backgroundColor: scheme.surfaceContainerLow,
      indicatorColor: scheme.primaryContainer,
      selectedIconTheme: IconThemeData(color: scheme.onPrimaryContainer),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: scheme.surfaceContainerLow,
      indicatorColor: scheme.primaryContainer,
    ),
    tabBarTheme: TabBarThemeData(
      labelColor: scheme.primary,
      unselectedLabelColor: scheme.onSurfaceVariant,
      indicatorColor: scheme.primary,
    ),
  );
}

/// Zoom de toute l'application (75 % à 150 %) : on agrandit ou réduit le rendu
/// et on informe les écrans de leur nouvelle taille « logique ».
class _ZoomScope extends StatelessWidget {
  final double zoom;
  final Widget child;
  const _ZoomScope({required this.zoom, required this.child});

  @override
  Widget build(BuildContext context) {
    if ((zoom - 1).abs() < 0.001) return child;
    return LayoutBuilder(
      builder: (context, c) {
        final mq = MediaQuery.of(context);
        final w = c.maxWidth / zoom;
        final h = c.maxHeight / zoom;
        return ClipRect(
          child: Transform.scale(
            scale: zoom,
            alignment: Alignment.topLeft,
            child: OverflowBox(
              alignment: Alignment.topLeft,
              minWidth: w,
              maxWidth: w,
              minHeight: h,
              maxHeight: h,
              child: MediaQuery(
                data: mq.copyWith(
                  size: Size(w, h),
                  padding: mq.padding / zoom,
                  viewPadding: mq.viewPadding / zoom,
                  viewInsets: mq.viewInsets / zoom,
                ),
                child: child,
              ),
            ),
          ),
        );
      },
    );
  }
}

class EmailingProApp extends StatefulWidget {
  const EmailingProApp({super.key});

  @override
  State<EmailingProApp> createState() => _EmailingProAppState();
}

class _EmailingProAppState extends State<EmailingProApp> {
  bool _showSplash = true;

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    final stopwatch = Stopwatch()..start();
    await ThemeService.instance.load();
    // Sauvegarde locale automatique (silencieuse, non bloquante) : ne
    // retarde jamais le démarrage même en cas de lenteur ou d'erreur.
    unawaited(LocalBackupService().backupIfNeeded());
    // Durée minimale d'affichage pour que le logo soit bien visible, même
    // si le chargement est quasi instantané.
    final remaining = const Duration(milliseconds: 900) - stopwatch.elapsed;
    if (remaining > Duration.zero) await Future.delayed(remaining);
    if (!mounted) return;
    setState(() => _showSplash = false);
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: ThemeService.instance,
      builder: (context, _) {
        final svc = ThemeService.instance;
        return MaterialApp(
          title: 'Emailing Pro',
          debugShowCheckedModeBanner: false,
          theme: buildAppTheme(Brightness.light, svc.preset, svc.density),
          darkTheme: buildAppTheme(Brightness.dark, svc.preset, svc.density),
          builder: (context, child) => _ZoomScope(zoom: svc.zoom, child: child ?? const SizedBox.shrink()),
          themeMode: ThemeService.instance.themeMode,
          locale: const Locale('fr'),
          localizationsDelegates: FlutterQuillLocalizations.localizationsDelegates,
          supportedLocales: FlutterQuillLocalizations.supportedLocales,
          home: AnimatedSwitcher(
            duration: const Duration(milliseconds: 350),
            child: _showSplash ? _SplashScreen(key: const ValueKey('splash')) : const LoginGateScreen(key: ValueKey('app'), child: HomeShell()),
          ),
        );
      },
    );
  }
}

class _SplashScreen extends StatelessWidget {
  const _SplashScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final logoPath = ThemeService.instance.customLogoPath;
    return Scaffold(
      backgroundColor: colorScheme.surface,
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (logoPath != null && File(logoPath).existsSync())
              ClipRRect(
                borderRadius: BorderRadius.circular(20),
                child: Image.file(File(logoPath), width: 84, height: 84, fit: BoxFit.cover),
              )
            else
              Container(
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(color: colorScheme.primaryContainer, shape: BoxShape.circle),
                child: Icon(Icons.mark_email_read_outlined, size: 44, color: colorScheme.onPrimaryContainer),
              ),
            const SizedBox(height: 20),
            Text(
              'Emailing Pro',
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700, letterSpacing: -0.2, color: colorScheme.onSurface),
            ),
            const SizedBox(height: 24),
            SizedBox(
              width: 22,
              height: 22,
              child: CircularProgressIndicator(strokeWidth: 2.4, color: colorScheme.primary),
            ),
          ],
        ),
      ),
    );
  }
}

/// Ecran principal : contient la navigation entre les 7 sections.
/// S'adapte automatiquement : rail latéral sur grand écran (Windows),
/// barre en bas sur petit écran (Android).
class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _selectedIndex = 0;
  final _scheduler = SchedulerService();
  Timer? _autoSyncTimer;

  int _lastActiveJobs = 0;

  /// Notification discrète quand une campagne se termine.
  void _onJobsChanged() {
    final active = SendJobsManager.instance.activeCount;
    if (active < _lastActiveJobs && mounted) {
      final finished = SendJobsManager.instance.jobs.where((j) => !j.queue.isRunning).toList();
      if (finished.isNotEmpty) {
        final q = finished.last.queue;
        showToast(context, 'Envoi terminé : ${q.sentCount} envoyé(s), ${q.failedCount} échec(s).', error: q.failedCount > 0 && q.sentCount == 0);
      }
    }
    _lastActiveJobs = active;
  }

  void _openSearch() {
    showGlobalSearch(context, open: (i) {
      final ws = _workspaceKey.currentState;
      if (ws != null) {
        ws.open(i);
      } else {
        setState(() => _selectedIndex = i);
      }
    });
  }

  @override
  void initState() {
    super.initState();
    registerTrashRestorers();
    TrashService.instance.refresh();
    _scheduler.start();
    AccountHealth.startWatching();
    SendJobsManager.instance.addListener(_onJobsChanged);
    _maybeShowOnboarding();
    // Synchronisation automatique (si activée et déjà utilisée une fois) : au démarrage, puis toutes les 5 minutes.
    Future.delayed(const Duration(seconds: 10), () => SyncService().autoSync().catchError((_) => null));
    _autoSyncTimer = Timer.periodic(const Duration(minutes: 5), (_) {
      SyncService().autoSync().catchError((_) => null);
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      Future.delayed(const Duration(seconds: 2), () {
        if (mounted) offerCampaignResume(context);
      });
      Future.delayed(const Duration(seconds: 8), () async {
        final msg = await FollowUpReminder().check();
        if (msg != null && mounted) showToast(context, msg);
        try {
          final due = await ReminderStorage().dueNow();
          if (due.isNotEmpty && mounted) {
            showToast(context, due.length == 1
                ? 'Rappel : ${due.first.title}'
                : '${due.length} rappels à traiter (menu Rappels).');
          }
        } catch (_) {
          // Les rappels sont facultatifs : pas de blocage au démarrage.
        }
      });
    });
  }

  Future<void> _maybeShowOnboarding() async {
    final service = OnboardingService();
    final seen = await service.hasSeenOnboarding();
    if (seen || !mounted) return;
    await service.markSeen();
    if (!mounted) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) showOnboardingDialog(context);
    });
  }

  @override
  void dispose() {
    _scheduler.stop();
    _autoSyncTimer?.cancel();
    SendJobsManager.instance.removeListener(_onJobsChanged);
    super.dispose();
  }

  static const List<_Section> _sections = [
    _Section('Tableau de bord', Icons.dashboard_outlined, Icons.dashboard, Color(0xFF2962FF), 'Suivi de vos envois en temps réel'),
    _Section('Contacts', Icons.people_outline, Icons.people, Color(0xFF26C6A0), 'Votre carnet d\'adresses et vos listes'),
    _Section('Modèles', Icons.description_outlined, Icons.description, Color(0xFF9C6BFF), 'Vos messages prêts à l\'emploi'),
    _Section('Rédaction', Icons.edit_outlined, Icons.edit, Color(0xFF00B0FF), 'Écrire et envoyer une campagne'),
    _Section('Historique', Icons.history_outlined, Icons.history, Color(0xFFFF9800), 'Tous les mails envoyés et leur statut'),
    _Section('Statistiques', Icons.bar_chart_outlined, Icons.bar_chart, Color(0xFFEC407A), 'Les chiffres de vos campagnes'),
    _Section('Paramètres', Icons.settings_outlined, Icons.settings, Color(0xFF78909C), 'Comptes, apparence, synchronisation'),
    _Section('Brouillons', Icons.drafts_outlined, Icons.drafts, Color(0xFFFFC107), 'Vos messages en cours d\'écriture'),
    _Section('Corbeille', Icons.delete_outline, Icons.delete, Color(0xFFEF5350), 'Éléments supprimés, restaurables'),
    _Section('Pièces jointes', Icons.attach_file, Icons.attach_file, Color(0xFFFF9800), 'Vos fichiers à joindre en un clic'),
    _Section('Rappels', Icons.event_note_outlined, Icons.event_note, Color(0xFF26C6A0), 'Notes et dates clés'),
    _Section('Champs perso', Icons.tune, Icons.tune, Color(0xFF9C6BFF), 'Vos propres champs pour personnaliser les messages'),
  ];

  static const int _trashIndex = 8;

  /// Icône d'une section ; la corbeille affiche une pastille avec le nombre d'éléments.
  Widget _iconFor(int index, bool selected) {
    final section = _sections[index];
    final icon = Icon(selected ? section.selectedIcon : section.icon);
    if (index != _trashIndex) return icon;
    return ValueListenableBuilder<int>(
      valueListenable: TrashService.instance.count,
      builder: (context, n, _) => n == 0
          ? icon
          : Badge(label: Text(n > 99 ? '99+' : '$n'), child: icon),
    );
  }

  /// Construit l'écran d'une section ; [go] ouvre une autre section.
  Widget _sectionWidget(int index, void Function(int) go) {
    final Widget screen;
    if (index == 0) {
      screen = DashboardScreen(onNavigate: go);
    } else if (index == 1) {
      screen = ContactsHomeScreen(onNavigate: go);
    } else if (index == 2) {
      screen = const TemplatesScreen();
    } else if (index == 3) {
      screen = const ComposeScreen();
    } else if (index == 4) {
      screen = HistoryHomeScreen(onNavigate: go);
    } else if (index == 5) {
      screen = const StatisticsScreen();
    } else if (index == 6) {
      screen = const SettingsScreen();
    } else if (index == 7) {
      screen = DraftsScreen(onNavigate: go);
    } else if (index == _trashIndex) {
      screen = const TrashScreen();
    } else if (index == 9) {
      screen = AttachmentsScreen(onNavigate: go);
    } else if (index == 10) {
      screen = const RemindersScreen();
    } else if (index == 11) {
      screen = const CustomFieldsScreen();
    } else {
      screen = _PlaceholderScreen(title: _sections[index].label);
    }
    return _SectionFrame(section: _sections[index], variant: index, child: screen);
  }

  /// Sections de la barre du bas sur Android (les autres sont dans « Plus »).
  static const List<int> _mobileTabs = [0, 3, 1, 4];
  final GlobalKey<ScaffoldState> _mobileScaffoldKey = GlobalKey<ScaffoldState>();
  final GlobalKey<WorkspaceShellState> _workspaceKey = GlobalKey<WorkspaceShellState>();

  /// Windows : espace de travail à fenêtres multiples (style MT5).
  bool _useWorkspace(BuildContext context) => Platform.isWindows && MediaQuery.of(context).size.width >= 800;

  @override
  Widget build(BuildContext context) {
    final isWide = MediaQuery.of(context).size.width >= 800;

    Widget content = _sectionWidget(_selectedIndex, (i) => setState(() => _selectedIndex = i));

    // Fondu doux entre les sections plutôt qu'un changement brutal.
    content = AnimatedSwitcher(
      duration: const Duration(milliseconds: 180),
      child: KeyedSubtree(key: ValueKey(_selectedIndex), child: content),
    );

    final onDashboard = _selectedIndex == 0;

    final appBar = AppBar(
      leading: onDashboard
          ? null
          : IconButton(
              icon: const Icon(Icons.arrow_back),
              tooltip: 'Retour au tableau de bord',
              onPressed: () => setState(() => _selectedIndex = 0),
            ),
      title: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (onDashboard) ...[
            _BrandMark(size: 22),
            const SizedBox(width: 10),
          ],
          Text(_sections[_selectedIndex].label),
        ],
      ),
      actions: [
        IconButton(icon: const Icon(Icons.search), tooltip: 'Rechercher', onPressed: _openSearch),
        const _SyncIndicator(),
        const _SendJobsIndicator(),
        const SizedBox(width: 8),
      ],
    );

    // Bouton retour physique (Android) : depuis n'importe quelle section,
    // ramène d'abord au tableau de bord au lieu de fermer l'app directement ;
    // depuis le tableau de bord, un appui supplémentaire quitte l'app.
    return CallbackShortcuts(
      bindings: {
        LogicalKeySet(LogicalKeyboardKey.control, LogicalKeyboardKey.keyN): () {
          final ws = _workspaceKey.currentState;
          if (ws != null) {
            ws.open(3);
          } else {
            setState(() => _selectedIndex = 3);
          }
        },
        LogicalKeySet(LogicalKeyboardKey.control, LogicalKeyboardKey.keyW): () => _workspaceKey.currentState?.closeTop(),
        LogicalKeySet(LogicalKeyboardKey.control, LogicalKeyboardKey.tab): () => _workspaceKey.currentState?.cycle(),
        LogicalKeySet(LogicalKeyboardKey.control, LogicalKeyboardKey.keyK): _openSearch,
      },
      child: Focus(
        autofocus: true,
        child: PopScope(
          canPop: onDashboard,
          onPopInvokedWithResult: (didPop, result) {
            if (didPop) return;
            setState(() => _selectedIndex = 0);
          },
          child: _buildScaffold(context, isWide, appBar, content),
        ),
      ),
    );
  }

  Widget _buildScaffold(BuildContext context, bool isWide, PreferredSizeWidget appBar, Widget content) {
    return Column(
      children: [
        const AccountAlertBanner(),
        Expanded(child: _buildScaffoldCore(context, isWide, appBar, content)),
      ],
    );
  }

  Widget _buildScaffoldCore(BuildContext context, bool isWide, PreferredSizeWidget appBar, Widget content) {
    if (_useWorkspace(context)) {
      return Scaffold(
        body: WorkspaceShell(
          key: _workspaceKey,
          sections: [for (final sec in _sections) WorkspaceSection(sec.label, sec.icon, sec.selectedIcon, sec.accent)],
          buildSection: (ctx, i, open) => _sectionWidget(i, open),
          iconBuilder: _iconFor,
          brand: _BrandMark(size: 22),
          trailing: Row(mainAxisSize: MainAxisSize.min, children: [
            IconButton(icon: const Icon(Icons.search), tooltip: 'Rechercher (Ctrl+K)', onPressed: _openSearch),
            const _SyncIndicator(),
            const _SendJobsIndicator(),
          ]),
          composeSection: 3,
        ),
      );
    }

    if (isWide) {
      // Version large écran (Windows) : rail latéral avec en-tête de marque
      return Scaffold(
        appBar: appBar,
        body: Row(
          children: [
            LayoutBuilder(
              builder: (context, constraints) => SingleChildScrollView(
                child: ConstrainedBox(
                  constraints: BoxConstraints(minHeight: constraints.maxHeight),
                  child: IntrinsicHeight(
                    child: NavigationRail(
              extended: MediaQuery.of(context).size.width >= 1100,
              selectedIndex: _selectedIndex,
              onDestinationSelected: (i) => setState(() => _selectedIndex = i),
              labelType: MediaQuery.of(context).size.width >= 1100
                  ? NavigationRailLabelType.none
                  : NavigationRailLabelType.all,
              leading: Padding(
                padding: const EdgeInsets.symmetric(vertical: 20),
                child: MediaQuery.of(context).size.width >= 1100
                    ? Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          _BrandMark(size: 26),
                          const SizedBox(width: 10),
                          Text(
                            'Emailing Pro',
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 16,
                              letterSpacing: -0.2,
                              color: Theme.of(context).colorScheme.onSurface,
                            ),
                          ),
                        ],
                      )
                    : _BrandMark(size: 26),
              ),
              destinations: List.generate(
                _sections.length,
                (i) => NavigationRailDestination(
                  icon: _iconFor(i, false),
                  selectedIcon: _iconFor(i, true),
                  label: Text(_sections[i].label),
                ),
              ),
            )
                  ),
                ),
              ),
            ),
            const VerticalDivider(width: 1),
            Expanded(child: content),
          ],
        ),
      );
    }

    // Version mobile (Android) : menu tiroir latéral au lieu d'une barre du bas surchargée
    final mobileIdx = _mobileTabs.indexOf(_selectedIndex);
    return Scaffold(
      key: _mobileScaffoldKey,
      appBar: appBar,
      drawer: Drawer(
        child: SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.all(20),
                child: Row(
                  children: [
                    _BrandMark(size: 28),
                    const SizedBox(width: 12),
                    Text('Emailing Pro', style: Theme.of(context).textTheme.titleLarge),
                  ],
                ),
              ),
              const Divider(height: 1),
              Expanded(
                child: ListView(
                  padding: EdgeInsets.zero,
                  children: List.generate(_sections.length, (i) {
                    final section = _sections[i];
                    final selected = i == _selectedIndex;
                    return ListTile(
                      leading: IconTheme(
                        data: IconThemeData(color: selected ? Theme.of(context).colorScheme.primary : null),
                        child: _iconFor(i, selected),
                      ),
                      title: Text(
                        section.label,
                        style: TextStyle(
                          fontWeight: selected ? FontWeight.w600 : FontWeight.normal,
                          color: selected ? Theme.of(context).colorScheme.primary : null,
                        ),
                      ),
                      selected: selected,
                      onTap: () {
                        setState(() => _selectedIndex = i);
                        Navigator.pop(context);
                      },
                    );
                  }),
                ),
              ),
            ],
          ),
        ),
      ),
      body: content,
      bottomNavigationBar: NavigationBar(
        height: 64,
        selectedIndex: mobileIdx < 0 ? 4 : mobileIdx,
        onDestinationSelected: (i) {
          if (i == 4) {
            _mobileScaffoldKey.currentState?.openDrawer();
          } else {
            setState(() => _selectedIndex = _mobileTabs[i]);
          }
        },
        destinations: const [
          NavigationDestination(icon: Icon(Icons.dashboard_outlined), selectedIcon: Icon(Icons.dashboard), label: 'Accueil'),
          NavigationDestination(icon: Icon(Icons.edit_outlined), selectedIcon: Icon(Icons.edit), label: 'Rédiger'),
          NavigationDestination(icon: Icon(Icons.people_outline), selectedIcon: Icon(Icons.people), label: 'Contacts'),
          NavigationDestination(icon: Icon(Icons.history_outlined), selectedIcon: Icon(Icons.history), label: 'Historique'),
          NavigationDestination(icon: Icon(Icons.menu), selectedIcon: Icon(Icons.menu_open), label: 'Plus'),
        ],
      ),
    );
  }
}

/// Icône de marque affichée dans la barre du haut, le menu latéral et le
/// tiroir : le logo personnalisé s'il est défini, sinon l'icône par défaut.
class _BrandMark extends StatelessWidget {
  final double size;
  const _BrandMark({required this.size});

  @override
  Widget build(BuildContext context) {
    final path = ThemeService.instance.customLogoPath;
    if (path != null && File(path).existsSync()) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(size * 0.22),
        child: Image.file(File(path), width: size, height: size, fit: BoxFit.cover),
      );
    }
    return Icon(Icons.mark_email_read_outlined, color: Theme.of(context).colorScheme.primary, size: size);
  }
}

class _Section {
  final String label;
  final IconData icon;
  final IconData selectedIcon;
  final Color accent;
  final String subtitle;
  const _Section(this.label, this.icon, this.selectedIcon, this.accent, this.subtitle);
}

/// Cadre propre à chaque section : bandeau coloré (icône, titre, description) et
/// thème à la couleur de la section (boutons, onglets, champs…).
class _SectionFrame extends StatelessWidget {
  final _Section section;
  final int variant;
  final Widget child;
  const _SectionFrame({required this.section, required this.variant, required this.child});

  /// Rayon des cartes propre à chaque section.
  static const List<double> _radii = [8, 14, 20, 10, 4, 16, 6, 18, 12];

  @override
  Widget build(BuildContext context) {
    final svc = ThemeService.instance;
    final base = buildAppTheme(Theme.of(context).brightness, svc.preset, svc.density);
    const v = 0; // pages uniformes : même bandeau pour toutes les sections
    final radius = BorderRadius.circular(_radii[v % _radii.length]);
    final themed = base.copyWith(
      cardTheme: base.cardTheme.copyWith(
        shape: RoundedRectangleBorder(
          borderRadius: radius,
          side: BorderSide(color: section.accent.withValues(alpha: 0.35)),
        ),
      ),
    );
    final a = Theme.of(context).colorScheme.primary;
    return Theme(
      data: themed,
      child: Builder(
        builder: (ctx) {
          final cs = Theme.of(ctx).colorScheme;
          final onA = _onColor(a);
          final badge = Container(
            width: 30,
            height: 30,
            decoration: BoxDecoration(
              color: a,
              borderRadius: BorderRadius.circular(v.isEven ? 8 : 15),
            ),
            child: Icon(section.selectedIcon, size: 18, color: onA),
          );
          final title = Text(section.label, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: cs.onSurface));
          final sub = Expanded(
            child: Text(section.subtitle,
                maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant)),
          );
          Widget banner;
          switch (v % 4) {
            case 0: // dégradé horizontal + filet épais
              banner = Container(
                height: 48,
                padding: const EdgeInsets.symmetric(horizontal: 14),
                decoration: BoxDecoration(
                  gradient: LinearGradient(colors: [a.withValues(alpha: 0.30), a.withValues(alpha: 0.04)]),
                  border: Border(bottom: BorderSide(color: a, width: 2)),
                ),
                child: Row(children: [badge, const SizedBox(width: 12), title, const SizedBox(width: 12), sub]),
              );
              break;
            case 1: // bandeau plein couleur
              banner = Container(
                height: 46,
                padding: const EdgeInsets.symmetric(horizontal: 14),
                color: a,
                child: Row(children: [
                  Icon(section.selectedIcon, size: 20, color: onA),
                  const SizedBox(width: 10),
                  Text(section.label, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: onA)),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(section.subtitle,
                        maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: onA.withValues(alpha: 0.85))),
                  ),
                ]),
              );
              break;
            case 2: // liseré vertical + fond teinté
              banner = Container(
                height: 48,
                padding: const EdgeInsets.only(right: 14),
                decoration: BoxDecoration(
                  color: a.withValues(alpha: 0.12),
                  border: Border(left: BorderSide(color: a, width: 8)),
                ),
                child: Row(children: [const SizedBox(width: 12), badge, const SizedBox(width: 12), title, const SizedBox(width: 12), sub]),
              );
              break;
            default: // fond neutre, soulignement coloré épais
              banner = Container(
                height: 48,
                padding: const EdgeInsets.symmetric(horizontal: 14),
                decoration: BoxDecoration(
                  color: cs.surfaceContainerLow,
                  border: Border(bottom: BorderSide(color: a, width: 4)),
                ),
                child: Row(children: [badge, const SizedBox(width: 12), title, const SizedBox(width: 12), sub]),
              );
          }
          // Fond de la page teinté différemment selon la section.
          const tint = 0.0;
          return ColoredBox(
            color: Color.alphaBlend(a.withValues(alpha: tint), themed.scaffoldBackgroundColor),
            child: Column(children: [banner, Expanded(child: child)]),
          );
        },
      ),
    );
  }
}

/// Petit nuage dans la barre du haut : vert = synchronisé récemment, orange = un
/// peu ancien, rouge = synchro en retard. N'apparaît qu'une fois la synchro utilisée.
class _SyncIndicator extends StatefulWidget {
  const _SyncIndicator();

  @override
  State<_SyncIndicator> createState() => _SyncIndicatorState();
}

class _SyncIndicatorState extends State<_SyncIndicator> {
  Timer? _timer;
  DateTime? _last;
  bool _enabled = false;

  @override
  void initState() {
    super.initState();
    _refresh();
    _timer = Timer.periodic(const Duration(seconds: 30), (_) => _refresh());
  }

  Future<void> _refresh() async {
    try {
      final service = SyncService();
      final last = await service.lastSyncAt();
      final used = await service.hasSyncedBefore();
      if (!mounted) return;
      setState(() {
        _last = last;
        _enabled = used;
      });
    } catch (_) {}
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_enabled) return const SizedBox.shrink();
    final last = _last;
    final age = last == null ? const Duration(days: 365) : DateTime.now().difference(last);
    final Color color = age < const Duration(minutes: 15)
        ? const Color(0xFF089981)
        : (age < const Duration(hours: 24) ? const Color(0xFFF0B90B) : const Color(0xFFF23645));
    String when = 'jamais';
    if (last != null) {
      when = age.inMinutes < 1
          ? 'à l\'instant'
          : (age.inHours < 1
              ? 'il y a ${age.inMinutes} min'
              : (age.inDays < 1 ? 'il y a ${age.inHours} h' : 'il y a ${age.inDays} j'));
    }
    return Tooltip(
      message: 'Dernière synchronisation : $when',
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8),
        child: Icon(age < const Duration(hours: 24) ? Icons.cloud_done_outlined : Icons.cloud_off_outlined, color: color, size: 20),
      ),
    );
  }
}

/// Icône dans la barre du haut montrant combien de campagnes d'envoi
/// tournent actuellement en arrière-plan. Cliquer ouvre la liste, chacune
/// s'ouvre dans son propre panneau de suivi sans bloquer le reste de l'app.
class _SendJobsIndicator extends StatefulWidget {
  const _SendJobsIndicator();

  @override
  State<_SendJobsIndicator> createState() => _SendJobsIndicatorState();
}

class _SendJobsIndicatorState extends State<_SendJobsIndicator> {
  @override
  void initState() {
    super.initState();
    SendJobsManager.instance.addListener(_onChange);
  }

  @override
  void dispose() {
    SendJobsManager.instance.removeListener(_onChange);
    super.dispose();
  }

  void _onChange() {
    if (mounted) setState(() {});
  }

  void _openJobsList() {
    showModalBottomSheet(
      context: context,
      builder: (context) {
        final jobs = SendJobsManager.instance.jobs;
        if (jobs.isEmpty) {
          return const Padding(
            padding: EdgeInsets.all(24),
            child: Text('Aucun envoi en cours ou récent.'),
          );
        }
        return ListView(
          shrinkWrap: true,
          children: jobs.reversed.map((job) {
            return ListTile(
              leading: Icon(job.queue.isRunning ? Icons.sync : Icons.check_circle_outline,
                  color: job.queue.isRunning ? Colors.blue : Colors.green),
              title: Text(job.label),
              subtitle: Text(job.queue.isRunning
                  ? '${job.queue.sentCount}/${job.queue.totalCount} envoyés'
                  : 'Terminé : ${job.queue.sentCount} envoyé(s), ${job.queue.failedCount} échec(s)'),
              onTap: () {
                Navigator.pop(context);
                showDialog(
                  context: context,
                  barrierDismissible: true,
                  builder: (context) => BulkSendProgressPanel(queue: job.queue),
                );
              },
            );
          }).toList(),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final count = SendJobsManager.instance.activeCount;
    return IconButton(
      tooltip: 'Envois en cours',
      onPressed: _openJobsList,
      icon: Badge(
        label: Text('$count'),
        isLabelVisible: count > 0,
        child: const Icon(Icons.mark_email_read_outlined),
      ),
    );
  }
}

class _PlaceholderScreen extends StatelessWidget {
  final String title;
  const _PlaceholderScreen({required this.title});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Text(
        title,
        style: Theme.of(context).textTheme.headlineMedium,
      ),
    );
  }
}
