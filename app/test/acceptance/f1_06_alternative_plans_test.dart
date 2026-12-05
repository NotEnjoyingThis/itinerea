// SPDX-License-Identifier: GPL-3.0-or-later

// Acceptance criteria of F1.6 (PRD 6) for the plans of stops, on a database
// in memory. The plans of legs come with M4; the budget rules need the
// expenses of M5, so the parts about the budget stay skipped until then.
// test/features/day/plans_test.dart covers the same rules on screen,
// flow FL2 included.

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:itinerea/core/database/data_database.dart';
import 'package:itinerea/core/database/entity_store.dart';
import 'package:itinerea/core/models/ids.dart';
import 'package:itinerea/core/models/stop.dart';
import 'package:itinerea/core/models/time.dart';
import 'package:itinerea/features/day/day_schedule.dart';
import 'package:itinerea/features/day/stop_repository.dart';

void main() {
  group('F1.6 Alternatives (plans A, B, C, D)', () {
    late DataDatabase db;
    late StopRepository stops;
    final trip = EntityId.generate();
    final day = EntityId.generate();
    final date = LocalDate(2026, 3, 12);
    late EntityId cliffs;

    setUp(() async {
      db = DataDatabase(NativeDatabase.memory());
      stops = StopRepository(await EntityStore.open(db));
      cliffs = await stops.addStop(
        tripId: trip,
        dayId: day,
        name: 'Gita alle scogliere',
        durationMin: 240,
      );
      await stops.addPlan(tripId: trip, slotId: cliffs, name: 'Museo');
      await stops.addStop(tripId: trip, dayId: day, name: 'Cena');
    });

    tearDown(() => db.close());

    Future<List<({String name, int? start})>> theDay() async => [
      for (final stop in scheduleDay(
        stops: await stops.stopsOfDay(day),
        date: date,
      ))
        (name: stop.stop.name, start: stop.start),
    ];

    test(
      'switching a stop from plan A to plan B recalculates the following times',
      () async {
        await stops.setActivePlan(cliffs, Plan.b);

        expect(await theDay(), [
          (name: 'Museo', start: 9 * 60),
          (name: 'Cena', start: 10 * 60),
        ]);
      },
    );

    test(
      'switching from plan A to plan B changes the budget only if plan B has a booking or a recorded expense',
      () {},
      skip: 'M5 – F1.10',
    );

    test('going back to plan A restores everything as it was', () async {
      final before = await theDay();
      final planA = (await stops.plansOf(cliffs)).first;

      await stops.setActivePlan(cliffs, Plan.b);
      await stops.setActivePlan(cliffs, Plan.a);

      expect(await theDay(), before);
      final after = (await stops.plansOf(cliffs)).first;
      expect(after.name, planA.name);
      expect(after.durationMin, planA.durationMin);
      expect(after.status, planA.status);
    });

    test(
      'an expense already recorded for plan A stays in the budget after switching to plan B',
      () {},
      skip: 'M5 – F1.10',
    );
  });
}
