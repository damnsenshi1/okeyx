import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:okeyx_mobile/features/phase4/staff_announcements.dart';

void main() {
  test('Turkish delivery window and invalid calendar dates', () {
    expect(
      noticeEpoch('2027-01-01 09:00'),
      DateTime.utc(2027, 1, 1, 6).millisecondsSinceEpoch ~/ 1000,
    );
    expect(noticeEpoch('2027-01-01 20:59'), isNotNull);
    for (final v in [
      '2027-01-01 21:00',
      '2027-01-01 08:59',
      '2027-02-29 10:00',
      'invalid',
    ]) {
      expect(noticeEpoch(v), isNull);
    }
  });
  testWidgets('scheduling needs explicit confirmation and current revision', (
    t,
  ) async {
    final calls = <Map<String, dynamic>>[];
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ListView(
            children: [
              StaffAnnouncements(
                rows: const [
                  {
                    'id': 'abc',
                    'revision': 2,
                    'state': 'draft',
                    'message': 'Duyuru',
                    'title': 'Test',
                    'at': 1800000000,
                    'target': 'guest',
                    'opened': 0,
                    'delivered': 0,
                  },
                ],
                save: (data) async {
                  calls.add(data);
                  return {'ok': true};
                },
                reload: () async {},
              ),
            ],
          ),
        ),
      ),
    );
    Future<void> tap(String name) async {
      await t.tap(find.text(name).last);
      await t.pumpAndSettle();
    }

    await tap('Oyun içi duyurular');
    await tap('Planla');
    await tap('Vazgeç');
    expect(calls, isEmpty);
    await tap('Planla');
    await tap('Planla');
    expect(calls, [
      {'action': 'schedule', 'id': 'abc', 'revision': 2},
    ]);
  });
}
