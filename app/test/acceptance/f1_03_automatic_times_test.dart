// SPDX-License-Identifier: GPL-3.0-or-later

// Acceptance criteria of F1.3 (PRD 6). Criteria 1 and 3 are checked here on
// the rules of the day (features/day/day_schedule.dart).
//
// 2. "Warnings appear both in the day list and on the stop":
//    test/features/day/day_times_test.dart ("a fixed stop that cannot be
//    reached in time") finds the same warning in the row of the stop and in
//    its details, and checks the warnings of opening hours in the list.
//
// In M3 a stop with a time fixed by hand stands for a booked stop: bookings
// arrive with M5 and fix the time of their stop in the same way.

import 'package:flutter_test/flutter_test.dart';
import 'package:itinerea/core/models/ids.dart';
import 'package:itinerea/core/models/stop.dart';
import 'package:itinerea/core/models/time.dart';
import 'package:itinerea/features/day/day_schedule.dart';
import 'package:itinerea/features/day/stop_repository.dart';

DayStop _stop(String name, {int minutes = 60, LocalTime? fixedAt}) => DayStop(
  slotId: EntityId.generate(),
  stopId: EntityId.generate(),
  orderKey: 'a',
  name: name,
  kind: StopKind.free,
  durationMin: minutes,
  startTime: fixedAt,
  timeFixed: fixedAt != null,
);

int _at(int hour, [int minute = 0]) => hour * 60 + minute;

void main() {
  group('F1.3 Automatic times and warnings', () {
    final date = LocalDate(2026, 3, 12);

    test('adding 30 minutes to stop 2 shifts stops 3 and 4 by 30 minutes, keeps booked stop 5 at 15:00 and shows the delay warning if needed', () {
      List<ScheduledStop> day(int secondMinutes) => scheduleDay(
        date: date,
        stops: [
          _stop('1'),
          _stop('2', minutes: secondMinutes),
          _stop('3'),
          _stop('4'),
          _stop('5', fixedAt: const LocalTime(15, 0)),
        ],
      );
      List<int?> starts(List<ScheduledStop> stops) => [
        for (final stop in stops) stop.start,
      ];

      final before = day(60);
      final after = day(90);

      expect(starts(after)[2]! - starts(before)[2]!, 30);
      expect(starts(after)[3]! - starts(before)[3]!, 30);
      expect(after[4].start, _at(15));
      expect(after[4].warnings, isEmpty);
      // When stop 2 grows so much that stop 4 ends after 15:00.
      final late = day(240);
      expect(late[4].start, _at(15));
      expect(late[4].warnings.single.kind, StopWarningKind.late);
    });

    test('arriving at 14:20 at a stop booked for 15:00 shows 40 minutes of free time before it', () {
      final day = scheduleDay(
        date: date,
        stops: [
          _stop('Uffizi', minutes: 320),
          _stop('Cena', fixedAt: const LocalTime(15, 0)),
        ],
      );

      expect(day.first.end, _at(14, 20));
      expect(day.last.freeBefore, 40);
    });
  });
}
