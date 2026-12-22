// SPDX-License-Identifier: GPL-3.0-or-later

// Acceptance criteria of F1.5 (PRD 6), on a database in memory, without
// the network.
//
// 1. "Avoid motorways" goes to Valhalla, which avoids them if it can (they
//    are preferences, not bans, PRD 16.3); a route that still uses one
//    says so. The answers are made up, in the form of Valhalla 3.9.
// 2. A route edited by hand is never replaced by itself: in the data, and
//    with the route edited on its screen (S07).

import 'dart:convert';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter/widgets.dart' show Key, Offset, SizedBox;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:itinerea/core/database/data_database.dart';
import 'package:itinerea/core/database/database_providers.dart';
import 'package:itinerea/core/database/entity_store.dart';
import 'package:itinerea/core/models/ids.dart';
import 'package:itinerea/core/models/place.dart';
import 'package:itinerea/core/models/route.dart';
import 'package:itinerea/core/models/stop.dart';
import 'package:itinerea/core/models/trip.dart';
import 'package:itinerea/core/net/throttle.dart';
import 'package:itinerea/core/providers/service_providers.dart';
import 'package:itinerea/core/providers/valhalla_routing.dart';
import 'package:itinerea/features/day/leg_repository.dart';
import 'package:itinerea/features/day/stop_repository.dart';
import 'package:itinerea/features/routes/day_routes.dart';
import 'package:itinerea/features/trips/trip_plan.dart';
import 'package:itinerea/features/trips/trip_providers.dart';
import 'package:itinerea/features/trips/trip_repository.dart';

import '../support/fake_routing.dart';
import '../support/fake_transport.dart';
import '../support/test_app.dart';
import '../support/valhalla_samples.dart';

const _florence = Coordinates(lat: 43.7696, lon: 11.2558);
const _siena = Coordinates(lat: 43.3188, lon: 11.3308);
const _pisa = Coordinates(lat: 43.7228, lon: 10.3966);

/// A roadtrip of one day by motorbike, in [db], with a stop in each of
/// [places].
Future<({EntityId trip, EntityId day})> _motorbikeDay(
  DataDatabase db,
  List<(String, Coordinates)> places,
) async {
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
  for (final (name, at) in places) {
    await stops.addStop(
      tripId: trip,
      dayId: day,
      name: name,
      place: PlaceSnapshot(name: name, coordinates: at),
    );
  }
  return (trip: trip, day: day);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('F1.5 Routes with preferences', () {
    test('with "avoid motorways" on, the calculated route uses no motorway '
        'when an alternative exists; when none does, the leg says '
        'so', () async {
      final db = DataDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      Map<String, Object?> asked(Uri uri) =>
          jsonDecode(uri.queryParameters['json']!) as Map<String, Object?>;
      // Valhalla: the fastest way to Siena and to Pisa is on the motorway;
      // without it, Siena has another way, Pisa none.
      final transport = FakeTransport((uri) {
        final request = asked(uri);
        final toPisa = jsonEncode(request['locations']).contains('10.3966');
        final avoiding = request['costing_options'] != null;
        return valhallaAnswer(
          seconds: avoiding && !toPisa ? 5880 : 4245,
          km: 80,
          flagged: avoiding && !toPisa ? const {} : const {'highway': 12},
        );
      });
      final container = ProviderContainer(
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
      addTearDown(container.dispose);
      final (:trip, :day) = await _motorbikeDay(db, [
        ('Firenze', _florence),
        ('Siena', _siena),
        ('Pisa', _pisa),
      ]);
      // "Avoid motorways" in the route preferences of the trip.
      final trips = TripRepository(await EntityStore.open(db));
      await trips.setRouteProfile(
        trip,
        const RouteProfile(avoidHighways: true),
      );

      container.listen(
        dayRoutesProvider((tripId: trip, dayId: day)),
        (_, _) {},
      );
      await pumpEventQueue();

      expect(transport.requests, hasLength(2));
      for (final request in transport.requests) {
        expect(asked(request)['costing_options'], {
          'motorcycle': {'use_highways': 0},
        });
      }
      final stops = StopRepository(await EntityStore.open(db));
      final legs = await LegRepository(await EntityStore.open(db))
          .legsOfDay(day, await stops.stopsOfDay(day));
      final [toSiena, toPisa] = [for (final leg in legs) leg.route!];
      expect(toSiena.highwayM, 0);
      expect(toSiena.durationMin, 98);
      expect(toSiena.avoidsNotKept, isEmpty);
      expect(toPisa.avoidsNotKept, [(RouteAvoid.highways, 12000)]);
    });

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
      final (:trip, :day) = await _motorbikeDay(db, [
        ('Firenze', _florence),
        ('Siena', _siena),
      ]);
      final stops = StopRepository(await EntityStore.open(db));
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

    testWidgets('a route the user drags and saves stays when a stop moves and '
        'the trip is opened again, until "Calculate again"', (tester) async {
      // The app starts twice, each time with a cache of its own.
      driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
      final db = DataDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final (:trip, :day) = await _motorbikeDay(db, [
        ('Firenze', _florence),
        ('Siena', _siena),
      ]);
      final store = await EntityStore.open(db);
      final stops = StopRepository(store);
      Future<DayLeg> theLeg() async => (await LegRepository(
        store,
      ).legsOfDay(day, await stops.stopsOfDay(day))).single;
      final leg = await theLeg();
      final key = '${leg.from.slotId.value}-${leg.to.slotId.value}';

      Future<FakeRouting> openTrip() async {
        final routing = FakeRouting();
        await tester.pumpWidget(const SizedBox());
        await pumpItinerea(
          tester,
          database: db,
          overrides: [routingProvider.overrideWithValue(routing)],
        );
        await tapKey(tester, 'trip-${trip.value}');
        return routing;
      }

      // The route of the service, then dragged and saved.
      var routing = await openTrip();
      routing.answer(95);
      await tester.pumpAndSettle();
      await tapKey(tester, 'legEditRoute-$key');
      await tester.timedDrag(
        find.byKey(const Key('editRouteHandle-0')),
        const Offset(60, 0),
        const Duration(milliseconds: 200),
      );
      expect(routing.calls, hasLength(2));
      expect(routing.calls.last.waypoints, hasLength(1));
      routing.answer(110);
      await tester.pumpAndSettle();
      await tapKey(tester, 'editRouteSave');
      expect((await theLeg()).route?.durationMin, 110);
      expect((await theLeg()).route?.editedByUser, isTrue);

      // Another place for the last stop, and the trip opened again.
      await stops.setPlace(
        (await theLeg()).to.stopId,
        const PlaceSnapshot(
          name: 'Siena',
          coordinates: Coordinates(lat: 43.3200, lon: 11.3300),
        ),
      );
      routing = await openTrip();
      expect(routing.calls, isEmpty);
      expect(find.text('To be calculated again'), findsOneWidget);
      expect((await theLeg()).route?.durationMin, 110);

      await tapKey(tester, 'leg-$key');
      await tester.ensureVisible(find.byKey(const Key('legRouteRecalculate')));
      await tester.tap(find.byKey(const Key('legRouteRecalculate')));
      await tester.pump();
      expect(routing.calls.single.waypoints, isEmpty);
      routing.answer(97);
      await tester.pumpAndSettle();
      expect((await theLeg()).route?.durationMin, 97);
      expect((await theLeg()).route?.editedByUser, isFalse);
    });
  });
}
