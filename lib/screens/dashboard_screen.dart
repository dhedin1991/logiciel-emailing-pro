import 'dart:async';
import '../widgets/load_error_view.dart';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../models/email_account.dart';
import '../models/scheduled_email.dart';
import '../models/sent_email_log.dart';
import '../services/account_health.dart';
import '../services/account_storage.dart';
import '../services/reminder_storage.dart';
import '../services/scheduled_campaign_service.dart';
import '../services/history_storage.dart';
import '../services/scheduled_email_storage.dart';
import '../widgets/empty_state.dart';
import '../widgets/skeleton_loader.dart';
import 'scheduled_calendar_screen.dart';

const Color _okColor = Color(0xFF089981);
const Color _koColor = Color(0xFFF23645);
const int _trendDays = 14;

class DashboardScreen extends StatefulWidget {
  final ValueChanged<int>? onNavigate;
  const DashboardScreen({super.key, this.onNavigate});

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  bool _loading = true;
  List<EmailAccount> _accounts = [];
  int _scheduledCount = 0;
  int _okToday = 0;
  int _okYesterday = 0;
  int _okTrend = 0;
  int _koTrend = 0;
  List<int> _okByDay = List.filled(_trendDays, 0);
  List<int> _koByDay = List.filled(_trendDays, 0);
  List<String> _dayLabels = List.filled(_trendDays, '');
  Map<String, int> _todayByAccount = {};
  List<SentEmailLog> _recent = [];
  String _filter = 'all';
  List<_Todo> _todos = [];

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
    final history = await HistoryStorage().loadAll();
    List<EmailAccount> accounts = [];
    try {
      accounts = await AccountStorage().loadAccounts();
    } catch (_) {}
    var scheduled = <ScheduledEmail>[];
    try {
      scheduled = await ScheduledEmailStorage().loadAll();
    } catch (_) {}
    final todos = <_Todo>[];
    try {
      final expired = AccountHealth.expired.value;
      for (final a in accounts.where((a) => expired.contains(a.email))) {
        todos.add(_Todo(Icons.link_off, '${a.email} : connexion expirée, à reconnecter', _koColor, 6));
      }
      final due = await ReminderStorage().dueNow();
      if (due.isNotEmpty) {
        todos.add(_Todo(Icons.event_note, due.length == 1 ? 'Rappel : ${due.first.title}' : '${due.length} rappels à traiter', const Color(0xFF26C6A0), 10));
      }
      final campaigns = await ScheduledCampaignService().loadAll();
      final n = DateTime.now();
      final today = campaigns.where((c) => c.sendAt.year == n.year && c.sendAt.month == n.month && c.sendAt.day == n.day).length;
      if (today > 0) {
        todos.add(_Todo(Icons.schedule_send, '$today campagne(s) programmée(s) aujourd\'hui (l\'application doit rester ouverte)', const Color(0xFF2F6BFF), -1));
      }
    } catch (_) {
      // Panneau facultatif : en cas de problème de lecture, on n'affiche simplement pas cette ligne.
    }
    if (!mounted) return;

    final now = DateTime.now();
    final todayStart = DateTime(now.year, now.month, now.day);
    final okByDay = List<int>.filled(_trendDays, 0);
    final koByDay = List<int>.filled(_trendDays, 0);
    final labels = <String>[];
    for (var i = 0; i < _trendDays; i++) {
      final d = todayStart.subtract(Duration(days: _trendDays - 1 - i));
      labels.add('${d.day}/${d.month}');
    }
    final todayByAccount = <String, int>{};
    var okTrend = 0;
    var koTrend = 0;
    for (final e in history) {
      final day = DateTime(e.sentAt.year, e.sentAt.month, e.sentAt.day);
      final ago = todayStart.difference(day).inDays;
      if (ago < 0 || ago >= _trendDays) continue;
      final idx = _trendDays - 1 - ago;
      if (e.success) {
        okByDay[idx]++;
        okTrend++;
        if (ago == 0) todayByAccount[e.accountEmail] = (todayByAccount[e.accountEmail] ?? 0) + 1;
      } else {
        koByDay[idx]++;
        koTrend++;
      }
    }

    final failedToday = history.where((e) => !e.success && DateTime.now().difference(e.sentAt).inHours < 24).length;
    if (failedToday > 0) {
      todos.add(_Todo(Icons.error_outline, '$failedToday envoi(s) en échec depuis hier : à vérifier dans l\'Historique', _koColor, 4));
    }

    setState(() {
      _todos = todos;
      _accounts = accounts;
      _scheduledCount = scheduled.where((e) => !e.sent).length;
      _okByDay = okByDay;
      _koByDay = koByDay;
      _dayLabels = labels;
      _okToday = okByDay[_trendDays - 1];
      _okYesterday = okByDay[_trendDays - 2];
      _okTrend = okTrend;
      _koTrend = koTrend;
      _todayByAccount = todayByAccount;
      _recent = history.take(40).toList();
      _loading = false;
    });
  }

  String _percent() {
    final total = _okTrend + _koTrend;
    if (total == 0) return '—';
    final p = _okTrend * 100 / total;
    return '${p.toStringAsFixed(1).replaceAll('.', ',')} %';
  }

  @override
  Widget build(BuildContext context) {
    if (_loading && _error != null) return LoadErrorView(message: _error!, onRetry: _load);
    if (_loading) return const SkeletonListLoader();
    final cs = Theme.of(context).colorScheme;

    final hour = DateTime.now().hour;
    final greeting = hour < 12 ? 'Bonjour' : (hour < 18 ? 'Bon après-midi' : 'Bonsoir');
    final primary = _accounts.isEmpty ? null : _accounts.first.email;

    final delta = _okToday - _okYesterday;
    final kpis = <_Kpi>[
      _Kpi(
        label: 'ACCEPTÉS AUJOURD\'HUI',
        value: '$_okToday',
        sub: delta == 0 ? 'comme hier' : '${delta > 0 ? '+' : ''}$delta vs hier',
        subColor: delta > 0 ? _okColor : (delta < 0 ? _koColor : cs.onSurfaceVariant),
      ),
      _Kpi(
        label: 'TAUX D\'ACCEPTATION · 14 J',
        value: _percent(),
        sub: 'accepté par le serveur',
        subColor: cs.onSurfaceVariant,
      ),
      _Kpi(
        label: 'ÉCHECS · 14 J',
        value: '$_koTrend',
        sub: _koTrend == 0 ? 'aucun' : 'à vérifier dans l\'historique',
        subColor: _koTrend == 0 ? _okColor : _koColor,
        valueColor: _koTrend == 0 ? null : _koColor,
        onTap: () => widget.onNavigate?.call(4),
      ),
      _Kpi(
        label: 'ENVOIS PROGRAMMÉS',
        value: '$_scheduledCount',
        sub: 'ouvrir le calendrier',
        subColor: cs.primary,
        onTap: () => Navigator.push(context, MaterialPageRoute(builder: (context) => const ScheduledCalendarScreen())),
      ),
    ];

    return LayoutBuilder(
      builder: (context, c) {
        final wide = c.maxWidth >= 900;
        final pad = c.maxWidth < 500 ? 14.0 : 20.0;
        final avail = c.maxWidth - pad * 2;
        final cols = c.maxWidth >= 900 ? 4 : 2;
        final tileW = (avail - 12 * (cols - 1)) / cols;

        final chartCard = _Panel(
          title: 'Envois sur $_trendDays jours',
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _legend(_okColor, 'Acceptés', cs),
              const SizedBox(width: 12),
              _legend(_koColor, 'Échecs', cs),
            ],
          ),
          child: SizedBox(
            height: 220,
            width: double.infinity,
            child: CustomPaint(
              painter: _TrendPainter(
                ok: _okByDay,
                ko: _koByDay,
                labels: _dayLabels,
                okColor: _okColor,
                koColor: _koColor,
                gridColor: cs.outlineVariant,
                textColor: cs.onSurfaceVariant,
              ),
            ),
          ),
        );

        final total = _okTrend + _koTrend;
        final donutCard = _Panel(
          title: 'Taux d\'acceptation ($_trendDays j)',
          child: Row(
            children: [
              SizedBox(
                width: 110,
                height: 110,
                child: CustomPaint(
                  painter: _DonutPainter(
                    ok: _okTrend,
                    ko: _koTrend,
                    okColor: _okColor,
                    koColor: _koColor,
                    trackColor: cs.outlineVariant,
                  ),
                  child: Center(
                    child: Text(_percent(), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
                  ),
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('$_okTrend acceptés', style: const TextStyle(fontWeight: FontWeight.w700, color: _okColor)),
                    const SizedBox(height: 4),
                    Text('$_koTrend échecs', style: const TextStyle(fontWeight: FontWeight.w700, color: _koColor)),
                    const SizedBox(height: 4),
                    Text('$total au total', style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant)),
                  ],
                ),
              ),
            ],
          ),
        );

        final accountsCard = _Panel(
          title: 'Comptes d\'envoi',
          child: _accounts.isEmpty
              ? Text('Aucun compte connecté. Ouvrez Paramètres → Comptes.', style: TextStyle(color: cs.onSurfaceVariant))
              : Column(children: [for (final a in _accounts) _accountRow(a, cs)]),
        );

        return SingleChildScrollView(
          padding: EdgeInsets.all(pad),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(greeting, style: Theme.of(context).textTheme.headlineSmall),
                        const SizedBox(height: 2),
                        Text(
                          primary != null
                              ? 'Activité de $primary et de vos autres comptes.'
                              : 'Connectez un compte pour commencer à envoyer des e-mails.',
                          style: TextStyle(color: cs.onSurfaceVariant),
                        ),
                      ],
                    ),
                  ),
                  IconButton(icon: const Icon(Icons.refresh), tooltip: 'Actualiser', onPressed: _load),
                ],
              ),
              const SizedBox(height: 14),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  FilledButton.icon(
                    onPressed: () => widget.onNavigate?.call(3),
                    icon: const Icon(Icons.edit_outlined),
                    label: const Text('Nouvel envoi'),
                  ),
                  OutlinedButton.icon(
                    onPressed: () => widget.onNavigate?.call(1),
                    icon: const Icon(Icons.person_add_outlined),
                    label: const Text('Ajouter un contact'),
                  ),
                  OutlinedButton.icon(
                    onPressed: () => widget.onNavigate?.call(4),
                    icon: const Icon(Icons.history_outlined),
                    label: const Text('Voir l\'historique'),
                  ),
                ],
              ),
              const SizedBox(height: 18),
              Wrap(
                spacing: 12,
                runSpacing: 12,
                children: [for (final k in kpis) SizedBox(width: tileW, child: _KpiTile(kpi: k))],
              ),
              if (_todos.isNotEmpty) ...[
                const SizedBox(height: 16),
                _Panel(
                  title: 'À faire aujourd\'hui',
                  child: Column(
                    children: [
                      for (final t in _todos)
                        InkWell(
                          onTap: t.section < 0 ? null : () => widget.onNavigate?.call(t.section),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 6),
                            child: Row(children: [
                              Icon(t.icon, size: 18, color: t.color),
                              const SizedBox(width: 10),
                              Expanded(child: Text(t.text)),
                            ]),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 16),
              if (wide)
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(flex: 3, child: chartCard),
                    const SizedBox(width: 12),
                    Expanded(
                      flex: 2,
                      child: Column(children: [donutCard, const SizedBox(height: 12), accountsCard]),
                    ),
                  ],
                )
              else ...[
                chartCard,
                const SizedBox(height: 12),
                donutCard,
                const SizedBox(height: 12),
                accountsCard,
              ],
              const SizedBox(height: 16),
              _Panel(
                title: 'Suivi des envois',
                trailing: Wrap(
                  spacing: 6,
                  children: [
                    for (final f in const [('all', 'Tous'), ('ok', 'Acceptés'), ('ko', 'Échecs')])
                      ChoiceChip(
                        label: Text(f.$2),
                        selected: _filter == f.$1,
                        visualDensity: VisualDensity.compact,
                        onSelected: (_) => setState(() => _filter = f.$1),
                      ),
                  ],
                ),
                child: Builder(builder: (context) {
                  final rows = _recent
                      .where((e) => _filter == 'all' || (_filter == 'ok' ? e.success : !e.success))
                      .take(15)
                      .toList();
                  if (rows.isEmpty) {
                    return const EmptyState(icon: Icons.inbox_outlined, title: 'Rien à afficher pour l\'instant');
                  }
                  return Column(children: [for (final e in rows) _recentRow(e, cs)]);
                }),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _legend(Color color, String label, ColorScheme cs) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(width: 10, height: 3, color: color),
          const SizedBox(width: 6),
          Text(label, style: TextStyle(fontSize: 11.5, color: cs.onSurfaceVariant)),
        ],
      );

  Widget _accountRow(EmailAccount a, ColorScheme cs) {
    final today = _todayByAccount[a.email] ?? 0;
    final isGmail = a.provider == 'gmail';
    final ratio = isGmail ? today / 500 : 0.0;
    final color = ratio >= 0.9 ? _koColor : (ratio >= 0.6 ? const Color(0xFFF0B90B) : _okColor);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          Container(width: 8, height: 8, decoration: const BoxDecoration(color: _okColor, shape: BoxShape.circle)),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(a.email, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                Text(isGmail ? 'Gmail · API' : 'SMTP', style: TextStyle(fontSize: 11.5, color: cs.onSurfaceVariant)),
              ],
            ),
          ),
          const SizedBox(width: 10),
          if (isGmail)
            SizedBox(
              width: 110,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text('$today / 500', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: color)),
                  const SizedBox(height: 4),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: LinearProgressIndicator(value: ratio.clamp(0.0, 1.0), color: color, minHeight: 5),
                  ),
                ],
              ),
            )
          else
            Text('$today aujourd\'hui', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
        ],
      ),
    );
  }

  Widget _recentRow(SentEmailLog e, ColorScheme cs) {
    final t = e.sentAt;
    final time = '${t.day}/${t.month} ${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 8),
      decoration: BoxDecoration(border: Border(bottom: BorderSide(color: cs.outlineVariant.withValues(alpha: 0.6)))),
      child: Row(
        children: [
          Icon(e.success ? Icons.check_circle : Icons.error, size: 18, color: e.success ? _okColor : _koColor),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  e.subject.isEmpty ? '(sans objet)' : e.subject,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                ),
                Text(e.to, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant)),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                e.success ? 'Accepté' : 'Échec',
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: e.success ? _okColor : _koColor),
              ),
              Text(time, style: TextStyle(fontSize: 11.5, color: cs.onSurfaceVariant)),
            ],
          ),
        ],
      ),
    );
  }
}

class _Todo {
  final IconData icon;
  final String text;
  final Color color;
  final int section; // section à ouvrir au clic (-1 = aucune)
  const _Todo(this.icon, this.text, this.color, this.section);
}

class _Kpi {
  final String label;
  final String value;
  final String sub;
  final Color subColor;
  final Color? valueColor;
  final VoidCallback? onTap;
  const _Kpi({required this.label, required this.value, required this.sub, required this.subColor, this.valueColor, this.onTap});
}

class _KpiTile extends StatelessWidget {
  final _Kpi kpi;
  const _KpiTile({required this.kpi});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tone = kpi.valueColor ?? kpi.subColor ?? cs.primary;
    return Material(
      color: Color.alphaBlend(tone.withValues(alpha: 0.10), cs.surfaceContainerLow),
      borderRadius: BorderRadius.circular(8),
      child: InkWell(
        onTap: kpi.onTap,
        borderRadius: BorderRadius.circular(8),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            border: Border.all(color: tone.withValues(alpha: 0.65), width: 1.5),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                kpi.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, letterSpacing: 0.4, color: cs.onSurfaceVariant),
              ),
              const SizedBox(height: 4),
              Text(
                kpi.value,
                style: TextStyle(fontSize: 26, fontWeight: FontWeight.w700, color: kpi.valueColor ?? cs.onSurface),
              ),
              const SizedBox(height: 2),
              Text(
                kpi.sub,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: kpi.subColor),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Panel extends StatelessWidget {
  final String title;
  final Widget child;
  final Widget? trailing;
  const _Panel({required this.title, required this.child, this.trailing});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: cs.surfaceContainerLow,
        border: Border.all(color: cs.outlineVariant),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: Text(title, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700))),
              if (trailing != null) trailing!,
            ],
          ),
          const SizedBox(height: 12),
          child,
        ],
      ),
    );
  }
}

/// Courbe des envois acceptés et des échecs sur les derniers jours.
class _TrendPainter extends CustomPainter {
  final List<int> ok;
  final List<int> ko;
  final List<String> labels;
  final Color okColor;
  final Color koColor;
  final Color gridColor;
  final Color textColor;

  _TrendPainter({
    required this.ok,
    required this.ko,
    required this.labels,
    required this.okColor,
    required this.koColor,
    required this.gridColor,
    required this.textColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    const left = 30.0, right = 8.0, top = 8.0, bottom = 20.0;
    final w = size.width - left - right;
    final h = size.height - top - bottom;
    if (w <= 0 || h <= 0 || ok.length < 2) return;

    var maxV = 1;
    for (final v in ok) {
      maxV = math.max(maxV, v);
    }
    for (final v in ko) {
      maxV = math.max(maxV, v);
    }

    final grid = Paint()
      ..color = gridColor
      ..strokeWidth = 1;
    for (var i = 0; i <= 4; i++) {
      final y = top + h * i / 4;
      canvas.drawLine(Offset(left, y), Offset(left + w, y), grid);
    }

    void label(String t, double dx, double dy, {bool alignRight = false}) {
      final tp = TextPainter(
        text: TextSpan(text: t, style: TextStyle(color: textColor, fontSize: 10)),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(alignRight ? dx - tp.width : dx, dy));
    }

    label('$maxV', 0, top - 6);
    label('0', 0, top + h - 6);
    if (labels.length == ok.length) {
      label(labels.first, left, top + h + 5);
      label(labels.last, left + w, top + h + 5, alignRight: true);
    }

    final n = ok.length;
    double px(int i) => left + w * i / (n - 1);
    double py(int v) => top + h - h * v / maxV;

    final okPath = Path()..moveTo(px(0), py(ok[0]));
    for (var i = 1; i < n; i++) {
      okPath.lineTo(px(i), py(ok[i]));
    }
    final area = Path.from(okPath)
      ..lineTo(px(n - 1), top + h)
      ..lineTo(px(0), top + h)
      ..close();
    canvas.drawPath(area, Paint()..color = okColor.withValues(alpha: 0.15));
    canvas.drawPath(
      okPath,
      Paint()
        ..color = okColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );

    final koPath = Path()..moveTo(px(0), py(ko[0]));
    for (var i = 1; i < n; i++) {
      koPath.lineTo(px(i), py(ko[i]));
    }
    canvas.drawPath(
      koPath,
      Paint()
        ..color = koColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5,
    );

    // Point sur la dernière valeur
    canvas.drawCircle(Offset(px(n - 1), py(ok[n - 1])), 3.5, Paint()..color = okColor);
  }

  @override
  bool shouldRepaint(covariant _TrendPainter old) =>
      old.ok != ok || old.ko != ko || old.labels != labels || old.okColor != okColor || old.gridColor != gridColor;
}

class _DonutPainter extends CustomPainter {
  final int ok;
  final int ko;
  final Color okColor;
  final Color koColor;
  final Color trackColor;
  _DonutPainter({required this.ok, required this.ko, required this.okColor, required this.koColor, required this.trackColor});

  @override
  void paint(Canvas canvas, Size size) {
    const stroke = 14.0;
    final rect = Rect.fromLTWH(stroke / 2, stroke / 2, size.width - stroke, size.height - stroke);
    final base = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..color = trackColor;
    canvas.drawArc(rect, 0, math.pi * 2, false, base);
    final total = ok + ko;
    if (total == 0) return;
    final okSweep = math.pi * 2 * ok / total;
    canvas.drawArc(rect, -math.pi / 2, okSweep, false, base..color = okColor);
    if (ko > 0) {
      canvas.drawArc(rect, -math.pi / 2 + okSweep, math.pi * 2 - okSweep, false, base..color = koColor);
    }
  }

  @override
  bool shouldRepaint(covariant _DonutPainter old) => old.ok != ok || old.ko != ko;
}
