import 'package:flutter/material.dart';
import '../services/history_storage.dart';
import '../widgets/skeleton_loader.dart';
import '../widgets/screen_header.dart';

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
  int _totalSent = 0;
  int _totalErrors = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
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
    var totalSent = 0;
    var totalErrors = 0;

    for (final e in entries) {
      if (!e.success) {
        totalErrors++;
        continue;
      }
      totalSent++;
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
      _totalSent = totalSent;
      _totalErrors = totalErrors;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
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
