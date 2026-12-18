// SPDX-License-Identifier: GPL-3.0-or-later

import 'package:flutter_test/flutter_test.dart';
import 'package:itinerea/core/models/ids.dart';
import 'package:itinerea/core/models/place.dart';
import 'package:itinerea/core/models/route.dart';
import 'package:itinerea/core/models/stop.dart';
import 'package:itinerea/core/models/time.dart';
import 'package:itinerea/core/models/trip.dart';
import 'package:itinerea/features/day/day_schedule.dart';
import 'package:itinerea/features/day/leg_repository.dart';
import 'package:itinerea/features/day/stop_repository.dart';
import 'package:itinerea/features/trips/trip_plan.dart';

// An itinerary: legs nobody chose are walks.
const SegmentInfo _segment = SegmentInfo(
  id: EntityId('segment'),
  type: SegmentType.itinerary,
  startDayIndex: 0,
);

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

DayLeg _leg(
  DayStop from,
  DayStop to, {
  int? minutes,
  LegMode? mode,
  LocalTime? departure,
}) => DayLeg(
  from: from,
  to: to,
  chosenMode: mode,
  durationMin: minutes,
  manual: minutes != null,
  departureTime: departure,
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

  group('a fixed time more than 12 hours before the arrival', () {
    test('is after midnight', () {
      final day = scheduleDay(
        date: _tuesday,
        dayStart: const LocalTime(22, 50),
        stops: [
          _stop('A'),
          _stop('B', fixedAt: const LocalTime(0, 30)),
        ],
      );

      expect(_starts(day), [_at(22, 50), _at(24, 30)]);
      expect(day.last.freeBefore, 40);
      expect(day.last.warnings, isEmpty);
    });

    test('is not when less: the stop is late', () {
      final day = scheduleDay(
        date: _tuesday,
        dayStart: const LocalTime(22, 50),
        stops: [
          _stop('A'),
          _stop('B', fixedAt: const LocalTime(23, 30)),
        ],
      );

      expect(_starts(day), [_at(22, 50), _at(23, 30)]);
      expect(day.last.warnings, [
        (kind: StopWarningKind.late, arrival: _at(23, 50), time: _at(23, 30)),
      ]);
    });

    test('is not for the first stop: the day starts there', () {
      final day = scheduleDay(
        date: _tuesday,
        dayStart: const LocalTime(13, 0),
        stops: [
          _stop('A', fixedAt: const LocalTime(0, 30)),
          _stop('B'),
        ],
      );

      expect(_starts(day), [_at(0, 30), _at(1, 30)]);
    });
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
  group('legs (F1.4)', () {
    final a = _stop('A');
    final b = _stop('B', minutes: 90);
    final c = _stop('C');

    test('each stop starts when the one before ends, plus the leg', () {
      final day = scheduleDay(
        segment: _segment,
        date: _tuesday,
        stops: [a, b, c],
        legs: [_leg(a, b, minutes: 20), _leg(b, c, minutes: 15)],
      );

      expect(_starts(day), [_at(9), _at(10, 20), _at(12, 5)]);
      expect(day.first.legBefore, isNull);
      expect(day[1].legBefore?.departure, _at(10));
      expect(day[1].legBefore?.arrival, _at(10, 20));
      expect(day.expand((stop) => stop.warnings), isEmpty);
    });

    test('a leg without a duration counts 0', () {
      final day = scheduleDay(
        segment: _segment,
        date: _tuesday,
        stops: [a, b],
        legs: [_leg(a, b)],
      );

      expect(_starts(day), [_at(9), _at(10)]);
      expect(day.last.legBefore?.arrival, _at(10));
    });

    group('a calculated route (F1.5)', () {
      DayLeg routed(DayLeg leg, {LegMode mode = LegMode.walk}) => DayLeg(
        from: leg.from,
        to: leg.to,
        chosenMode: leg.chosenMode,
        durationMin: leg.durationMin,
        manual: leg.manual,
        route: leg.routeOf(
          const RouteCalculation(
            geometry: '',
            durationMin: 25,
            distanceM: 2000,
          ),
          mode: mode,
          provider: 'valhalla-fossgis',
          now: DateTime.utc(2026, 12, 17),
        ),
      );

      test('gives the duration of a leg nobody entered by hand', () {
        final day = scheduleDay(
          segment: _segment,
          date: _tuesday,
          stops: [a, b],
          legs: [routed(_leg(a, b))],
        );

        expect(day.last.legBefore?.durationMin, 25);
        expect(_starts(day), [_at(9), _at(10, 25)]);
        expect(legsWithoutDuration(day), 0);
      });

      test('for another means counts 0, as a leg without a duration', () {
        final day = scheduleDay(
          segment: _segment,
          date: _tuesday,
          stops: [a, b],
          legs: [routed(_leg(a, b, mode: LegMode.bike))],
        );

        expect(day.last.legBefore?.mode, LegMode.bike);
        expect(day.last.legBefore?.durationMin, isNull);
        expect(_starts(day), [_at(9), _at(10)]);
        expect(legsWithoutDuration(day), 1);
      });

      test('gives way to a duration entered by hand', () {
        final day = scheduleDay(
          segment: _segment,
          date: _tuesday,
          stops: [a, b],
          legs: [routed(_leg(a, b, minutes: 40))],
        );

        expect(_starts(day), [_at(9), _at(10, 40)]);
      });
    });

    test('a leg that does not link two neighbouring stops is left out, and '
        'the pair gets a leg with no data', () {
      final day = scheduleDay(
        segment: _segment,
        date: _tuesday,
        stops: [a, b, c],
        legs: [_leg(a, c, minutes: 30), _leg(c, b, minutes: 30)],
      );

      expect(_starts(day), [_at(9), _at(10), _at(11, 30)]);
      expect(day.first.legBefore, isNull);
      expect(
        [for (final stop in day.skip(1)) stop.legBefore?.leg.durationMin],
        [null, null],
      );
      expect(day[1].legBefore?.leg.from, a);
      expect(day[2].legBefore?.leg.to, c);
    });

    test('without legs every pair gets one with no data', () {
      final day = scheduleDay(date: _tuesday, stops: [a, b]);

      expect(day.last.legBefore?.leg.legId, isNull);
      expect(day.last.legBefore?.departure, _at(10));
      expect(day.last.start, _at(10));
    });

    test('a fixed stop after a leg has the free time that is left', () {
      final fixed = _stop('B', fixedAt: const LocalTime(11, 0));
      final day = scheduleDay(
        segment: _segment,
        date: _tuesday,
        stops: [a, fixed],
        legs: [_leg(a, fixed, minutes: 20)],
      );

      expect(day.last.start, _at(11));
      expect(day.last.freeBefore, 40);
    });

    test('a fixed stop that the leg makes late gets the warning', () {
      final fixed = _stop('B', fixedAt: const LocalTime(10, 15));
      final day = scheduleDay(
        segment: _segment,
        date: _tuesday,
        stops: [a, fixed],
        legs: [_leg(a, fixed, minutes: 30)],
      );

      expect(day.last.start, _at(10, 15));
      expect(day.last.warnings, [
        (kind: StopWarningKind.late, arrival: _at(10, 30), time: _at(10, 15)),
      ]);
    });

    group('a fixed departure', () {
      test('later than the stop before leaves free time and never moves', () {
        final day = scheduleDay(
          segment: _segment,
          date: _tuesday,
          stops: [a, b],
          legs: [
            _leg(
              a,
              b,
              minutes: 45,
              mode: LegMode.train,
              departure: const LocalTime(10, 30),
            ),
          ],
        );

        final leg = day.last.legBefore!;
        expect(leg.departure, _at(10, 30));
        expect(leg.freeBefore, 30);
        expect(leg.warnings, isEmpty);
        expect(day.last.start, _at(11, 15));
      });

      test('earlier than the end of the stop before gives a warning', () {
        final day = scheduleDay(
          segment: _segment,
          date: _tuesday,
          stops: [a, b],
          legs: [
            _leg(
              a,
              b,
              minutes: 30,
              mode: LegMode.bus,
              departure: const LocalTime(9, 45),
            ),
          ],
        );

        final leg = day.last.legBefore!;
        expect(leg.departure, _at(9, 45));
        expect(leg.freeBefore, 0);
        expect(leg.warnings, [
          (
            kind: StopWarningKind.missedDeparture,
            arrival: _at(10),
            time: _at(9, 45),
          ),
        ]);
        expect(day.last.start, _at(10, 15));
      });

      test('counts only for a means with a timetable', () {
        final day = scheduleDay(
          segment: _segment,
          date: _tuesday,
          stops: [a, b],
          legs: [
            _leg(
              a,
              b,
              minutes: 10,
              mode: LegMode.walk,
              departure: const LocalTime(10, 30),
            ),
          ],
        );

        expect(day.last.legBefore?.departure, _at(10));
        expect(day.last.start, _at(10, 10));
      });

      test('without a duration: the next stop starts at the departure', () {
        final day = scheduleDay(
          segment: _segment,
          date: _tuesday,
          stops: [a, b],
          legs: [
            _leg(a, b, mode: LegMode.ferry, departure: const LocalTime(11, 0)),
          ],
        );

        expect(day.last.start, _at(11));
      });

      test('at 0:30 after a stop ending at 23:50 leaves the next day', () {
        final day = scheduleDay(
          segment: _segment,
          date: _tuesday,
          dayStart: const LocalTime(22, 50),
          stops: [a, b],
          legs: [
            _leg(
              a,
              b,
              minutes: 45,
              mode: LegMode.train,
              departure: const LocalTime(0, 30),
            ),
          ],
        );

        final leg = day.last.legBefore!;
        expect(leg.departure, _at(24, 30));
        expect(leg.freeBefore, 40);
        expect(leg.warnings, isEmpty);
        expect(day.last.start, _at(25, 15));
      });

      test('at 23:30 after a stop ending at 23:50 is missed', () {
        final day = scheduleDay(
          segment: _segment,
          date: _tuesday,
          dayStart: const LocalTime(22, 50),
          stops: [a, b],
          legs: [
            _leg(
              a,
              b,
              minutes: 45,
              mode: LegMode.train,
              departure: const LocalTime(23, 30),
            ),
          ],
        );

        final leg = day.last.legBefore!;
        expect(leg.departure, _at(23, 30));
        expect(leg.warnings, [
          (
            kind: StopWarningKind.missedDeparture,
            arrival: _at(23, 50),
            time: _at(23, 30),
          ),
        ]);
        // A fixed departure never moves: the train arrives at 0:15.
        expect(day.last.start, _at(24, 15));
      });
    });

    test('the legs on both sides of a skipped stop count', () {
      final skipped = _stop('B', status: StopStatus.skipped);
      final day = scheduleDay(
        segment: _segment,
        date: _tuesday,
        stops: [a, skipped, c],
        legs: [_leg(a, skipped, minutes: 10), _leg(skipped, c, minutes: 20)],
      );

      expect(_starts(day), [_at(9), null, _at(10, 30)]);
      expect(day[1].legBefore?.arrival, _at(10, 10));
      expect(day[1].warnings, isEmpty);
    });

    test('after a skipped first stop, the next one can be late', () {
      final skipped = _stop('A', status: StopStatus.skipped);
      final fixed = _stop('B', fixedAt: const LocalTime(9, 15));
      final day = scheduleDay(
        segment: _segment,
        date: _tuesday,
        stops: [skipped, fixed],
        legs: [_leg(skipped, fixed, minutes: 30)],
      );

      expect(day.last.start, _at(9, 15));
      expect(day.last.warnings, [
        (kind: StopWarningKind.late, arrival: _at(9, 30), time: _at(9, 15)),
      ]);
    });

    test('times go on after midnight', () {
      final day = scheduleDay(
        segment: _segment,
        date: _tuesday,
        dayStart: const LocalTime(23, 0),
        stops: [a, b],
        legs: [_leg(a, b, minutes: 30)],
      );

      expect(_starts(day), [_at(23), _at(24, 30)]);
    });
  });
}
