import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';

/// Une section de l'application pouvant s'ouvrir dans sa propre fenêtre.
class WorkspaceSection {
  final String label;
  final IconData icon;
  final IconData selectedIcon;
  const WorkspaceSection(this.label, this.icon, this.selectedIcon);
}

class _WinState {
  final int section;
  Rect rect;
  bool minimized;
  bool maximized;
  _WinState(this.section, this.rect, {this.minimized = false, this.maximized = false});

  Map<String, dynamic> toJson() => {
        's': section,
        'x': rect.left,
        'y': rect.top,
        'w': rect.width,
        'h': rect.height,
        'min': minimized,
        'max': maximized,
      };
}

/// Espace de travail à fenêtres multiples (style MT5) : plusieurs sections
/// ouvertes en même temps, chacune dans sa fenêtre déplaçable, redimensionnable,
/// réductible. La disposition est enregistrée et retrouvée au prochain démarrage.
class WorkspaceShell extends StatefulWidget {
  final List<WorkspaceSection> sections;
  final Widget Function(BuildContext context, int section, void Function(int) open) buildSection;
  final Widget Function(int index, bool selected) iconBuilder;
  final Widget brand;
  final Widget? trailing;
  final int initialSection;
  final int composeSection;

  const WorkspaceShell({
    super.key,
    required this.sections,
    required this.buildSection,
    required this.iconBuilder,
    required this.brand,
    this.trailing,
    this.initialSection = 0,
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
  final List<_WinState> _saved = [];
  Size _area = Size.zero;
  bool _layoutLoaded = false;
  bool _initDone = false;

  @override
  void initState() {
    super.initState();
    _loadLayout();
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
                minimized: e['min'] == true,
                maximized: e['max'] == true,
              ));
            } catch (_) {}
          }
        }
      }
    } catch (_) {
      // Disposition absente ou illisible : on repart d'une fenêtre d'accueil.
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
    if (_saved.isNotEmpty) {
      _wins.addAll(_saved);
    } else {
      _wins.add(_WinState(widget.initialSection, Rect.zero, maximized: true));
    }
  }

  Rect _defaultRect(int k) => Rect.fromLTWH(
        24.0 + (k % 8) * 32,
        16.0 + (k % 8) * 32,
        math.max(_minW, _area.width * 0.62),
        math.max(_minH, _area.height * 0.78),
      );

  /// Rectangle réellement affiché : jamais plus petit que le minimum ni hors de la zone.
  Rect _clamped(Rect r) {
    final w = math.min(_area.width, math.max(_minW, r.width));
    final h = math.min(_area.height, math.max(_minH, r.height));
    final left = math.max(0.0, math.min(r.left, _area.width - w));
    final top = math.max(0.0, math.min(r.top, _area.height - h));
    return Rect.fromLTWH(left, top, w, h);
  }

  // ---- Actions (publiques : utilisées par les raccourcis clavier) ----

  void open(int section) {
    final idx = _wins.indexWhere((w) => w.section == section);
    setState(() {
      if (idx >= 0) {
        final w = _wins.removeAt(idx);
        w.minimized = false;
        _wins.add(w);
      } else {
        _wins.add(_WinState(section, _defaultRect(_wins.length)));
      }
    });
    _save();
  }

  void closeTop() {
    final i = _wins.lastIndexWhere((w) => !w.minimized);
    if (i >= 0) _close(_wins[i]);
  }

  void cycle() {
    final visible = _wins.where((w) => !w.minimized).toList();
    if (visible.length < 2) return;
    _bringToFront(visible.first);
  }

  void _bringToFront(_WinState w) {
    setState(() {
      _wins.remove(w);
      _wins.add(w);
    });
    _save();
  }

  void _close(_WinState w) {
    setState(() {
      _wins.remove(w);
      _cache.remove(w.section);
    });
    _save();
  }

  void _toggleMin(_WinState w) {
    setState(() {
      w.minimized = !w.minimized;
      if (w.minimized) {
        // la fenêtre suivante devient la première
        _wins.remove(w);
        _wins.insert(0, w);
      } else {
        _wins.remove(w);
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

  void _arrange(String mode) {
    if (mode == 'minimize') {
      setState(() {
        for (final w in _wins) {
          w.minimized = true;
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
        } else if (mode == 'tile') {
          final cw = _area.width / cols;
          final ch = _area.height / rows;
          w.rect = Rect.fromLTWH((k % cols) * cw + 3, (k ~/ cols) * ch + 3, cw - 6, ch - 6);
        } else {
          final cw = _area.width / vis.length;
          w.rect = Rect.fromLTWH(k * cw + 3, 3, cw - 6, _area.height - 6);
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

  Widget _topBar(ColorScheme cs) {
    Widget layoutButton(IconData icon, String label, String mode) => TextButton.icon(
          onPressed: () => _arrange(mode),
          icon: Icon(icon, size: 16),
          label: Text(label),
          style: TextButton.styleFrom(
            foregroundColor: cs.onSurface,
            textStyle: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
          ),
        );
    return Container(
      height: 48,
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
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  layoutButton(Icons.layers_outlined, 'Cascade', 'cascade'),
                  layoutButton(Icons.grid_view_outlined, 'Mosaïque', 'tile'),
                  layoutButton(Icons.view_column_outlined, 'Colonnes', 'columns'),
                  layoutButton(Icons.minimize, 'Tout réduire', 'minimize'),
                ],
              ),
            ),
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

  Widget _tabStrip(ColorScheme cs) {
    return Container(
      height: 38,
      width: double.infinity,
      decoration: BoxDecoration(
        color: cs.surfaceContainerLow,
        border: Border(bottom: BorderSide(color: cs.outlineVariant)),
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.only(left: 8, top: 6),
        child: Row(
          children: [
            for (var i = 0; i < _wins.length; i++) _tab(_wins[i], i == _wins.length - 1 && !_wins[i].minimized, cs),
          ],
        ),
      ),
    );
  }

  Widget _tab(_WinState w, bool active, ColorScheme cs) {
    final label = widget.sections[w.section].label;
    return Padding(
      padding: const EdgeInsets.only(right: 2),
      child: Material(
        color: active ? cs.surface : cs.surfaceContainerHigh,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(6)),
        child: InkWell(
          borderRadius: const BorderRadius.vertical(top: Radius.circular(6)),
          onTap: () {
            if (w.minimized) {
              _toggleMin(w);
            } else {
              _bringToFront(w);
            }
          },
          child: Container(
            padding: const EdgeInsets.only(left: 12, right: 4),
            decoration: BoxDecoration(
              border: Border(top: BorderSide(color: active ? cs.primary : Colors.transparent, width: 2)),
            ),
            child: Row(
              children: [
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: active ? cs.onSurface : cs.onSurfaceVariant,
                    fontStyle: w.minimized ? FontStyle.italic : FontStyle.normal,
                  ),
                ),
                IconButton(
                  onPressed: () => _close(w),
                  icon: const Icon(Icons.close, size: 14),
                  tooltip: 'Fermer',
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
    final topSection = _wins.isNotEmpty && !_wins.last.minimized ? _wins.last.section : -1;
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
                    color: topSection == i ? cs.surfaceContainerHigh : Colors.transparent,
                    border: Border(
                      left: BorderSide(color: topSection == i ? cs.primary : Colors.transparent, width: 3),
                    ),
                  ),
                  child: IconTheme(
                    data: IconThemeData(
                      color: topSection == i ? cs.onSurface : cs.onSurfaceVariant,
                      size: 22,
                    ),
                    child: widget.iconBuilder(i, topSection == i),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _statusBar(ColorScheme cs) {
    final open = _wins.length;
    final minimized = _wins.where((w) => w.minimized).length;
    return Container(
      height: 26,
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      alignment: Alignment.centerLeft,
      decoration: BoxDecoration(
        color: cs.surfaceContainerLow,
        border: Border(top: BorderSide(color: cs.outlineVariant)),
      ),
      child: Text(
        '$open fenêtre${open > 1 ? 's' : ''} ouverte${open > 1 ? 's' : ''}'
        '${minimized > 0 ? ' · $minimized réduite${minimized > 1 ? 's' : ''}' : ''}'
        ' · Ctrl+N nouvelle campagne · Ctrl+W fermer · Ctrl+Tab changer de fenêtre',
        style: TextStyle(fontSize: 11.5, color: cs.onSurfaceVariant),
      ),
    );
  }

  Widget _workspace(ColorScheme cs) {
    return Stack(
      clipBehavior: Clip.hardEdge,
      children: [
        Positioned.fill(child: ColoredBox(color: cs.surfaceContainerLowest)),
        if (_wins.isEmpty)
          Center(
            child: Text(
              'Aucune fenêtre ouverte.\nChoisissez une section à gauche.',
              textAlign: TextAlign.center,
              style: TextStyle(color: cs.onSurfaceVariant),
            ),
          ),
        for (var i = 0; i < _wins.length; i++) _window(_wins[i], i == _wins.length - 1 && !_wins[i].minimized, cs),
      ],
    );
  }

  Widget _window(_WinState w, bool active, ColorScheme cs) {
    final rect = w.maximized ? Offset.zero & _area : _clamped(w.rect);
    final content = _cache.putIfAbsent(w.section, () => widget.buildSection(context, w.section, open));
    final radius = w.maximized ? 0.0 : 6.0;
    return Positioned.fromRect(
      key: ValueKey('win-${w.section}'),
      rect: rect,
      child: Offstage(
        offstage: w.minimized,
        child: Listener(
          behavior: HitTestBehavior.translucent,
          onPointerDown: (_) {
            if (_wins.isNotEmpty && !identical(_wins.last, w)) _bringToFront(w);
          },
          child: Stack(
            children: [
              Container(
                decoration: BoxDecoration(
                  color: cs.surface,
                  borderRadius: BorderRadius.circular(radius),
                  border: Border.all(color: active ? cs.primary : cs.outlineVariant),
                  boxShadow: w.maximized
                      ? null
                      : [BoxShadow(color: Colors.black.withValues(alpha: 0.45), blurRadius: 18, offset: const Offset(0, 6))],
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(math.max(0.0, radius - 1)),
                  child: Column(
                    children: [
                      _titleBar(w, active, cs),
                      Expanded(
                        child: Material(
                          color: cs.surface,
                          child: MediaQuery(
                            // Les écrans à l'intérieur adaptent leur mise en page à la taille de LA FENÊTRE.
                            data: MediaQuery.of(context).copyWith(
                              size: Size(rect.width, math.max(0.0, rect.height - _titleH)),
                            ),
                            child: content,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              if (!w.maximized) ..._resizeHandles(w),
            ],
          ),
        ),
      ),
    );
  }

  Widget _titleBar(_WinState w, bool active, ColorScheme cs) {
    final bg = active ? cs.primary : cs.surfaceContainerHigh;
    final fg = active ? cs.onPrimary : cs.onSurface;
    final section = widget.sections[w.section];
    Widget btn(IconData icon, String tip, VoidCallback onTap) => Tooltip(
          message: tip,
          child: InkWell(
            onTap: onTap,
            child: SizedBox(width: 34, height: _titleH, child: Icon(icon, size: 15, color: fg)),
          ),
        );
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onDoubleTap: () => _toggleMax(w),
      onPanUpdate: w.maximized ? null : (d) => _move(w, d.delta),
      onPanEnd: (_) => _save(),
      child: Material(
        color: bg,
        child: SizedBox(
          height: _titleH,
          child: Row(
            children: [
              const SizedBox(width: 10),
              Icon(section.icon, size: 16, color: fg),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  section.label,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: fg, fontWeight: FontWeight.w600, fontSize: 12.5),
                ),
              ),
              btn(Icons.remove, 'Réduire', () => _toggleMin(w)),
              btn(w.maximized ? Icons.filter_none : Icons.crop_square, w.maximized ? 'Restaurer' : 'Agrandir', () => _toggleMax(w)),
              btn(Icons.close, 'Fermer', () => _close(w)),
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
