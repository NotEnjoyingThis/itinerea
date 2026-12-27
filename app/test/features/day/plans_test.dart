// SPDX-License-Identifier: GPL-3.0-or-later

// Plans A to D of a stop (F1.6) and flow FL2: the whole app on a database
// in memory.

import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:itinerea/core/database/data_database.dart';
import 'package:itinerea/core/database/entity_store.dart';
import 'package:itinerea/core/models/ids.dart';
import 'package:itinerea/core/models/place.dart';
import 'package:itinerea/core/models/route.dart' hide Route;
import 'package:itinerea/core/models/stop.dart';
import 'package:itinerea/core/models/trip.dart';
import 'package:itinerea/core/net/http_transport.dart';

import 'package:itinerea/core/providers/service_providers.dart';
import 'package:itinerea/features/day/leg_repository.dart';
import 'package:itinerea/features/day/plans_sheet.dart';
import 'package:itinerea/features/day/stop_detail_panel.dart';
import 'package:itinerea/features/day/stop_repository.dart';
import 'package:itinerea/features/routes/day_routes.dart';
import 'package:itinerea/features/trips/trip_plan.dart';
import 'package:itinerea/features/trips/trip_repository.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/fake_routing.dart';
import '../../support/fake_transport.dart';
import '../../support/osm_samples.dart';
import '../../support/test_app.dart';
import '../../support/valhalla_samples.dart';

void main() {
  late DataDatabase database;

  setUp(() => database = DataDatabase(NativeDatabase.memory()));
  tearDown(() => database.close());

  Future<StopRepository> stops() async =>
      StopRepository(await EntityStore.open(database));

  /// A trip whose first day has a 4-hour trip to the cliffs, with the
  /// alternatives given, and a dinner after it.
  Future<({EntityId trip, EntityId day, EntityId cliffs})> createTrip({
    List<String> alternatives = const ['Museo in centro'],
  }) async {
    final trips = TripRepository(await EntityStore.open(database));
    final trip = await trips.createTrip(
      const TripDraft(
        type: SegmentType.itinerary,
        name: 'Irlanda',
        dayCount: 2,
        timezone: 'Europe/Dublin',
        currency: 'EUR',
      ),
    );
    final day = (await trips.days(trip)).first.id;
    final repository = await stops();
    final cliffs = await repository.addStop(
      tripId: trip,
      dayId: day,
      name: 'Gita alle scogliere',
      durationMin: 240,
    );
    for (final name in alternatives) {
      await repository.addPlan(tripId: trip, slotId: cliffs, name: name);
    }
    await repository.addStop(tripId: trip, dayId: day, name: 'Cena');
    return (trip: trip, day: day, cliffs: cliffs);
  }

  Future<void> openTrip(
    WidgetTester tester,
    EntityId trip, {
    FakeTransport? transport,
  }) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await pumpItinerea(tester, database: database, transport: transport);
    await tapKey(tester, 'trip-${trip.value}');
  }

  Future<List<String>> letters(EntityId slot) async => [
    for (final plan in await (await stops()).plansOf(slot)) plan.plan.name,
  ];

  Future<String> inUse(EntityId day) async =>
      (await (await stops()).stopsOfDay(day)).first.name;

  Future<DayStop> dinner(EntityId day) async =>
      (await (await stops()).stopsOfDay(day)).last;

  String startOf(WidgetTester tester, DayStop stop) => tester
      .widget<Text>(find.byKey(Key('stopStart-${stop.slotId.value}')))
      .data!;

  Future<void> openDetails(WidgetTester tester, String name) async {
    await tester.tap(find.text(name).first);
    await tester.pumpAndSettle();
    expect(find.byType(StopDetailPanel), findsOneWidget);
  }

  testWidgets('FL2: two taps put plan B in use, and the times follow', (
    tester,
  ) async {
    final trip = await createTrip();
    await openTrip(tester, trip.trip);
    expect(startOf(tester, await dinner(trip.day)), '1:00 PM');

    await tapKey(tester, 'plans-${trip.cliffs.value}'); // 1
    await tapKey(tester, 'plan-b'); // 2

    expect(await inUse(trip.day), 'Museo in centro');
    expect(find.text('Museo in centro'), findsOneWidget);
    expect(startOf(tester, await dinner(trip.day)), '10:00 AM');
  });

  testWidgets('the chip says what it does and is easy to touch', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    final trip = await createTrip();
    await openTrip(tester, trip.trip);

    expect(find.bySemanticsLabel('1 alternative, change plan'), findsOne);
    final size = tester.getSize(find.byKey(Key('plans-${trip.cliffs.value}')));
    expect(size.width, greaterThanOrEqualTo(48));
    expect(size.height, greaterThanOrEqualTo(48));
    semantics.dispose();
  });

  testWidgets('going back to plan A gives the times of before', (tester) async {
    final trip = await createTrip();
    await openTrip(tester, trip.trip);
    await tapKey(tester, 'plans-${trip.cliffs.value}');
    await tapKey(tester, 'plan-b');

    await tapKey(tester, 'plans-${trip.cliffs.value}');
    await tapKey(tester, 'plan-a');

    expect(await inUse(trip.day), 'Gita alle scogliere');
    expect(startOf(tester, await dinner(trip.day)), '1:00 PM');
  });

  testWidgets('an alternative added from the details is not in use', (
    tester,
  ) async {
    final trip = await createTrip(alternatives: []);
    await openTrip(tester, trip.trip);
    await openDetails(tester, 'Gita alle scogliere');

    await tapKey(tester, 'stopPlans');
    await tapKey(tester, 'addPlan');
    expect(find.text('Add an alternative'), findsWidgets);
    await tester.enterText(find.byKey(const Key('newStopName')), 'Museo');
    await tapKey(tester, 'newStopAdd');

    expect(await letters(trip.cliffs), ['a', 'b']);
    expect(await inUse(trip.day), 'Gita alle scogliere');
    // The plans stay open, with the new one.
    expect(find.byKey(const Key('plan-b')), findsOneWidget);
  });

  testWidgets('an alternative found by the search brings its hours', (
    tester,
  ) async {
    final transport = FakeTransport(osmServices());
    final trip = await createTrip(alternatives: []);
    await openTrip(tester, trip.trip, transport: transport);
    await openDetails(tester, 'Gita alle scogliere');

    await tapKey(tester, 'stopPlans');
    await tapKey(tester, 'addPlan');
    await tester.enterText(find.byKey(const Key('newStopName')), 'Uffizi');
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    await tapKey(tester, 'placeSuggestion-0');
    await tester.pumpAndSettle();

    final plans = await (await stops()).plansOf(trip.cliffs);
    expect(plans.last.name, 'Galleria degli Uffizi');
    expect(plans.last.place!.openingHours, startsWith('Tu-Su 08:15-18:30'));
    expect(transport.requests.map((uri) => uri.path), ['/api/', '/lookup']);
  });

  testWidgets('a removed alternative comes back with Restore', (tester) async {
    final trip = await createTrip();
    await openTrip(tester, trip.trip);

    await tapKey(tester, 'plans-${trip.cliffs.value}');
    await tapKey(tester, 'removePlan-b');
    expect(await letters(trip.cliffs), ['a']);
    expect(find.text('Plan B removed'), findsOneWidget);
    expect(find.byKey(Key('plans-${trip.cliffs.value}')), findsNothing);

    await tester.tap(find.text('Restore'));
    await tester.pumpAndSettle();
    expect(await letters(trip.cliffs), ['a', 'b']);
    expect(find.byKey(Key('plans-${trip.cliffs.value}')), findsOneWidget);
  });

  testWidgets('with 4 plans a removed one cannot come back, and says why', (
    tester,
  ) async {
    final trip = await createTrip(alternatives: ['B', 'C', 'D']);
    await openTrip(tester, trip.trip);

    await tapKey(tester, 'plans-${trip.cliffs.value}');
    await tapKey(tester, 'removePlan-d');
    await (await stops()).addPlan(
      tripId: trip.trip,
      slotId: trip.cliffs,
      name: 'Another D',
    );
    await tester.tap(find.text('Restore'));
    await tester.pumpAndSettle();

    expect(
      find.text('There are already 4 plans: this one cannot be restored.'),
      findsOneWidget,
    );
    expect(await letters(trip.cliffs), ['a', 'b', 'c', 'd']);
  });

  testWidgets('a visited stop asks before changing plan', (tester) async {
    final trip = await createTrip();
    final cliffs = (await (await stops()).stopsOfDay(trip.day)).first;
    await (await stops()).setStatus(cliffs.stopId, StopStatus.visited);
    await openTrip(tester, trip.trip);

    await tapKey(tester, 'plans-${trip.cliffs.value}');
    await tapKey(tester, 'plan-b');
    expect(find.text('Change plan?'), findsOneWidget);
    await tapKey(tester, 'cancelPlanChange');
    expect(await inUse(trip.day), 'Gita alle scogliere');

    await tapKey(tester, 'plan-b');
    await tapKey(tester, 'confirmPlanChange');
    expect(await inUse(trip.day), 'Museo in centro');
  });

  testWidgets('with alternatives the details say which plan, and delete all', (
    tester,
  ) async {
    final trip = await createTrip();
    await openTrip(tester, trip.trip);

    await openDetails(tester, 'Gita alle scogliere');
    expect(find.byKey(const Key('stopPlanLetter')), findsOneWidget);
    expect(find.text('Plan A'), findsOneWidget);
    expect(find.text('Delete stop (all plans)'), findsOneWidget);
    await tapKey(tester, 'closeStopDetail');

    await openDetails(tester, 'Cena');
    expect(find.byKey(const Key('stopPlanLetter')), findsNothing);
    expect(find.text('Delete'), findsOneWidget);
  });

  group('next to a route edited by hand, a plan', () {
    const uffizi = Coordinates(lat: 43.76783, lon: 11.25529);
    const duomo = Coordinates(lat: 43.77311, lon: 11.25598);
    const pitti = Coordinates(lat: 43.76510, lon: 11.25000);
    const pisa = Coordinates(lat: 43.72302, lon: 10.39664);

    late FakeRouting routing;
    late EntityId trip;
    late EntityId day;
    late EntityId slot;

    setUp(() => routing = FakeRouting());

    Future<List<DayLeg>> legs() async =>
        LegRepository(await EntityStore.open(database))
            .legsOfDay(day, await (await stops()).stopsOfDay(day));

    /// Opens the plans of the Duomo, between the Uffizi and Palazzo Pitti,
    /// by car: plan B is in Pisa, plan C in the same place. The routes of
    /// the first [edited] legs go through a point of the user, the others
    /// are those of the service.
    Future<void> openPlans(
      WidgetTester tester, {
      int edited = 1,
      Locale locale = const Locale('en'),
      Size size = const Size(390, 844),
      double textScale = 1,
    }) async {
      final trips = TripRepository(await EntityStore.open(database));
      trip = await trips.createTrip(
        const TripDraft(
          type: SegmentType.roadtrip,
          name: 'Toscana',
          dayCount: 1,
          timezone: 'Europe/Rome',
          currency: 'EUR',
          vehicleKind: VehicleKind.car,
        ),
      );
      day = (await trips.days(trip)).first.id;
      final repository = await stops();
      PlaceSnapshot at(String name, Coordinates place) =>
          PlaceSnapshot(name: name, coordinates: place);
      for (final (name, place) in [
        ('Uffizi', uffizi),
        ('Duomo', duomo),
        ('Pitti', pitti),
      ]) {
        final id = await repository.addStop(
          tripId: trip,
          dayId: day,
          name: name,
          place: at(name, place),
        );
        if (name == 'Duomo') slot = id;
      }
      for (final (name, place) in [('Pisa', pisa), ('Battistero', duomo)]) {
        await repository.addPlan(
          tripId: trip,
          slotId: slot,
          name: name,
          place: at(name, place),
        );
      }
      final store = LegRepository(await EntityStore.open(database));
      for (final (index, leg) in (await legs()).indexed) {
        await store.saveEditedRoute(
          tripId: trip,
          dayId: day,
          leg: leg,
          profile: null,
          route: leg.routeOf(
            const RouteCalculation(
              geometry: florenceSienaLine,
              durationMin: 12,
              distanceM: 3000,
            ),
            mode: LegMode.car,
            provider: 'valhalla-fossgis',
            now: DateTime.now(),
            waypoints: [if (index < edited) uffizi],
          ),
        );
      }
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = textScale;
      addTearDown(tester.view.reset);
      await pumpItinerea(
        tester,
        database: database,
        systemLocale: locale,
        overrides: [routingProvider.overrideWithValue(routing)],
      );
      await tapKey(tester, 'trip-${trip.value}');
      final chip = find.byKey(Key('plans-${slot.value}'));
      await tester.scrollUntilVisible(
        chip,
        100,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.ensureVisible(chip);
      await tapKey(tester, 'plans-${slot.value}');
      expect(routing.calls, isEmpty);
    }

    Future<Plan> planInUse() async =>
        (await (await stops()).stopsOfDay(day))[1].plan;

    testWidgets('in another place asks first, and "Cancel" changes nothing', (
      tester,
    ) async {
      await openPlans(tester);

      await tapKey(tester, 'plan-b');
      expect(find.text('Route edited by hand'), findsOneWidget);
      expect(
        find.textContaining(
          'Plan B is in another place: the route you edited by hand does not '
          'reach it. If you keep it, it counts again with plan A.',
        ),
        findsOneWidget,
      );
      await tapKey(tester, 'cancelPlanRoute');

      expect(find.byType(AlertDialog), findsNothing);
      expect(find.byType(PlansSheet), findsOneWidget);
      expect(await planInUse(), Plan.a);
      expect((await legs()).first.route!.editedByUser, isTrue);
      expect(routing.calls, isEmpty);
    });

    testWidgets('changes with "Keep the route", which counts again with the '
        'plan of before', (tester) async {
      await openPlans(tester);
      await tapKey(tester, 'plan-b');
      await tapKey(tester, 'keepPlanRoute');

      expect(find.byType(PlansSheet), findsNothing);
      expect(await planInUse(), Plan.b);
      expect((await legs()).first.route!.editedByUser, isTrue);
      expect(find.text('To be calculated again'), findsOneWidget);
      // Only the leg after it, whose route was the one of the service.
      expect(routing.calls.single.from.lat, pisa.lat);
      routing.answer(80);
      await tester.pumpAndSettle();
      expect(routing.calls, hasLength(1));

      // Nothing more to lose: plan A comes back without a question.
      await tapKey(tester, 'plans-${slot.value}');
      await tapKey(tester, 'plan-a');
      expect(find.byType(AlertDialog), findsNothing);
      expect(await planInUse(), Plan.a);
      expect(find.text('To be calculated again'), findsNothing);
      final leg = (await legs()).first;
      expect(leg.countsRoute(LegMode.car), isTrue);
      expect(leg.route!.waypoints, hasLength(1));
    });

    /// "Recalculate" of the first leg, stopped by the connection.
    Future<void> recalculateOffline(WidgetTester tester) async {
      final container = ProviderScope.containerOf(
        tester.element(find.byType(PlansSheet)),
      );
      container
          .read(dayRoutesProvider((tripId: trip, dayId: day)).notifier)
          .recalculate((await legs()).first, LegMode.car);
      await tester.pumpAndSettle();
      expect(routing.calls, hasLength(1));
      routing.fail(const ServiceFailure(ServiceFailureKind.noConnection));
      await tester.pumpAndSettle();
    }

    testWidgets('"Keep the route" takes away a "Recalculate" that the '
        'connection stopped', (tester) async {
      await openPlans(tester);
      await recalculateOffline(tester);
      await tapKey(tester, 'plan-b');
      await tapKey(tester, 'keepPlanRoute');
      await tapKey(tester, 'dayRoutesRetry');
      // Only the leg after it, whose route was the one of the service.
      expect(routing.calls, hasLength(2));
      expect(routing.calls.last.from.lat, pisa.lat);
      routing.answer(80);
      await tester.pumpAndSettle();

      await tapKey(tester, 'plans-${slot.value}');
      await tapKey(tester, 'plan-a');
      expect(await planInUse(), Plan.a);
      expect((await legs()).first.route!.waypoints, hasLength(1));
      expect(
        routing.calls.where((call) => call.from.lat == uffizi.lat),
        hasLength(1),
        reason: 'only the one the connection stopped',
      );
    });

    testWidgets('"Keep the route" with a plan that could not be changed '
        'leaves that "Recalculate"', (tester) async {
      await openPlans(tester);
      await recalculateOffline(tester);
      await tapKey(tester, 'plan-b');
      await breakDisk(database);
      await tapKey(tester, 'keepPlanRoute');
      await repairDisk(database);
      expect(await planInUse(), Plan.a);
      await tapKey(tester, 'dayRoutesRetry');
      expect(routing.calls, hasLength(2));
      expect(routing.calls.last.to.lat, duomo.lat);
      routing.answer(9);
      await tester.pumpAndSettle();
      expect((await legs()).first.route!.durationMin, 9);
    });

    testWidgets('changes with "Calculate again", and gets the route the '
        'service proposes', (tester) async {
      await openPlans(tester);
      await tapKey(tester, 'plan-b');
      await tapKey(tester, 'recalculatePlanRoute');

      expect(await planInUse(), Plan.b);
      final asked = routing.calls.first;
      expect((asked.from.lat, asked.to.lat), (uffizi.lat, pisa.lat));
      expect(asked.waypoints, isEmpty);
      routing.answer(75, call: 0);
      await tester.pumpAndSettle();
      final route = (await legs()).first.route!;
      expect((route.durationMin, route.editedByUser), (75, false));
      expect(find.text('≈ 1 h 15 min · 6 km'), findsOneWidget);
    });

    testWidgets('"Calculate again" without a connection is not forgotten: '
        '"Try again" does it', (tester) async {
      await openPlans(tester);
      await tapKey(tester, 'plan-b');
      await tapKey(tester, 'recalculatePlanRoute');
      routing.fail(const ServiceFailure(ServiceFailureKind.noConnection));
      await tester.pumpAndSettle();
      expect(routing.calls, hasLength(1));

      await tapKey(tester, 'dayRoutesRetry');
      expect(routing.calls, hasLength(2));
      expect(routing.calls.last.to.lat, pisa.lat);
      expect(routing.calls.last.waypoints, isEmpty);
    });

    testWidgets('asks once about the routes on both sides', (tester) async {
      await openPlans(tester, edited: 2);
      await tapKey(tester, 'plan-b');

      expect(find.textContaining('the 2 routes you edited'), findsOneWidget);
      expect(find.text('Keep the routes'), findsOneWidget);
      await tapKey(tester, 'recalculatePlanRoute');
      expect([for (final leg in await legs()) leg.route], [null, null]);
    });

    testWidgets('in the same place asks nothing, and the route still counts', (
      tester,
    ) async {
      await openPlans(tester);
      await tapKey(tester, 'plan-c');

      expect(find.byType(AlertDialog), findsNothing);
      expect(await planInUse(), Plan.c);
      expect((await legs()).first.countsRoute(LegMode.car), isTrue);
      expect(routing.calls, isEmpty);
    });

    testWidgets('asks nothing about a route of the service', (tester) async {
      await openPlans(tester, edited: 0);
      await tapKey(tester, 'plan-b');

      expect(find.byType(AlertDialog), findsNothing);
      expect(await planInUse(), Plan.b);
    });

    testWidgets('in Italian, on a small phone with large text, the question '
        'can be read whole', (tester) async {
      await openPlans(
        tester,
        locale: const Locale('it'),
        size: const Size(320, 568),
        textScale: 2,
      );
      await tester.ensureVisible(find.byKey(const Key('plan-b')));
      await tapKey(tester, 'plan-b');

      expect(find.text('Percorso modificato a mano'), findsOneWidget);
      final screen = Offset.zero & const Size(320, 568);
      for (final key in [
        'cancelPlanRoute',
        'keepPlanRoute',
        'recalculatePlanRoute',
      ]) {
        final button = tester.getRect(find.byKey(Key(key)));
        expect(screen.expandToInclude(button), screen, reason: key);
      }
      // The end of the text scrolls into view.
      await tester.dragFrom(const Offset(160, 100), const Offset(0, -3000));
      await tester.pumpAndSettle();
      final body = tester.getRect(
        find.textContaining('Il piano B è in un altro luogo'),
      );
      expect(
        body.bottom,
        lessThanOrEqualTo(
          tester.getRect(find.byKey(const Key('cancelPlanRoute'))).top,
        ),
      );
      expect(tester.takeException(), isNull);
    });
  });
}
