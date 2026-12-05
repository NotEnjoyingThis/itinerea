// SPDX-License-Identifier: GPL-3.0-or-later

import 'package:flutter_test/flutter_test.dart';
import 'package:itinerea/core/models/time.dart';
import 'package:itinerea/core/time/opening_hours.dart';

// 7 December 2026 is a Monday.
LocalDate _monday = LocalDate(2026, 12, 7);
LocalDate _on(int weekday) => _monday.addDays(weekday - 1);

int _at(int hour, [int minute = 0]) => hour * 60 + minute;

List<OpenSpan> _open(String text, LocalDate date) =>
    OpeningHours.parse(text)!.openOn(date);

void main() {
  test('24/7 is open all day', () {
    expect(_open('24/7', _monday), [(from: 0, to: _at(24))]);
  });

  test('the Uffizi: closed on Mondays and on two dates', () {
    const uffizi = 'Tu-Su 08:15-18:30; Mo off; Jan 1 off; Dec 25 off';

    expect(_open(uffizi, _on(2)), [(from: _at(8, 15), to: _at(18, 30))]);
    expect(_open(uffizi, _monday), isEmpty);
    // 25 December 2026 is a Friday, 1 January 2027 a Friday too.
    expect(_open(uffizi, LocalDate(2026, 12, 25)), isEmpty);
    expect(_open(uffizi, LocalDate(2027, 1, 1)), isEmpty);
    expect(_open(uffizi, LocalDate(2026, 12, 26)), isNotEmpty);
  });

  test('a lunch break, ranges and lists of days', () {
    const shop = 'Mo-Fr 08:30-12:30, 15:00-19:00; Sa 08:30-12:30; Su off';

    expect(_open(shop, _on(3)), [
      (from: _at(8, 30), to: _at(12, 30)),
      (from: _at(15), to: _at(19)),
    ]);
    expect(_open(shop, _on(6)), [(from: _at(8, 30), to: _at(12, 30))]);
    expect(_open(shop, _on(7)), isEmpty);
    expect(_open('Mo,We,Fr 10:00-12:00', _on(2)), isEmpty);
    expect(_open('Mo,We,Fr 10:00-12:00', _on(5)), isNotEmpty);
  });

  test('a later rule replaces the earlier ones on its days', () {
    const hours = 'Mo-Fr 09:00-18:00; We 09:00-12:00';

    expect(_open(hours, _on(3)), [(from: _at(9), to: _at(12))]);
    expect(_open(hours, _on(4)), [(from: _at(9), to: _at(18))]);
  });

  test('a range of days can wrap the week', () {
    expect(_open('Fr-Mo 10:00-14:00', _on(7)), isNotEmpty);
    expect(_open('Fr-Mo 10:00-14:00', _monday), isNotEmpty);
    expect(_open('Fr-Mo 10:00-14:00', _on(3)), isEmpty);
  });

  test('times past midnight continue on the next day', () {
    const bar = 'Fr,Sa 18:00-02:00';

    expect(_open(bar, _on(5)), [(from: _at(18), to: _at(24))]);
    expect(_open(bar, _on(6)), [
      (from: 0, to: _at(2)),
      (from: _at(18), to: _at(24)),
    ]);
    expect(_open(bar, _on(7)), [(from: 0, to: _at(2))]);
    expect(_open('Mo-Su 18:00-26:00', _on(2)).first, (from: 0, to: _at(2)));
  });

  test('months and dates, also across the end of the year', () {
    const seasonal = 'Apr-Oct: Tu-Su 09:00-19:00; Nov-Mar: Tu-Su 09:00-17:00';
    final july = LocalDate(2027, 7, 6); // a Tuesday

    expect(_open(seasonal, july), [(from: _at(9), to: _at(19))]);
    expect(_open(seasonal, _on(2)), [(from: _at(9), to: _at(17))]);
    const winter = 'Mo-Su 10:00-16:00; Dec 24-26 off; Dec 31-Jan 1 off';
    expect(_open(winter, LocalDate(2026, 12, 24)), isEmpty);
    expect(_open(winter, LocalDate(2026, 12, 27)), isNotEmpty);
    expect(_open(winter, LocalDate(2027, 1, 1)), isEmpty);
    expect(_open('Dec 25 10:00-12:00', LocalDate(2026, 12, 25)), [
      (from: _at(10), to: _at(12)),
    ]);
  });

  test('days without times are open all day', () {
    expect(_open('Mo-Fr', _on(3)), [(from: 0, to: _at(24))]);
    expect(_open('Mo-Fr', _on(6)), isEmpty);
  });

  test('holidays are ignored and never close a day', () {
    expect(_open('Mo-Su 09:00-18:00; PH off', _on(3)), isNotEmpty);
    expect(_open('Mo-Sa 09:00-18:00; Su,PH off', _on(7)), isEmpty);
    expect(_open('Mo-Sa 09:00-18:00; Su,PH off', _on(6)), isNotEmpty);
    // Only holidays: nothing is known about the other days.
    expect(OpeningHours.parse('PH 10:00-12:00'), isNull);
  });

  test('what the app does not understand is not read at all', () {
    for (final text in [
      '',
      'sunrise-sunset',
      'Mo-Fr 09:00-17:00 || "by appointment"',
      'Mo-Fr 10:00+',
      'Mo[1] 10:00-12:00',
      'mo-fr 10:00-12:00',
      'Mo-Fr 09:00-12:00, Sa 10:00-12:00',
      'Mo-Fr 25:00-26:00',
      'Mo-Fr 09:00-',
      'Jan 1,6 off',
      'Dec 32 off',
      'open on weekdays',
      'Mo-PH 10:00-12:00',
    ]) {
      expect(OpeningHours.parse(text), isNull, reason: text);
    }
  });
}
