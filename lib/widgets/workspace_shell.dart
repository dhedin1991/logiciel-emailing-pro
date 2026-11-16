import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import '../services/compose_prefill.dart';
import '../services/theme_service.dart';

/// Une section de l'application pouvant s'ouvrir dans l'espace de travail.
class WorkspaceSection {
  final String label;
  final IconData icon;
  final IconData selectedIcon;
  final Color accent;
  const WorkspaceSection(this.label, this.icon, this.selectedIcon, this.accent);
}

class _WinState {
  final int section;
  int seq;
  Rect rect;
  bool minimized;
  bool maximized;
  _WinState(this.section, this.rect, {this.seq = 0, this.minimized = false, this.maximized = false});

  Map<String, dynamic> toJson() => {
        's': section,
        'q': seq,
        'x': rect.left,
        'y': rect.top,
        'w': rect.width,
        'h': rect.height,
        'min': minimized,
        'max': maximized,
      };
}

/// Espace de travail (Windows) avec quatre façons d'organiser les sections ouvertes,
/// au choix de l'utilisateur :
///  - Onglets : alignés en haut comme dans un navigateur, un seul visible à la fois ;
///  - Fenêtres flottantes : déplaçables, redimensionnables, réductibles ;
///  - Colonnes : les sections ouvertes côte à côte, fixes ;
///  - Mosaïque : les sections ouvertes en grille, fixes.
/// L'accueil est permanent (jamais fermé). La disposition est mémorisée.
class WorkspaceShell extends StatefulWidget {
  final List<WorkspaceSection> sections;
  final Widget Function(BuildContext context, int section, void Function(int) open) buildSection;
  final Widget Function(int index, bool selected) iconBuilder;
  final Widget brand;
  final Widget? trailing;
  final int pinnedSection;
  final int composeSection;

  const WorkspaceShell({
    super.key,
    required this.sections,
    required this.buildSection,
    required this.iconBuilder,
    required this.brand,
    this.trailing,
    this.pinnedSection = 0,
    this.composeSection = 3,
  });

  @override
  State<WorkspaceShell> createState() => WorkspaceShellState();
}

class WorkspaceShellState extends State<WorkspaceShell> {
  static const double _minW = 420;
  static const double _minH = 280;
  static const double _titleH = 32;

  final List<_WinState> _wins = [];
  final Map<int, Widget> _cache = {};
  final Map<int, int> _gen = {};
  final List<_WinState> _saved = [];
  Size _area = Size.zero;
  bool _layoutLoaded = false;
  bool _initDone = false;
  int _seqCounter = 0;

  AppLayoutMode get _mode => ThemeService.instance.layoutMode;

  @override
  void initState() {
    super.initState();
    ThemeService.instance.addListener(_onTheme);
    _loadLayout();
  }

  @override
  void dispose() {
    ThemeService.instance.removeListener(_onTheme);
    super.dispose();
  }

  void _onTheme() {
    if (mounted) setState(() {});
  }

  Future<File> _file() async {
    final dir = await getApplicationSupportDirectory();
    return File('${dir.path}/workspace_layout.json');
  }

  Future<void> _loadLayout() async {
    try {
      final f = await _file();
      if (await f.exists()) {
        final data = jsonDecode(await f.readAsString());
        if (data is Map && data['wins'] is List) {
          var n = 0;
          for (final e in (data['wins'] as List)) {
            try {
              if (e is! Map) continue;
              final s = (e['s'] as num?)?.toInt();
              if (s == null || s < 0 || s >= widget.sections.length) continue;
              if (_saved.any((w) => w.section == s)) continue;
              _saved.add(_WinState(
                s,
                Rect.fromLTWH(
                  (e['x'] as num?)?.toDouble() ?? 0,
                  (e['y'] as num?)?.toDouble() ?? 0,
                  (e['w'] as num?)?.toDouble() ?? _minW,
                  (e['h'] as num?)?.toDouble() ?? _minH,
                ),
                seq: (e['q'] as num?)?.toInt() ?? n,
                minimized: e['min'] == true,
                maximized: e['max'] == true,
              ));
              n++;
            } catch (_) {}
          }
        }
      }
    } catch (_) {
      // Disposition absente ou illisible : on repart de l'accueil seul.
    }
    if (mounted) setState(() => _layoutLoaded = true);
  }

  Future<void> _save() async {
    try {
      final f = await _file();
      await f.writeAsString(jsonEncode({'wins': _wins.map((w) => w.toJson()).toList()}));
    } catch (_) {
      // Non bloquant : la disposition reste valable pour la session.
    }
  }

  void _initWindows() {
    _wins.addAll(_saved);
    if (!_wins.any((w) => w.section == widget.pinnedSection)) {
      _wins.insert(0, _WinState(widget.pinnedSection, Rect.zero, maximized: true));
    }
    // Numéros d'ordre uniques et stables (ordre des onglets).
    final sorted = [..._wins]..sort((a, b) => a.seq.compareTo(b.seq));
    for (var i = 0; i < sorted.length; i++) {
      sorted[i].seq = i;
    }
    _seqCounter = sorted.length;
    // L'accueil est toujours le premier onglet.
    final pinned = _wins.firstWhere((w) => w.section == widget.pinnedSection);
    for (final w in _wins) {
      if (w.seq < pinned.seq) w.seq++;
    }
    pinned.seq = 0;
    pinned.minimized = false;
  }

  Rect _defaultRect(int k) => Rect.fromLTWH(
        24.0 + (k % 8) * 32,
        16.0 + (k % 8) * 32,
        math.max(_minW, _area.width * 0.62),
        math.max(_minH, _area.height * 0.78),
      );

  /// Rectangle affiché en mode flottant : jamais plus petit que le minimum ni hors de la zone.
  Rect _clamped(Rect r) {
    final w = math.min(_area.width, math.max(_minW, r.width));
    final h = math.min(_area.height, math.max(_minH, r.height));
    final left = math.max(0.0, math.min(r.left, _area.width - w));
    final top = math.max(0.0, math.min(r.top, _area.height - h));
    return Rect.fromLTWH(left, top, w, h);
  }

  bool _isPinned(_WinState w) => w.section == widget.pinnedSection;

  /// Fenêtre « au premier plan » (la dernière non réduite).
  _WinState? get _active {
    for (var i = _wins.length - 1; i >= 0; i--) {
      if (!_wins[i].minimized) return _wins[i];
    }
    return null;
  }

  List<_WinState> get _bySeq => [..._wins]..sort((a, b) => a.seq.compareTo(b.seq));

  // ---- Actions (publiques : utilisées par les raccourcis clavier) ----

  /// Une section qu'on rouvre repart de données fraîches (elles ont pu changer ailleurs : envois,
  /// contacts, modèles...). Rédaction garde le message en cours : elle ne se reconstruit que si on lui
  /// transmet des contacts ou un brouillon, sinon elle recharge seulement ses listes.
  void _refreshSection(int section) {
    if (section == widget.composeSection) {
      if (ComposePrefill.instance.hasPending) {
        _cache.remove(section);
        _gen[section] = (_gen[section] ?? 0) + 1;
      } else {
        ComposePrefill.instance.activated.value++;
      }
      return;
    }
    _cache.remove(section);
    _gen[section] = (_gen[section] ?? 0) + 1;
  }

  void open(int section) {
    final idx = _wins.indexWhere((w) => w.section == section);
    setState(() {
      if (idx >= 0) {
        _refreshSection(section);
        final w = _wins.removeAt(idx);
        w.minimized = false;
        _wins.add(w);
      } else {
        _wins.add(_WinState(section, _defaultRect(_wins.length), seq: _seqCounter++));
      }
    });
    _save();
  }

  void closeTop() {
    final a = _active;
    if (a != null && !_isPinned(a)) _close(a);
  }

  /// Passe à l'onglet suivant (Ctrl+Tab).
  void cycle() {
    final list = _bySeq.where((w) => !w.minimized).toList();
    if (list.length < 2) return;
    final a = _active;
    final i = a == null ? -1 : list.indexOf(a);
    _bringToFront(list[(i + 1) % list.length]);
  }

  void _bringToFront(_WinState w, {bool refresh = true}) {
    setState(() {
      if (refresh && _mode == AppLayoutMode.tabs && !identical(_active, w)) _refreshSection(w.section);
      w.minimized = false;
      _wins.remove(w);
      _wins.add(w);
    });
    _save();
  }

  void _close(_WinState w) {
    if (_isPinned(w)) return;
    setState(() {
      _wins.remove(w);
      _cache.remove(w.section);
    });
    _save();
  }

  void _toggleMin(_WinState w) {
    setState(() {
      w.minimized = !w.minimized;
      _wins.remove(w);
      if (w.minimized) {
        _wins.insert(0, w);
      } else {
        _wins.add(w);
      }
    });
    _save();
  }

  void _toggleMax(_WinState w) {
    setState(() {
      w.maximized = !w.maximized;
      if (!w.maximized && w.rect.width < _minW) {
        w.rect = _defaultRect(_wins.indexOf(w));
      }
    });
    _save();
  }

  /// Rangement des fenêtres flottantes.
  void _arrange(String mode) {
    if (mode == 'minimize') {
      setState(() {
        for (final w in _wins) {
          if (!_isPinned(w)) w.minimized = true;
        }
      });
      _save();
      return;
    }
    final vis = _wins.where((w) => !w.minimized).toList();
    if (vis.isEmpty) return;
    setState(() {
      final cols = math.sqrt(vis.length).ceil();
      final rows = (vis.length / cols).ceil();
      for (var k = 0; k < vis.length; k++) {
        final w = vis[k];
        w.maximized = false;
        if (mode == 'cascade') {
          w.rect = Rect.fromLTWH(
            16.0 + (k % 8) * 32,
            12.0 + (k % 8) * 32,
            math.max(_minW, _area.width * 0.6),
            math.max(_minH, _area.height * 0.75),
          );
        } else {
          final cw = _area.width / cols;
          final ch = _area.height / rows;
          w.rect = Rect.fromLTWH((k % cols) * cw + 3, (k ~/ cols) * ch + 3, cw - 6, ch - 6);
        }
      }
    });
    _save();
  }

  void _move(_WinState w, Offset delta) {
    setState(() {
      final r = _clamped(w.rect).shift(delta);
      final left = math.max(-(r.width - 80), math.min(r.left, _area.width - 80));
      final top = math.max(0.0, math.min(r.top, _area.height - _titleH));
      w.rect = Rect.fromLTWH(left, top, r.width, r.height);
    });
  }

  void _resize(_WinState w, double dx, double dy) {
    setState(() {
      final r = _clamped(w.rect);
      w.rect = Rect.fromLTWH(r.left, r.top, math.max(_minW, r.width + dx), math.max(_minH, r.height + dy));
    });
  }

  /// Rectangle d'une fenêtre selon le mode d'affichage ; null = masquée.
  Rect? _rectFor(_WinState w) {
    if (w.minimized) return null;
    switch (_mode) {
      case AppLayoutMode.tabs:
        return identical(w, _active) ? Offset.zero & _area : null;
      case AppLayoutMode.floating:
        return w.maximized ? Offset.zero & _area : _clamped(w.rect);
      case AppLayoutMode.columns:
        final list = _bySeq.where((x) => !x.minimized).toList();
        final i = list.indexOf(w);
        final cw = _area.width / list.length;
        return Rect.fromLTWH(i * cw + 3, 3, cw - 6, _area.height - 6);
      case AppLayoutMode.mosaic:
        final list = _bySeq.where((x) => !x.minimized).toList();
        final i = list.indexOf(w);
        final cols = math.sqrt(list.length).ceil();
        final rows = (list.length / cols).ceil();
        final cw = _area.width / cols;
        final ch = _area.height / rows;
        return Rect.fromLTWH((i % cols) * cw + 3, (i ~/ cols) * ch + 3, cw - 6, ch - 6);
    }
  }

  // ---- Construction de l'interface ----

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    if (!_layoutLoaded) return const Center(child: CircularProgressIndicator());
    return Column(
      children: [
        _topBar(cs),
        _tabStrip(cs),
        Expanded(
          child: Row(
            children: [
              _rail(cs),
              VerticalDivider(width: 1, color: cs.outlineVariant),
              Expanded(
                child: LayoutBuilder(
                  builder: (context, c) {
                    _area = Size(c.maxWidth, c.maxHeight);
                    if (!_initDone) {
                      _initDone = true;
                      _initWindows();
                      WidgetsBinding.instance.addPostFrameCallback((_) {
                        if (mounted) setState(() {});
                      });
                    }
                    return _workspace(cs);
                  },
                ),
              ),
            ],
          ),
        ),
        _statusBar(cs),
      ],
    );
  }

  Widget _modeSwitcher(ColorScheme cs) {
    const labels = {
      AppLayoutMode.tabs: 'Onglets',
      AppLayoutMode.floating: 'Fenêtres flottantes',
      AppLayoutMode.columns: 'Colonnes',
      AppLayoutMode.mosaic: 'Mosaïque',
    };
    return Container(
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        color: cs.surface,
        border: Border.all(color: cs.outlineVariant),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final m in AppLayoutMode.values)
            InkWell(
              borderRadius: BorderRadius.circular(6),
              onTap: () => ThemeService.instance.setLayoutMode(m),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: _mode == m ? cs.primary : Colors.transparent,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  labels[m]!,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: _mode == m ? cs.onPrimary : cs.onSurfaceVariant,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _topBar(ColorScheme cs) {
    Widget arrangeButton(IconData icon, String label, String mode) => TextButton.icon(
          onPressed: () => _arrange(mode),
          icon: Icon(icon, size: 16),
          label: Text(label),
          style: TextButton.styleFrom(
            foregroundColor: cs.onSurface,
            textStyle: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
          ),
        );
    return Container(
      height: 50,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(
        color: cs.surfaceContainerLow,
        border: Border(bottom: BorderSide(color: cs.outlineVariant)),
      ),
      child: Row(
        children: [
          widget.brand,
          const SizedBox(width: 8),
          Text('Emailing Pro', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14, color: cs.onSurface)),
          const SizedBox(width: 16),
          _modeSwitcher(cs),
          const SizedBox(width: 8),
          Expanded(
            child: _mode == AppLayoutMode.floating
                ? SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        arrangeButton(Icons.layers_outlined, 'Cascade', 'cascade'),
                        arrangeButton(Icons.grid_view_outlined, 'Grille', 'tile'),
                        arrangeButton(Icons.minimize, 'Tout réduire', 'minimize'),
                      ],
                    ),
                  )
                : const SizedBox.shrink(),
          ),
          FilledButton.icon(
            onPressed: () => open(widget.composeSection),
            icon: const Icon(Icons.add, size: 18),
            label: const Text('Nouvelle campagne'),
            style: FilledButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              textStyle: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
            ),
          ),
          if (widget.trailing != null) ...[const SizedBox(width: 8), widget.trailing!],
        ],
      ),
    );
  }

  /// Barre d'onglets « navigateur » : l'accueil est épinglé en premier.
  Widget _tabStrip(ColorScheme cs) {
    final active = _active;
    return Container(
      height: 42,
      width: double.infinity,
      decoration: BoxDecoration(
        color: cs.surfaceContainerLow,
        border: Border(bottom: BorderSide(color: cs.outlineVariant)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.only(left: 10),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [for (final w in _bySeq) _tab(w, identical(w, active), cs)],
              ),
            ),
          ),
          PopupMenuButton<int>(
            tooltip: 'Ouvrir une section dans un nouvel onglet',
            icon: Icon(Icons.add, color: cs.onSurfaceVariant),
            onSelected: open,
            itemBuilder: (_) => [
              for (var i = 0; i < widget.sections.length; i++)
                PopupMenuItem<int>(
                  value: i,
                  child: Row(
                    children: [
                      Icon(widget.sections[i].icon, size: 18, color: cs.primary),
                      const SizedBox(width: 10),
                      Text(widget.sections[i].label),
                    ],
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _tab(_WinState w, bool active, ColorScheme cs) {
    final section = widget.sections[w.section];
    return Padding(
      padding: const EdgeInsets.only(right: 2),
      child: Material(
        color: active ? cs.surface : cs.surfaceContainerHigh,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(8)),
        child: InkWell(
          borderRadius: const BorderRadius.vertical(top: Radius.circular(8)),
          onTap: () => _bringToFront(w),
          child: Container(
            height: 36,
            padding: EdgeInsets.only(left: 12, right: _isPinned(w) ? 12 : 4),
            decoration: BoxDecoration(
              border: Border(top: BorderSide(color: active ? cs.primary : Colors.transparent, width: 3)),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(section.selectedIcon, size: 15, color: cs.primary),
                const SizedBox(width: 8),
                Text(
                  _isPinned(w) ? 'Accueil' : section.label,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: active ? cs.onSurface : cs.onSurfaceVariant,
                    fontStyle: w.minimized ? FontStyle.italic : FontStyle.normal,
                  ),
                ),
                if (!_isPinned(w))
                  IconButton(
                    onPressed: () => _close(w),
                    icon: const Icon(Icons.close, size: 14),
                    tooltip: 'Fermer l\'onglet',
                    visualDensity: VisualDensity.compact,
                    constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                    padding: EdgeInsets.zero,
                    color: cs.onSurfaceVariant,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _rail(ColorScheme cs) {
    final top = _active?.section ?? -1;
    return Container(
      width: 52,
      color: cs.surfaceContainerLow,
      child: ListView(
        padding: const EdgeInsets.symmetric(vertical: 6),
        children: [
          for (var i = 0; i < widget.sections.length; i++)
            Tooltip(
              message: widget.sections[i].label,
              child: InkWell(
                onTap: () => open(i),
                child: Container(
                  height: 44,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: top == i ? cs.primary.withValues(alpha: 0.18) : Colors.transparent,
                    border: Border(
                      left: BorderSide(color: top == i ? cs.primary : Colors.transparent, width: 3),
                    ),
                  ),
                  child: IconTheme(
                    data: IconThemeData(
                      color: top == i ? cs.primary : cs.onSurfaceVariant,
                      size: 22,
                    ),
                    child: widget.iconBuilder(i, top == i),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _statusBar(ColorScheme cs) {
    final count = _wins.length;
    final zoom = ThemeService.instance.zoom;
    Widget zoomButton(IconData icon, String tip, VoidCallback? onTap) => IconButton(
          onPressed: onTap,
          icon: Icon(icon, size: 14),
          tooltip: tip,
          visualDensity: VisualDensity.compact,
          constraints: const BoxConstraints(minWidth: 26, minHeight: 22),
          padding: EdgeInsets.zero,
          color: cs.onSurfaceVariant,
        );
    return Container(
      height: 28,
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(
        color: cs.surfaceContainerLow,
        border: Border(top: BorderSide(color: cs.outlineVariant)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              '$count section${count > 1 ? 's' : ''} ouverte${count > 1 ? 's' : ''}'
              ' · Ctrl+N nouvelle campagne · Ctrl+W fermer · Ctrl+Tab changer d\'onglet',
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 11.5, color: cs.onSurfaceVariant),
            ),
          ),
          zoomButton(Icons.remove, 'Réduire le zoom (min. 75 %)',
              zoom > ThemeService.minZoom + 0.001 ? () => ThemeService.instance.setZoom(zoom - 0.05) : null),
          InkWell(
            onTap: () => ThemeService.instance.setZoom(1.0),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              child: Text(
                '${(zoom * 100).round()} %',
                style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: cs.onSurface),
              ),
            ),
          ),
          zoomButton(Icons.add, 'Augmenter le zoom (max. 150 %)',
              zoom < ThemeService.maxZoom - 0.001 ? () => ThemeService.instance.setZoom(zoom + 0.05) : null),
        ],
      ),
    );
  }

  Widget _workspace(ColorScheme cs) {
    final active = _active;
    return Stack(
      clipBehavior: Clip.hardEdge,
      children: [
        Positioned.fill(child: ColoredBox(color: cs.surfaceContainerLowest)),
        for (final w in _wins) _window(w, identical(w, active), cs),
      ],
    );
  }

  Widget _window(_WinState w, bool active, ColorScheme cs) {
    final rect = _rectFor(w);
    final visible = rect != null;
    final r = rect ?? Rect.zero;
    final content = KeyedSubtree(
      key: ValueKey('c-${w.section}-${_gen[w.section] ?? 0}'),
      child: _cache.putIfAbsent(w.section, () => widget.buildSection(context, w.section, open)),
    );
    final tabs = _mode == AppLayoutMode.tabs;
    final floating = _mode == AppLayoutMode.floating;
    final fullBleed = tabs || (floating && w.maximized);
    final radius = fullBleed ? 0.0 : 6.0;
    final accent = cs.primary;
    return Positioned.fromRect(
      key: ValueKey('win-${w.section}'),
      rect: r,
      child: Offstage(
        offstage: !visible,
        child: Listener(
          behavior: HitTestBehavior.translucent,
          onPointerDown: (_) {
            if (floating && _wins.isNotEmpty && !identical(_wins.last, w)) _bringToFront(w, refresh: false);
          },
          child: Stack(
            children: [
              Container(
                decoration: BoxDecoration(
                  color: cs.surface,
                  borderRadius: BorderRadius.circular(radius),
                  border: fullBleed ? null : Border.all(color: active ? accent : cs.outlineVariant),
                  boxShadow: floating && !fullBleed
                      ? [BoxShadow(color: Colors.black.withValues(alpha: 0.45), blurRadius: 18, offset: const Offset(0, 6))]
                      : null,
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(math.max(0.0, radius - 1)),
                  child: Column(
                    children: [
                      if (!tabs) _titleBar(w, active, floating, cs),
                      Expanded(
                        child: Material(
                          color: cs.surface,
                          child: MediaQuery(
                            // Les écrans à l'intérieur adaptent leur mise en page à la taille de LEUR zone.
                            data: MediaQuery.of(context).copyWith(
                              size: Size(r.width, math.max(0.0, r.height - (tabs ? 0 : _titleH))),
                            ),
                            child: content,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              if (floating && !w.maximized && visible) ..._resizeHandles(w),
            ],
          ),
        ),
      ),
    );
  }

  Widget _titleBar(_WinState w, bool active, bool floating, ColorScheme cs) {
    final section = widget.sections[w.section];
    final bg = active ? cs.primary : cs.surfaceContainerHigh;
    final fg = active ? cs.onPrimary : cs.onSurface;
    Widget btn(IconData icon, String tip, VoidCallback onTap) => Tooltip(
          message: tip,
          child: InkWell(
            onTap: onTap,
            child: SizedBox(width: 34, height: _titleH, child: Icon(icon, size: 15, color: fg)),
          ),
        );
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onDoubleTap: floating ? () => _toggleMax(w) : null,
      onPanUpdate: floating && !w.maximized ? (d) => _move(w, d.delta) : null,
      onPanEnd: floating ? (_) => _save() : null,
      child: Material(
        color: bg,
        child: SizedBox(
          height: _titleH,
          child: Row(
            children: [
              const SizedBox(width: 10),
              Icon(section.selectedIcon, size: 16, color: fg),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  section.label,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: fg, fontWeight: FontWeight.w600, fontSize: 12.5),
                ),
              ),
              if (floating && !_isPinned(w)) btn(Icons.remove, 'Réduire', () => _toggleMin(w)),
              if (floating)
                btn(w.maximized ? Icons.filter_none : Icons.crop_square, w.maximized ? 'Restaurer' : 'Agrandir', () => _toggleMax(w)),
              if (!_isPinned(w)) btn(Icons.close, 'Fermer', () => _close(w)),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _resizeHandles(_WinState w) {
    return [
      Positioned(
        right: 0,
        top: _titleH,
        bottom: 12,
        width: 6,
        child: MouseRegion(
          cursor: SystemMouseCursors.resizeLeftRight,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onPanUpdate: (d) => _resize(w, d.delta.dx, 0),
            onPanEnd: (_) => _save(),
          ),
        ),
      ),
      Positioned(
        left: 0,
        right: 12,
        bottom: 0,
        height: 6,
        child: MouseRegion(
          cursor: SystemMouseCursors.resizeUpDown,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onPanUpdate: (d) => _resize(w, 0, d.delta.dy),
            onPanEnd: (_) => _save(),
          ),
        ),
      ),
      Positioned(
        right: 0,
        bottom: 0,
        width: 14,
        height: 14,
        child: MouseRegion(
          cursor: SystemMouseCursors.resizeUpLeftDownRight,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onPanUpdate: (d) => _resize(w, d.delta.dx, d.delta.dy),
            onPanEnd: (_) => _save(),
          ),
        ),
      ),
    ];
  }
}
