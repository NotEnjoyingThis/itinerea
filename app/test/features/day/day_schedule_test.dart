// SPDX-License-Identifier: GPL-3.0-or-later

import 'package:flutter_test/flutter_test.dart';
import 'package:itinerea/core/models/ids.dart';
import 'package:itinerea/core/models/place.dart';
import 'package:itinerea/core/models/stop.dart';
import 'package:itinerea/core/models/time.dart';
import 'package:itinerea/features/day/day_schedule.dart';
import 'package:itinerea/features/day/stop_repository.dart';

// 7 December 2026 is a Monday.
final LocalDate _monday = LocalDate(2026, 12, 7);
final LocalDate _tuesday = LocalDate(2026, 12, 8);

int _at(int hour, [int minute = 0]) => hour * 60 + minute;

DayStop _stop(
  String name, {
  int minutes = 60,
  LocalTime? fixedAt,
  StopStatus status = StopStatus.planned,
  String? hours,
}) => DayStop(
  slotId: EntityId.generate(),
  stopId: EntityId.generate(),
  orderKey: 'a',
  name: name,
  kind: hours == null ? StopKind.free : StopKind.place,
  durationMin: minutes,
  status: status,
  startTime: fixedAt,
  timeFixed: fixedAt != null,
  place: hours == null ? null : PlaceSnapshot(name: name, openingHours: hours),
);

List<int?> _starts(List<ScheduledStop> day) => [
  for (final stop in day) stop.start,
];

void main() {
  test('each stop starts when the one before ends, from 9:00', () {
    final day = scheduleDay(
      date: _tuesday,
      stops: [_stop('A'), _stop('B', minutes: 90), _stop('C')],
    );

    expect(_starts(day), [_at(9), _at(10), _at(11, 30)]);
    expect(day.last.end, _at(12, 30));
    expect(day.expand((stop) => stop.warnings), isEmpty);
  });

  test('a day can start at another time', () {
    final day = scheduleDay(
      date: _tuesday,
      dayStart: const LocalTime(8, 30),
      stops: [_stop('A'), _stop('B')],
    );

    expect(_starts(day), [_at(8, 30), _at(9, 30)]);
  });

  test('a first stop with a fixed time starts the day', () {
    final day = scheduleDay(
      date: _tuesday,
      stops: [
        _stop('A', fixedAt: const LocalTime(8, 0)),
        _stop('B'),
      ],
    );

    expect(_starts(day), [_at(8), _at(9)]);
    expect(day.first.freeBefore, 0);
    expect(day.first.warnings, isEmpty);
  });

  test('a longer stop moves the following ones, never a fixed one', () {
    List<DayStop> stops(int secondMinutes) => [
      _stop('1'),
      _stop('2', minutes: secondMinutes),
      _stop('3'),
      _stop('4'),
      _stop('5', fixedAt: const LocalTime(15, 0)),
    ];

    final before = scheduleDay(date: _tuesday, stops: stops(60));
    final after = scheduleDay(date: _tuesday, stops: stops(90));
    final late = scheduleDay(date: _tuesday, stops: stops(240));

    expect(_starts(before), [_at(9), _at(10), _at(11), _at(12), _at(15)]);
    expect(_starts(after), [
      _at(9),
      _at(10),
      _at(11, 30),
      _at(12, 30),
      _at(15),
    ]);
    expect(after.last.warnings, isEmpty);
    expect(late.last.start, _at(15));
    expect(late.last.warnings, [
      (kind: StopWarningKind.late, arrival: _at(16), time: _at(15)),
    ]);
  });

  test('arriving before a fixed time leaves free time', () {
    final day = scheduleDay(
      date: _tuesday,
      stops: [
        _stop('A', minutes: 320),
        _stop('B', fixedAt: const LocalTime(15, 0)),
      ],
    );

    expect(day.last.freeBefore, 40);
    expect(day.last.warnings, isEmpty);
  });

  test('a skipped stop takes no time and gets no warning', () {
    final day = scheduleDay(
      date: _monday,
      stops: [
        _stop('A'),
        _stop('B', status: StopStatus.skipped, hours: 'Mo off'),
        _stop('C'),
      ],
    );

    expect(_starts(day), [_at(9), null, _at(10)]);
    expect(day[1].warnings, isEmpty);
  });

  test('times go on after midnight', () {
    final day = scheduleDay(
      date: _tuesday,
      dayStart: const LocalTime(23, 0),
      stops: [_stop('A', minutes: 120), _stop('B')],
    );

    expect(_starts(day), [_at(23), _at(25)]);
  });

  group('opening hours', () {
    List<StopWarning> warningsOf(
      String hours, {
      LocalTime dayStart = defaultDayStart,
      LocalDate? date,
    }) => scheduleDay(
      date: date ?? _tuesday,
      dayStart: dayStart,
      stops: [_stop('Place', hours: hours)],
    ).single.warnings;

    test('arriving after closing time', () {
      expect(
        warningsOf('Mo-Su 09:00-18:00', dayStart: const LocalTime(18, 30)),
        [
          (
            kind: StopWarningKind.afterClosing,
            arrival: _at(18, 30),
            time: _at(18),
          ),
        ],
      );
    });

    test('arriving before opening time, also in a break', () {
      expect(warningsOf('Mo-Su 10:00-18:00'), [
        (kind: StopWarningKind.beforeOpening, arrival: _at(9), time: _at(10)),
      ]);
      expect(
        warningsOf(
          'Mo-Su 09:00-12:00,15:00-19:00',
          dayStart: const LocalTime(13, 0),
        ),
        [
          (
            kind: StopWarningKind.beforeOpening,
            arrival: _at(13),
            time: _at(15),
          ),
        ],
      );
    });

    test('a place closed all day', () {
      expect(warningsOf('Tu-Su 08:15-18:30; Mo off', date: _monday), [
        (kind: StopWarningKind.closedAllDay, arrival: _at(9), time: null),
      ]);
    });

    test('arriving while open gives no warning', () {
      final day = scheduleDay(
        date: _tuesday,
        stops: [_stop('Uffizi', hours: 'Tu-Su 08:15-18:30; Mo off')],
      );

      expect(day.single.warnings, isEmpty);
      expect(day.single.hours, HoursCheck.checked);
    });

    test('after midnight the hours of the next day count', () {
      const bar = 'Mo-Su 18:00-02:00';

      expect(warningsOf(bar, dayStart: const LocalTime(23, 0)), isEmpty);
      final day = scheduleDay(
        date: _tuesday,
        dayStart: const LocalTime(23, 0),
        stops: [
          _stop('Dinner', minutes: 240),
          _stop('Bar', hours: bar),
        ],
      );
      // At 3:00 it closed at 2:00 and opens again at 18:00 of that day.
      expect(day.last.warnings, [
        (kind: StopWarningKind.beforeOpening, arrival: _at(27), time: _at(42)),
      ]);
    });

    test('hours that cannot be read give no warning', () {
      final day = scheduleDay(
        date: _monday,
        stops: [_stop('Shop', hours: 'by appointment')],
      );

      expect(day.single.hours, HoursCheck.unverified);
      expect(day.single.warnings, isEmpty);
    });

    test('without a date the hours are not checked', () {
      final day = scheduleDay(
        date: null,
        stops: [_stop('Uffizi', hours: 'Mo off')],
      );

      expect(day.single.hours, HoursCheck.needsDate);
      expect(day.single.warnings, isEmpty);
    });
  });
}
