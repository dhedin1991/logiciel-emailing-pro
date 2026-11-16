import 'dart:typed_data';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import '../models/sent_email_log.dart';

/// Rapport PDF des envois : totaux, taux de réussite, répartition par compte et par jour,
/// et liste des erreurs récentes. Construit uniquement à partir de l'historique réel.
class CampaignReportPdf {
  static String _d(DateTime d) =>
      '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';

  static Future<Uint8List> build(List<SentEmailLog> entries, {int days = 30}) async {
    final now = DateTime.now();
    final since = DateTime(now.year, now.month, now.day).subtract(Duration(days: days - 1));
    final period = entries.where((e) => !e.sentAt.isBefore(since)).toList();
    final ok = period.where((e) => e.success).toList();
    final ko = period.where((e) => !e.success).toList()..sort((a, b) => b.sentAt.compareTo(a.sentAt));
    final rate = period.isEmpty ? '-' : '${(ok.length * 100 / period.length).toStringAsFixed(1)} %';

    final byAccount = <String, int>{};
    for (final e in ok) {
      byAccount[e.accountEmail] = (byAccount[e.accountEmail] ?? 0) + 1;
    }
    final accountRows = byAccount.entries.toList()..sort((a, b) => b.value.compareTo(a.value));

    final byDay = <String, int>{};
    for (final e in ok) {
      final k = _d(e.sentAt);
      byDay[k] = (byDay[k] ?? 0) + 1;
    }
    final dayRows = byDay.entries.toList();

    final doc = pw.Document();
    doc.addPage(pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.all(36),
      build: (ctx) => [
        pw.Text('Rapport d\'envois', style: pw.TextStyle(fontSize: 22, fontWeight: pw.FontWeight.bold)),
        pw.SizedBox(height: 4),
        pw.Text('Periode : ${_d(since)} au ${_d(now)} ($days derniers jours)'),
        pw.SizedBox(height: 14),
        pw.Row(children: [
          _tile('Envoyes', '${ok.length}'),
          pw.SizedBox(width: 10),
          _tile('Erreurs', '${ko.length}'),
          pw.SizedBox(width: 10),
          _tile('Taux de reussite', rate),
        ]),
        pw.SizedBox(height: 18),
        pw.Text('Envois par compte', style: pw.TextStyle(fontSize: 14, fontWeight: pw.FontWeight.bold)),
        pw.SizedBox(height: 6),
        if (accountRows.isEmpty)
          pw.Text('Aucun envoi sur la periode.')
        else
          pw.TableHelper.fromTextArray(
            headers: ['Compte', 'Envois reussis'],
            data: [for (final r in accountRows) [r.key, '${r.value}']],
            headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold),
            cellAlignment: pw.Alignment.centerLeft,
          ),
        pw.SizedBox(height: 18),
        pw.Text('Envois par jour', style: pw.TextStyle(fontSize: 14, fontWeight: pw.FontWeight.bold)),
        pw.SizedBox(height: 6),
        if (dayRows.isEmpty)
          pw.Text('Aucun envoi sur la periode.')
        else
          pw.TableHelper.fromTextArray(
            headers: ['Jour', 'Envois reussis'],
            data: [for (final r in dayRows) [r.key, '${r.value}']],
            headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold),
            cellAlignment: pw.Alignment.centerLeft,
          ),
        pw.SizedBox(height: 18),
        pw.Text('Erreurs recentes (50 maximum)', style: pw.TextStyle(fontSize: 14, fontWeight: pw.FontWeight.bold)),
        pw.SizedBox(height: 6),
        if (ko.isEmpty)
          pw.Text('Aucune erreur sur la periode.')
        else
          pw.TableHelper.fromTextArray(
            headers: ['Date', 'Destinataire', 'Motif'],
            data: [
              for (final e in ko.take(50)) [_d(e.sentAt), e.to, e.errorMessage ?? ''],
            ],
            headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold),
            cellStyle: const pw.TextStyle(fontSize: 9),
            cellAlignment: pw.Alignment.centerLeft,
          ),
        pw.SizedBox(height: 18),
        pw.Text('Genere le ${_d(now)}. Les taux comptent les envois acceptes par le serveur, pas les ouvertures.',
            style: const pw.TextStyle(fontSize: 9)),
      ],
    ));
    return doc.save();
  }

  static pw.Widget _tile(String label, String value) => pw.Container(
        padding: const pw.EdgeInsets.all(10),
        decoration: pw.BoxDecoration(border: pw.Border.all(color: PdfColors.grey500)),
        child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
          pw.Text(label, style: const pw.TextStyle(fontSize: 10)),
          pw.Text(value, style: pw.TextStyle(fontSize: 20, fontWeight: pw.FontWeight.bold)),
        ]),
      );
}
