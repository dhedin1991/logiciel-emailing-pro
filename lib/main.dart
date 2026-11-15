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
import 'services/sync_service.dart';
import 'services/trash_restorers.dart';

void main() {
  // Police Inter intégrée à l'application (assets/google_fonts) : plus de
  // téléchargement à l'exécution, démarrage plus rapide et affichage hors ligne.
  GoogleFonts.config.allowRuntimeFetching = false;
  runApp(const EmailingProApp());
}

/// Palette du thème « Terminal » (sombre, type MT5 / TradingView).
const ColorScheme _terminalScheme = ColorScheme.dark(
  primary: Color(0xFF2962FF),
  onPrimary: Colors.white,
  primaryContainer: Color(0xFF1E3A8A),
  onPrimaryContainer: Colors.white,
  secondary: Color(0xFF089981),
  onSecondary: Colors.white,
  error: Color(0xFFF23645),
  onError: Colors.white,
  surface: Color(0xFF131722),
  onSurface: Color(0xFFD1D4DC),
  onSurfaceVariant: Color(0xFF9598A1),
  outline: Color(0xFF4A4F5E),
  outlineVariant: Color(0xFF2A2E39),
  surfaceContainerLowest: Color(0xFF0F121B),
  surfaceContainerLow: Color(0xFF1E222D),
  surfaceContainer: Color(0xFF1E222D),
  surfaceContainerHigh: Color(0xFF262B38),
  surfaceContainerHighest: Color(0xFF2A2E39),
);

ThemeData _buildTheme(Brightness brightness, Color seedColor, {bool terminal = false}) {
  final base = terminal
      ? ThemeData(colorScheme: _terminalScheme, useMaterial3: true, brightness: Brightness.dark)
      : ThemeData(
          colorSchemeSeed: seedColor,
          useMaterial3: true,
          brightness: brightness,
        );
  final textTheme = GoogleFonts.interTextTheme(base.textTheme);
  return base.copyWith(
    textTheme: textTheme,
    scaffoldBackgroundColor:
        brightness == Brightness.dark ? base.colorScheme.surface : base.colorScheme.surfaceContainerLowest,
    appBarTheme: AppBarTheme(
      backgroundColor: base.colorScheme.surface,
      foregroundColor: base.colorScheme.onSurface,
      elevation: 0,
      scrolledUnderElevation: 1,
      centerTitle: false,
      titleTextStyle: GoogleFonts.inter(
        fontSize: 20,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.2,
        color: base.colorScheme.onSurface,
      ),
    ),
    cardTheme: CardThemeData(
      elevation: 1,
      shadowColor: base.colorScheme.shadow.withValues(alpha: brightness == Brightness.dark ? 0.4 : 0.12),
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: base.colorScheme.outlineVariant.withValues(alpha: 0.6)),
      ),
      margin: const EdgeInsets.symmetric(vertical: 4),
    ),
    inputDecorationTheme: InputDecorationTheme(
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: BorderSide.none,
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: BorderSide(color: base.colorScheme.primary, width: 1.5),
      ),
      filled: true,
      fillColor: base.colorScheme.surfaceContainerLow,
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        textStyle: const TextStyle(fontWeight: FontWeight.w600),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
    ),
    chipTheme: base.chipTheme.copyWith(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      side: BorderSide(color: base.colorScheme.outlineVariant),
    ),
    dialogTheme: DialogThemeData(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
    ),
    navigationRailTheme: NavigationRailThemeData(
      backgroundColor: base.colorScheme.surfaceContainerLow,
      indicatorColor: base.colorScheme.primaryContainer,
      selectedIconTheme: IconThemeData(color: base.colorScheme.onPrimaryContainer),
    ),
    tabBarTheme: TabBarThemeData(
      labelColor: base.colorScheme.primary,
      unselectedLabelColor: base.colorScheme.onSurfaceVariant,
      indicatorColor: base.colorScheme.primary,
    ),
  );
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
        final seed = ThemeService.instance.preset.seedColor;
        final terminal = ThemeService.instance.isTerminal;
        return MaterialApp(
          title: 'Emailing Pro',
          debugShowCheckedModeBanner: false,
          theme: _buildTheme(Brightness.light, seed, terminal: terminal),
          darkTheme: _buildTheme(Brightness.dark, seed, terminal: terminal),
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

  @override
  void initState() {
    super.initState();
    registerTrashRestorers();
    TrashService.instance.refresh();
    _scheduler.start();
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
    super.dispose();
  }

  static const List<_Section> _sections = [
    _Section('Tableau de bord', Icons.dashboard_outlined, Icons.dashboard),
    _Section('Contacts', Icons.people_outline, Icons.people),
    _Section('Modèles', Icons.description_outlined, Icons.description),
    _Section('Rédaction', Icons.edit_outlined, Icons.edit),
    _Section('Historique', Icons.history_outlined, Icons.history),
    _Section('Statistiques', Icons.bar_chart_outlined, Icons.bar_chart),
    _Section('Paramètres', Icons.settings_outlined, Icons.settings),
    _Section('Brouillons', Icons.drafts_outlined, Icons.drafts),
    _Section('Corbeille', Icons.delete_outline, Icons.delete),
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
    if (index == 0) return DashboardScreen(onNavigate: go);
    if (index == 1) return ContactsHomeScreen(onNavigate: go);
    if (index == 2) return const TemplatesScreen();
    if (index == 3) return const ComposeScreen();
    if (index == 4) return const HistoryHomeScreen();
    if (index == 5) return const StatisticsScreen();
    if (index == 6) return const SettingsScreen();
    if (index == 7) return DraftsScreen(onNavigate: go);
    if (index == _trashIndex) return const TrashScreen();
    return _PlaceholderScreen(title: _sections[index].label);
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
      actions: const [_SyncIndicator(), _SendJobsIndicator(), SizedBox(width: 8)],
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
    if (_useWorkspace(context)) {
      return Scaffold(
        body: WorkspaceShell(
          key: _workspaceKey,
          sections: [for (final sec in _sections) WorkspaceSection(sec.label, sec.icon, sec.selectedIcon)],
          buildSection: (ctx, i, open) => _sectionWidget(i, open),
          iconBuilder: _iconFor,
          brand: _BrandMark(size: 22),
          trailing: const Row(mainAxisSize: MainAxisSize.min, children: [_SyncIndicator(), _SendJobsIndicator()]),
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
  const _Section(this.label, this.icon, this.selectedIcon);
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
