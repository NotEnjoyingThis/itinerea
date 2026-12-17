// SPDX-License-Identifier: GPL-3.0-or-later

// Acceptance criteria of F1.4 (PRD 6), on a database in memory.
//
// 1. Until routes are calculated (M4, step 3) the duration of a leg is
//    entered by hand, for its means: a new means removes it and the times of
//    the day follow. With routes the new means also brings its calculated
//    duration. test/features/day/day_legs_test.dart checks the same on
//    screen, with "Restore".
// 2. Routes and their copy for offline use come with step 3 of M4.

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:itinerea/core/database/data_database.dart';
import 'package:itinerea/core/database/entity_store.dart';
import 'package:itinerea/core/models/ids.dart';
import 'package:itinerea/core/models/stop.dart';
import 'package:itinerea/features/day/day_schedule.dart';
import 'package:itinerea/features/day/leg_repository.dart';
import 'package:itinerea/features/day/stop_repository.dart';

void main() {
  group('F1.4 Legs and means of transport', () {
    late DataDatabase db;
    late StopRepository stops;
    late LegRepository legs;
    final trip = EntityId.generate();
    final day = EntityId.generate();

    setUp(() async {
      db = DataDatabase(NativeDatabase.memory());
      final store = await EntityStore.open(db);
      stops = StopRepository(store);
      legs = LegRepository(store);
      for (final name in ['Uffizi', 'Ponte Vecchio', 'Palazzo Pitti']) {
        await stops.addStop(
          tripId: trip,
          dayId: day,
          name: name,
          durationMin: 60,
        );
      }
    });

    tearDown(() => db.close());

    Future<List<ScheduledStop>> theDay() async {
      final dayStops = await stops.stopsOfDay(day);
      return scheduleDay(
        stops: dayStops,
        date: null,
        legs: await legs.legsOfDay(day, dayStops),
      );
    }

    test('changing the means of transport updates the duration and the times of the day', () async {
      await legs.setDuration(
        tripId: trip,
        dayId: day,
        leg: (await theDay())[1].legBefore!.leg,
        mode: LegMode.walk,
        minutes: 30,
      );
      var schedule = await theDay();
      expect(schedule.map((stop) => stop.start), [540, 630, 690]);

      await legs.setMode(
        tripId: trip,
        dayId: day,
        leg: schedule[1].legBefore!.leg,
        mode: LegMode.taxi,
      );

      schedule = await theDay();
      final leg = schedule[1].legBefore!.leg;
      expect(leg.chosenMode, LegMode.taxi);
      // Entered for the walk, it does not hold for the taxi.
      expect(leg.durationMin, isNull);
      expect(schedule.map((stop) => stop.start), [540, 600, 660]);
      expect(legsWithoutDuration(schedule), 2);
    });

    test(
      'a calculated leg stays available offline with the last saved route',
      () {},
      skip: 'M4 – F1.4',
    );
  });
}
