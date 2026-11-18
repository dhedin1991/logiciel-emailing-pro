import 'package:flutter_test/flutter_test.dart';
import 'package:logiciel_emailing_pro/services/reminder_storage.dart';

void main() {
  test('un rappel survit à la sauvegarde JSON', () {
    final r = Reminder(
      id: 'r1',
      title: 'Rappeler M. Dossou',
      note: 'Jeudi matin',
      due: DateTime(2026, 11, 20),
      contactEmail: 'dossou@example.com',
    );
    final back = Reminder.fromJson(r.toJson());
    expect(back.title, 'Rappeler M. Dossou');
    expect(back.due, DateTime(2026, 11, 20));
    expect(back.contactEmail, 'dossou@example.com');
    expect(back.done, isFalse);
  });

  test('copyWith peut effacer la date', () {
    final r = Reminder(id: 'r2', title: 'x', due: DateTime(2026, 1, 1));
    expect(r.copyWith(clearDue: true).due, isNull);
    expect(r.copyWith(done: true).done, isTrue);
  });
}
