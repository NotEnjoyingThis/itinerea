// SPDX-License-Identifier: GPL-3.0-or-later

// Acceptance criteria of F1.6 (PRD 6) for the plans of stops and of legs, on
// a database in memory. The budget rules need the expenses of M5, so the
// parts about the budget stay skipped until then.
// test/features/day/plans_test.dart and
// test/features/routes/leg_plans_test.dart cover the same rules on screen,
// flow FL2 included.

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:itinerea/core/database/data_database.dart';
import 'package:itinerea/core/database/entity_store.dart';
import 'package:itinerea/core/models/ids.dart';
import 'package:itinerea/core/models/stop.dart';
import 'package:itinerea/core/models/time.dart';
import 'package:itinerea/core/models/trip.dart';
import 'package:itinerea/features/day/day_schedule.dart';
import 'package:itinerea/features/day/leg_repository.dart';
import 'package:itinerea/features/day/stop_repository.dart';
import 'package:itinerea/features/trips/trip_plan.dart';

const SegmentInfo _segment = SegmentInfo(
  id: EntityId('segment'),
  type: SegmentType.itinerary,
  startDayIndex: 0,
);

void main() {
  group('F1.6 Alternatives (plans A, B, C, D)', () {
    late DataDatabase db;
    late StopRepository stops;
    late LegRepository legs;
    final trip = EntityId.generate();
    final day = EntityId.generate();
    final date = LocalDate(2026, 3, 12);
    late EntityId cliffs;

    setUp(() async {
      db = DataDatabase(NativeDatabase.memory());
      final store = await EntityStore.open(db);
      stops = StopRepository(store);
      legs = LegRepository(store);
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

    /// The leg between the two stops.
    Future<DayLeg> leg() async =>
        (await legs.legsOfDay(day, await stops.stopsOfDay(day))).single;

    Future<List<({String name, int? start})>> theDay() async => [
      for (final stop in scheduleDay(
        stops: await stops.stopsOfDay(day),
        date: date,
        legs: [await leg()],
        segment: _segment,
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

    test('switching a leg from plan A to plan B recalculates the following times, and going back to plan A restores everything as it was', () async {
      Future<void> setDuration(LegMode mode, int minutes) async =>
          legs.setDuration(
            tripId: trip,
            dayId: day,
            leg: await leg(),
            mode: mode,
            minutes: minutes,
          );
      await setDuration(LegMode.walk, 45);
      await legs.addPlan(
        tripId: trip,
        dayId: day,
        leg: await leg(),
        mode: LegMode.bus,
      );
      final planA = await leg();
      final before = await theDay();
      expect(before.last, (name: 'Cena', start: 13 * 60 + 45));

      await legs.setActivePlan(planA.alternatives.single.legId!);
      await setDuration(LegMode.bus, 10);
      expect((await theDay()).last, (name: 'Cena', start: 13 * 60 + 10));

      await legs.setActivePlan(planA.legId!);
      expect(await theDay(), before);
      final after = await leg();
      expect(
        (after.plan, after.chosenMode, after.durationMin),
        (Plan.a, LegMode.walk, 45),
      );
    });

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
