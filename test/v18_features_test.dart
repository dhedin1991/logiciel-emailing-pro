import 'package:flutter_test/flutter_test.dart';
import 'package:logiciel_emailing_pro/models/sent_email_log.dart';
import 'package:logiciel_emailing_pro/services/campaign_report_pdf.dart';
import 'package:logiciel_emailing_pro/services/send_settings.dart';

SentEmailLog _log(String id, bool ok, {String? err}) => SentEmailLog(
      id: id,
      accountEmail: 'moi@example.com',
      to: '$id@example.com',
      subject: 'Sujet',
      sentAt: DateTime.now(),
      success: ok,
      errorMessage: err,
    );

void main() {
  group('SendSettings', () {
    test('limite quotidienne selon le type de compte', () {
      final s = SendSettings.instance;
      final gmail = s.dailyLimitGmail;
      final other = s.dailyLimitOther;
      s.dailyLimitGmail = 500;
      s.dailyLimitOther = 0;
      expect(s.dailyLimitFor('gmail'), 500);
      expect(s.dailyLimitFor('smtp'), 0);
      s.dailyLimitGmail = gmail;
      s.dailyLimitOther = other;
    });

    test('le gras est actif par défaut', () {
      expect(SendSettings.instance.boldBody, isTrue);
    });
  });

  group('Rapport PDF', () {
    test('produit un vrai fichier PDF, avec ou sans données', () async {
      final empty = await CampaignReportPdf.build([]);
      expect(String.fromCharCodes(empty.sublist(0, 4)), '%PDF');
      final full = await CampaignReportPdf.build([
        _log('a', true),
        _log('b', true),
        _log('c', false, err: 'Adresse refusée'),
      ]);
      expect(String.fromCharCodes(full.sublist(0, 4)), '%PDF');
      expect(full.length, greaterThan(empty.length));
    });
  });
}
