// SPDX-License-Identifier: GPL-3.0-or-later

// Acceptance criteria of F1.4 (PRD 6), on a database in memory.
//
// 1. A new means removes the duration entered by hand for the old one, and
//    brings its calculated duration: the times of the day follow.
//    test/features/day/day_legs_test.dart checks the same on screen, with
//    "Restore".
// 2. The route is saved in the leg: offline it stays, and counts while it
//    fits the means and the places (F1.5).

import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:itinerea/core/database/data_database.dart';
import 'package:itinerea/core/database/database_providers.dart';
import 'package:itinerea/core/database/entity_store.dart';
import 'package:itinerea/core/models/ids.dart';
import 'package:itinerea/core/models/place.dart';
import 'package:itinerea/core/models/stop.dart';
import 'package:itinerea/core/models/trip.dart';
import 'package:itinerea/core/net/http_transport.dart';
import 'package:itinerea/core/net/throttle.dart';
import 'package:itinerea/core/providers/service_providers.dart';
import 'package:itinerea/core/providers/valhalla_routing.dart';
import 'package:itinerea/features/day/day_schedule.dart';
import 'package:itinerea/features/day/leg_repository.dart';
import 'package:itinerea/features/day/stop_repository.dart';
import 'package:itinerea/features/routes/day_routes.dart';
import 'package:itinerea/features/trips/trip_plan.dart';
import 'package:itinerea/features/trips/trip_providers.dart';
import 'package:itinerea/features/trips/trip_repository.dart';

import '../support/fake_transport.dart';
import '../support/valhalla_samples.dart';

// An itinerary: legs nobody chose are walks.
const SegmentInfo _segment = SegmentInfo(
  id: EntityId('segment'),
  type: SegmentType.itinerary,
  startDayIndex: 0,
);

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
        segment: _segment,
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
  });

  // With routes (F1.5): the routes of the open day are calculated by
  // themselves through Valhalla, here on a fake transport.
  group('F1.4 Legs and means of transport, with calculated routes', () {
    TestWidgetsFlutterBinding.ensureInitialized();
    late DataDatabase db;
    late FakeTransport transport;
    late ProviderContainer container;
    late EntityId trip;
    late EntityId day;

    setUp(() async {
      db = DataDatabase(NativeDatabase.memory());
      // 10 minutes on foot, 4 by car.
      transport = FakeTransport(
        (uri) => uri.queryParameters['json']!.contains('"auto"')
            ? valhallaAnswer(seconds: 240, km: 1.3)
            : valhallaAnswer(seconds: 600, km: 0.9),
      );
      container = ProviderContainer(
        overrides: [
          dataDatabaseProvider.overrideWith((ref) => db),
          routingProvider.overrideWithValue(
            ValhallaRouting(
              transport: transport,
              throttle: Throttle(Duration.zero, wait: (_) async {}),
            ),
          ),
        ],
      );
      final trips = TripRepository(await EntityStore.open(db));
      trip = await trips.createTrip(
        const TripDraft(
          type: SegmentType.itinerary,
          name: 'Firenze',
          dayCount: 1,
          timezone: 'Europe/Rome',
          currency: 'EUR',
        ),
      );
      day = (await trips.days(trip)).first.id;
      final stops = StopRepository(await EntityStore.open(db));
      for (final (name, at) in [
        ('Uffizi', const Coordinates(lat: 43.76783, lon: 11.25529)),
        ('Duomo', const Coordinates(lat: 43.77311, lon: 11.25598)),
      ]) {
        await stops.addStop(
          tripId: trip,
          dayId: day,
          name: name,
          durationMin: 60,
          place: PlaceSnapshot(name: name, coordinates: at),
        );
      }
    });

    tearDown(() async {
      container.dispose();
      await db.close();
    });

    ProviderSubscription<DayRoutesState> openDay() => container.listen(
      dayRoutesProvider((tripId: trip, dayId: day)),
      (_, _) {},
    );

    Future<List<ScheduledStop>> theDay() async {
      final segments = await container.read(tripSegmentsProvider(trip).future);
      return scheduleDay(
        segment: Segments.ofDay(segments, 0),
        stops: await container.read(dayStopsProvider(day).future),
        date: null,
        legs: await container.read(dayLegsProvider(day).future),
      );
    }

    /// Chooses [mode] for the leg, as its details do.
    Future<void> choose(LegMode mode) async {
      final legs = LegRepository(await EntityStore.open(db));
      final leg = (await container.read(dayLegsProvider(day).future)).single;
      await legs.setMode(tripId: trip, dayId: day, leg: leg, mode: mode);
      container.invalidate(dayLegsProvider(day));
      await pumpEventQueue();
    }

    test('a new means brings its calculated duration, and the times of the '
        'day follow', () async {
      openDay();
      await pumpEventQueue();
      expect((await theDay()).map((stop) => stop.start), [540, 610]);

      await choose(LegMode.car);

      expect(transport.requests, hasLength(2));
      final schedule = await theDay();
      expect(schedule.last.legBefore?.mode, LegMode.car);
      expect(schedule.map((stop) => stop.start), [540, 604]);
      expect(legsWithoutDuration(schedule), 0);
    });

    test('a calculated leg stays available offline with the last saved '
        'route', () async {
      final online = openDay();
      await pumpEventQueue();
      online.close();
      await pumpEventQueue();
      transport.goOffline();

      // The day opened again offline: its route is saved in the leg.
      openDay();
      await pumpEventQueue();
      expect(transport.requests, hasLength(1), reason: 'nothing to ask');
      expect((await theDay()).map((stop) => stop.start), [540, 610]);

      // A means not calculated yet waits for the connection; the route of
      // before stays, and counts again with its means.
      await choose(LegMode.car);
      expect(
        container.read(dayRoutesProvider((tripId: trip, dayId: day))).stoppedBy,
        ServiceFailureKind.noConnection,
      );
      expect((await theDay()).map((stop) => stop.start), [540, 600]);
      await choose(LegMode.walk);
      expect((await theDay()).map((stop) => stop.start), [540, 610]);
      expect(transport.requests, hasLength(2));
    });
  });
}
