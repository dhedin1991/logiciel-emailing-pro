import 'dart:async';
import '../widgets/load_error_view.dart';
import 'package:flutter/material.dart';
import '../services/ab_test_storage.dart';
import '../services/account_storage.dart';
import '../services/reply_service.dart';
import '../services/history_storage.dart';
import '../widgets/skeleton_loader.dart';
import '../widgets/screen_header.dart';
import '../widgets/toast.dart';
import '../services/campaign_report_pdf.dart';
import '../services/export_helper.dart';

class StatisticsScreen extends StatefulWidget {
  const StatisticsScreen({super.key});

  @override
  State<StatisticsScreen> createState() => _StatisticsScreenState();
}

class _StatisticsScreenState extends State<StatisticsScreen> {
  bool _loading = true;
  List<MapEntry<String, int>> _byDay = [];
  List<MapEntry<String, int>> _byAccount = [];
  List<int> _last30DaysCounts = [];
  List<int> _byHour = List.filled(24, 0);
  int _totalSent = 0;
  int _totalErrors = 0;

  @override
  void initState() {
    super.initState();
    HistoryStorage.changes.addListener(_onHistoryChanged);
    _load();
  }

  String? _error;
  Timer? _debounce;

  /// Chargement protégé : une erreur ou un délai dépassé affiche un message avec « Réessayer » (jamais un écran vide).
  Future<void> _load() async {
    if (_error != null && mounted) setState(() => _error = null);
    try {
      await _doLoad().timeout(const Duration(seconds: 30));
    } catch (e) {
      if (mounted && _loading) setState(() => _error = e is TimeoutException ? 'Le chargement a pris trop de temps.' : '$e');
    }
  }

  void _onHistoryChanged() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 800), () {
      if (mounted) _load();
    });
  }

  @override
  void dispose() {
    HistoryStorage.changes.removeListener(_onHistoryChanged);
    _debounce?.cancel();
    super.dispose();
  }

  Future<void> _doLoad() async {
    final entries = await HistoryStorage().loadAll();
    final now = DateTime.now();
    final last7Days = List.generate(7, (i) => DateTime(now.year, now.month, now.day).subtract(Duration(days: 6 - i)));
    final last30Days = List.generate(30, (i) => DateTime(now.year, now.month, now.day).subtract(Duration(days: 29 - i)));

    final byDayCount = <String, int>{
      for (final d in last7Days) '${d.day}/${d.month}': 0,
    };
    final byLast30Count = <String, int>{
      for (final d in last30Days) '${d.year}-${d.month}-${d.day}': 0,
    };
    final byAccountCount = <String, int>{};
    final byHour = List<int>.filled(24, 0);
    var totalSent = 0;
    var totalErrors = 0;

    for (final e in entries) {
      if (!e.success) {
        totalErrors++;
        continue;
      }
      totalSent++;
      byHour[e.sentAt.hour]++;
      final dayKey = '${e.sentAt.day}/${e.sentAt.month}';
      if (byDayCount.containsKey(dayKey)) {
        byDayCount[dayKey] = byDayCount[dayKey]! + 1;
      }
      final last30Key = '${e.sentAt.year}-${e.sentAt.month}-${e.sentAt.day}';
      if (byLast30Count.containsKey(last30Key)) {
        byLast30Count[last30Key] = byLast30Count[last30Key]! + 1;
      }
      byAccountCount[e.accountEmail] = (byAccountCount[e.accountEmail] ?? 0) + 1;
    }

    setState(() {
      _byDay = byDayCount.entries.toList();
      _byAccount = byAccountCount.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
      _last30DaysCounts = byLast30Count.values.toList();
      _byHour = byHour;
      _totalSent = totalSent;
      _totalErrors = totalErrors;
      _loading = false;
    });
  }

  Future<void> _exportPdf() async {
    try {
      final entries = await HistoryStorage().loadAll();
      final bytes = await CampaignReportPdf.build(entries);
      final now = DateTime.now();
      final saved = await exportBytesFile(
        bytes: bytes,
        suggestedFileName: 'rapport-envois-${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}',
        extension: 'pdf',
      );
      if (mounted && saved) showToast(context, 'Rapport PDF enregistré.');
    } catch (e) {
      if (mounted) showToast(context, 'Impossible de créer le PDF : $e', error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading && _error != null) return LoadErrorView(message: _error!, onRetry: _load);
    if (_loading) return const SkeletonListLoader();

    final maxDay = _byDay.map((e) => e.value).fold(0, (a, b) => a > b ? a : b);
    final maxAccount = _byAccount.isEmpty ? 0 : _byAccount.map((e) => e.value).reduce((a, b) => a > b ? a : b);

    final cs = Theme.of(context).colorScheme;
    final wide = MediaQuery.of(context).size.width >= 900;
    final total = _totalSent + _totalErrors;
    final rate = total == 0 ? '—' : '${(_totalSent * 100 / total).toStringAsFixed(1).replaceAll('.', ',')} %';

    Widget tile(String label, String value, Color color, IconData icon) => Container(
          constraints: const BoxConstraints(minWidth: 190),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: Color.alphaBlend(color.withValues(alpha: 0.14), cs.surfaceContainerLow),
            border: Border.all(color: color.withValues(alpha: 0.7), width: 1.5),
            borderRadius: BorderRadius.circular(16),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(color: color, shape: BoxShape.circle),
                child: Icon(icon, size: 20, color: Colors.white),
              ),
              const SizedBox(width: 12),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(label, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: cs.onSurfaceVariant)),
                  Text(value, style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800)),
                ],
              ),
            ],
          ),
        );

    Widget panel(String title, Widget child) => Container(
          width: double.infinity,
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: cs.surfaceContainerLow,
            border: Border.all(color: cs.outlineVariant),
            borderRadius: BorderRadius.circular(16),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800)),
              const SizedBox(height: 12),
              child,
            ],
          ),
        );

    final trend = panel(
      'Évolution des envois (30 derniers jours)',
      SizedBox(height: 160, child: _TrendChart(values: _last30DaysCounts, color: cs.primary)),
    );
    final week = panel(
      'Envois des 7 derniers jours',
      Column(children: [
        ..._byDay.map((e) => _BarRow(label: e.key, value: e.value, max: maxDay == 0 ? 1 : maxDay, color: const Color(0xFFEC407A))),
      ]),
    );
    final accounts = panel(
      'Envois par compte',
      _byAccount.isEmpty
          ? const Text('Aucune donnée pour le moment.')
          : Column(children: [
              ..._byAccount.map((e) => _BarRow(label: e.key, value: e.value, max: maxAccount == 0 ? 1 : maxAccount, color: const Color(0xFF26C6A0))),
            ]),
    );

    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ScreenHeader(
            icon: Icons.bar_chart,
            title: 'Statistiques',
            actions: [
              IconButton(icon: const Icon(Icons.picture_as_pdf_outlined), tooltip: 'Rapport PDF (30 jours)', onPressed: _exportPdf),
              IconButton(icon: const Icon(Icons.refresh), tooltip: 'Actualiser', onPressed: _load),
            ],
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              tile('ENVOYÉS', '$_totalSent', const Color(0xFF26C6A0), Icons.send),
              tile('ERREURS', '$_totalErrors', const Color(0xFFF23645), Icons.error_outline),
              tile('TAUX DE RÉUSSITE', rate, const Color(0xFF2962FF), Icons.percent),
            ],
          ),
          const SizedBox(height: 18),
          trend,
          const SizedBox(height: 14),
          if (wide)
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: week),
                const SizedBox(width: 14),
                Expanded(child: accounts),
              ],
            )
          else ...[
            week,
            const SizedBox(height: 14),
            accounts,
          ],
          const SizedBox(height: 14),
          panel('Heures d\'envoi (tous les envois réussis)', _HourChart(values: _byHour, color: const Color(0xFFFF9800))),
          const SizedBox(height: 14),
          panel('Tests A/B sur l\'objet', const _AbTestsPanel()),
        ],
      ),
    );
  }
}

class _TrendChart extends StatelessWidget {
  final List<int> values;
  final Color color;

  const _TrendChart({required this.values, required this.color});

  @override
  Widget build(BuildContext context) {
    if (values.isEmpty || values.every((v) => v == 0)) {
      return Center(child: Text('Aucun envoi sur cette période.', style: TextStyle(color: Colors.grey.shade600)));
    }
    return CustomPaint(
      size: Size.infinite,
      painter: _TrendChartPainter(values: values, color: color),
    );
  }
}

class _TrendChartPainter extends CustomPainter {
  final List<int> values;
  final Color color;

  _TrendChartPainter({required this.values, required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final maxValue = values.reduce((a, b) => a > b ? a : b).clamp(1, 1 << 30);
    final stepX = values.length > 1 ? size.width / (values.length - 1) : size.width;

    final points = <Offset>[
      for (var i = 0; i < values.length; i++)
        Offset(i * stepX, size.height - (values[i] / maxValue) * size.height),
    ];

    // Zone remplie sous la courbe.
    final fillPath = Path()..moveTo(points.first.dx, size.height);
    for (final p in points) {
      fillPath.lineTo(p.dx, p.dy);
    }
    fillPath.lineTo(points.last.dx, size.height);
    fillPath.close();
    canvas.drawPath(fillPath, Paint()..color = color.withValues(alpha: 0.12));

    // Ligne de tendance.
    final linePath = Path()..moveTo(points.first.dx, points.first.dy);
    for (final p in points.skip(1)) {
      linePath.lineTo(p.dx, p.dy);
    }
    canvas.drawPath(
      linePath,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.2
        ..strokeJoin = StrokeJoin.round,
    );

    // Point sur le dernier jour.
    canvas.drawCircle(points.last, 3.5, Paint()..color = color);
  }

  @override
  bool shouldRepaint(covariant _TrendChartPainter oldDelegate) =>
      oldDelegate.values != values || oldDelegate.color != color;
}

/// Nombre d'envois réussis par heure de la journée (heure de l'appareil). Montre quand
/// vous envoyez, pas quand les destinataires répondent.
class _HourChart extends StatelessWidget {
  final List<int> values;
  final Color color;
  const _HourChart({required this.values, required this.color});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final max = values.fold(0, (a, b) => a > b ? a : b);
    if (max == 0) return const Text('Aucune donnée pour le moment.');
    var best = 0;
    for (var i = 1; i < 24; i++) {
      if (values[i] > values[best]) best = i;
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          height: 120,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              for (var h = 0; h < 24; h++)
                Expanded(
                  child: Tooltip(
                    message: '${h}h : ${values[h]} envoi(s)',
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 1),
                      child: Container(
                        height: values[h] == 0 ? 2 : 6 + 108 * values[h] / max,
                        color: values[h] == 0 ? cs.surfaceContainerHigh : color,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 4),
        Row(
          children: [
            for (var h = 0; h < 24; h++)
              Expanded(
                child: Text(h % 3 == 0 ? '$h' : '',
                    textAlign: TextAlign.center, style: TextStyle(fontSize: 10, color: cs.onSurfaceVariant)),
              ),
          ],
        ),
        const SizedBox(height: 8),
        Text('Créneau le plus utilisé : ${best}h–${best + 1}h (${values[best]} envois).',
            style: TextStyle(color: cs.onSurfaceVariant)),
      ],
    );
  }
}

class _BarRow extends StatelessWidget {
  final String label;
  final int value;
  final int max;
  final Color color;

  const _BarRow({required this.label, required this.value, required this.max, required this.color});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          SizedBox(width: 120, child: Text(label, overflow: TextOverflow.ellipsis)),
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final width = max == 0 ? 0.0 : (value / max) * constraints.maxWidth;
                return Stack(
                  children: [
                    Container(height: 20, color: Theme.of(context).colorScheme.surfaceContainerHigh),
                    Container(height: 20, width: width, color: color),
                  ],
                );
              },
            ),
          ),
          const SizedBox(width: 8),
          SizedBox(width: 30, child: Text('$value')),
        ],
      ),
    );
  }
}

/// Liste des tests A/B et lecture du résultat : on compare le nombre de personnes qui ont répondu
/// dans chaque moitié (le logiciel ne mesure pas les ouvertures).
class _AbTestsPanel extends StatefulWidget {
  const _AbTestsPanel();

  @override
  State<_AbTestsPanel> createState() => _AbTestsPanelState();
}

class _AbTestsPanelState extends State<_AbTestsPanel> {
  List<AbTest> _tests = [];
  bool _loading = true;
  final Map<String, String> _results = {};
  final Set<String> _busy = {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final tests = await AbTestStorage().loadAll();
    if (mounted) {
      setState(() {
        _tests = tests;
        _loading = false;
      });
    }
  }

  Future<void> _check(AbTest t) async {
    setState(() => _busy.add(t.id));
    String result;
    try {
      final accounts = await AccountStorage().loadAccounts();
      final matches = accounts.where((a) => a.email == t.accountEmail).toList();
      if (matches.isEmpty) {
        result = 'Le compte ${t.accountEmail} n\'existe plus.';
      } else if (matches.first.provider != 'gmail') {
        result = 'La lecture des réponses n\'est possible qu\'avec un compte Gmail.';
      } else {
        final repliers = (await ReplyService().findRepliers(matches.first, since: t.createdAt)).map((e) => e.toLowerCase()).toSet();
        final repA = t.emailsA.where((e) => repliers.contains(e.toLowerCase())).length;
        final repB = t.emailsB.where((e) => repliers.contains(e.toLowerCase())).length;
        final rateA = t.emailsA.isEmpty ? 0.0 : repA * 100 / t.emailsA.length;
        final rateB = t.emailsB.isEmpty ? 0.0 : repB * 100 / t.emailsB.length;
        final total = t.emailsA.length + t.emailsB.length;
        final gap = (rateA - rateB).abs();
        String verdict;
        if (repA + repB == 0) {
          verdict = 'Aucune réponse pour l\'instant : réessayez dans quelques jours.';
        } else if (total < 40 || gap < 5) {
          verdict = 'Écart trop faible ou échantillon trop petit pour conclure.';
        } else {
          verdict = 'L\'objet ${rateA > rateB ? 'A' : 'B'} obtient plus de réponses.';
        }
        String pct(double v) => v.toStringAsFixed(1).replaceAll('.', ',');
        result = 'A : $repA réponse(s) sur ${t.emailsA.length} (${pct(rateA)} %)\n'
            'B : $repB réponse(s) sur ${t.emailsB.length} (${pct(rateB)} %)\n$verdict';
      }
    } catch (e) {
      result = 'Lecture impossible : $e';
    }
    if (mounted) {
      setState(() {
        _results[t.id] = result;
        _busy.remove(t.id);
      });
    }
  }

  Future<void> _remove(AbTest t) async {
    await AbTestStorage().remove(t.id);
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    if (_loading) return const LinearProgressIndicator();
    if (_tests.isEmpty) {
      return Text(
        'Aucun test pour le moment. Dans Rédaction, passez en envoi en masse puis activez « Test A/B sur l\'objet ».',
        style: TextStyle(color: cs.onSurfaceVariant),
      );
    }
    return Column(
      children: [
        for (final t in _tests)
          Container(
            width: double.infinity,
            margin: const EdgeInsets.only(bottom: 10),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: cs.surfaceContainerHigh,
              border: Border.all(color: cs.outlineVariant),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${t.createdAt.day.toString().padLeft(2, '0')}/${t.createdAt.month.toString().padLeft(2, '0')}/${t.createdAt.year} · ${t.accountEmail} · ${t.emailsA.length + t.emailsB.length} destinataires',
                  style: TextStyle(fontSize: 11.5, color: cs.onSurfaceVariant),
                ),
                const SizedBox(height: 6),
                Text('A : ${t.subjectA}', style: const TextStyle(fontWeight: FontWeight.w600)),
                Text('B : ${t.subjectB}', style: const TextStyle(fontWeight: FontWeight.w600)),
                if (_results[t.id] != null) ...[
                  const SizedBox(height: 8),
                  Text(_results[t.id]!),
                ],
                const SizedBox(height: 8),
                Row(
                  children: [
                    OutlinedButton.icon(
                      onPressed: _busy.contains(t.id) ? null : () => _check(t),
                      icon: const Icon(Icons.mark_email_read_outlined, size: 18),
                      label: Text(_busy.contains(t.id) ? 'Lecture…' : 'Lire les réponses'),
                    ),
                    const SizedBox(width: 8),
                    TextButton(onPressed: () => _remove(t), child: const Text('Supprimer')),
                  ],
                ),
              ],
            ),
          ),
      ],
    );
  }
}
