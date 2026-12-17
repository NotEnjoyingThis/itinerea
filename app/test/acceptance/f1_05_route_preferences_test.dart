// SPDX-License-Identifier: GPL-3.0-or-later

// Acceptance criteria of F1.5 (PRD 6), on a database in memory, with a
// routing service that answers when the test says so.
//
// 1. Route preferences come with the second part of step 3 of M4 (3b).
// 2. A route edited by hand is never replaced by itself: here it is
//    prepared in the data, since editing comes with step 5 of M4.

import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:itinerea/core/database/data_database.dart';
import 'package:itinerea/core/database/database_providers.dart';
import 'package:itinerea/core/database/entity_store.dart';
import 'package:itinerea/core/models/place.dart';
import 'package:itinerea/core/models/route.dart';
import 'package:itinerea/core/models/stop.dart';
import 'package:itinerea/core/models/trip.dart';
import 'package:itinerea/core/providers/service_providers.dart';
import 'package:itinerea/features/day/leg_repository.dart';
import 'package:itinerea/features/day/stop_repository.dart';
import 'package:itinerea/features/routes/day_routes.dart';
import 'package:itinerea/features/trips/trip_plan.dart';
import 'package:itinerea/features/trips/trip_providers.dart';
import 'package:itinerea/features/trips/trip_repository.dart';

import '../support/fake_routing.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('F1.5 Routes with preferences', () {
    test(
      'with "avoid motorways" on, the calculated route uses no motorway when an alternative exists',
      () {},
      skip: 'M4 – F1.5',
    );

    test('a route edited by hand stays saved and is recalculated only when '
        'the user asks', () async {
      final db = DataDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final routing = FakeRouting();
      final container = ProviderContainer(
        overrides: [
          dataDatabaseProvider.overrideWith((ref) => db),
          routingProvider.overrideWithValue(routing),
        ],
      );
      addTearDown(container.dispose);
      final trips = TripRepository(await EntityStore.open(db));
      final trip = await trips.createTrip(
        const TripDraft(
          type: SegmentType.roadtrip,
          vehicleKind: VehicleKind.motorbike,
          name: 'Toscana',
          dayCount: 1,
          timezone: 'Europe/Rome',
          currency: 'EUR',
        ),
      );
      final day = (await trips.days(trip)).first.id;
      final stops = StopRepository(await EntityStore.open(db));
      for (final (name, at) in [
        ('Firenze', const Coordinates(lat: 43.7696, lon: 11.2558)),
        ('Siena', const Coordinates(lat: 43.3188, lon: 11.3308)),
      ]) {
        await stops.addStop(
          tripId: trip,
          dayId: day,
          name: name,
          place: PlaceSnapshot(name: name, coordinates: at),
        );
      }
      final legs = LegRepository(await EntityStore.open(db));
      Future<DayLeg> theLeg() async =>
          (await legs.legsOfDay(day, await stops.stopsOfDay(day))).single;
      final calculated = (await theLeg()).routeOf(
        const RouteCalculation(
          geometry: '_onnrAo~~mT~moZonqC',
          durationMin: 95,
          distanceM: 84000,
        ),
        mode: LegMode.motorbike,
        provider: 'valhalla-fossgis',
        now: DateTime.utc(2026, 12, 1),
      );
      await legs.saveRoute(
        tripId: trip,
        dayId: day,
        leg: await theLeg(),
        route: Route.fromJson({...calculated.toJson(), 'editedByUser': true}),
      );

      // Opened, and with a stop moved to another place: the edited route
      // is never calculated by itself.
      final open = dayRoutesProvider((tripId: trip, dayId: day));
      container.listen(open, (_, _) {});
      await pumpEventQueue();
      await stops.setPlace(
        (await theLeg()).to.stopId,
        const PlaceSnapshot(
          name: 'Siena',
          coordinates: Coordinates(lat: 43.3200, lon: 11.3300),
        ),
      );
      // As the app does after a change of place.
      container.invalidate(dayStopsProvider(day));
      await pumpEventQueue();
      expect(routing.calls, isEmpty);
      expect((await theLeg()).route?.durationMin, 95);
      expect((await theLeg()).route?.editedByUser, isTrue);

      // Only "Recalculate" replaces it.
      container
          .read(open.notifier)
          .recalculate(await theLeg(), LegMode.motorbike);
      await pumpEventQueue();
      routing.answer(97);
      await pumpEventQueue();

      final route = (await theLeg()).route;
      expect(route?.durationMin, 97);
      expect(route?.editedByUser, isFalse);
    });
  });
}
