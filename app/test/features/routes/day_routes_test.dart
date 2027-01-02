// SPDX-License-Identifier: GPL-3.0-or-later

// The routes of the open day (F1.5): which legs are calculated, one request
// at a time, one try each, and when the calculation stops and starts again.
// The routing service is a fake that answers when the test says so.

import 'package:drift/native.dart';
import 'package:flutter/widgets.dart' show AppLifecycleState;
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
import 'package:itinerea/core/net/http_transport.dart';
import 'package:itinerea/core/providers/providers.dart';
import 'package:itinerea/core/providers/service_providers.dart';
import 'package:itinerea/features/day/leg_repository.dart';
import 'package:itinerea/features/day/stop_repository.dart';
import 'package:itinerea/features/routes/day_routes.dart';
import 'package:itinerea/features/trips/trip_plan.dart';
import 'package:itinerea/features/trips/trip_providers.dart';
import 'package:itinerea/features/trips/trip_repository.dart';

import '../../support/fake_routing.dart';

const _uffizi = Coordinates(lat: 43.76783, lon: 11.25529);
const _duomo = Coordinates(lat: 43.77311, lon: 11.25598);
const _pitti = Coordinates(lat: 43.76510, lon: 11.25000);
const _bargello = Coordinates(lat: 43.77042, lon: 11.25794);
const _pisa = Coordinates(lat: 43.72284, lon: 10.39659);

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  late DataDatabase database;
  late FakeRouting routing;
  late ProviderContainer container;
  late EntityId trip;
  late EntityId day;

  setUp(() {
    database = DataDatabase(NativeDatabase.memory());
    routing = FakeRouting();
    container = ProviderContainer(
      overrides: [
        dataDatabaseProvider.overrideWith((ref) => database),
        routingProvider.overrideWithValue(routing),
      ],
    );
    binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
  });

  tearDown(() async {
    container.dispose();
    await database.close();
  });

  Future<StopRepository> stops() async =>
      StopRepository(await EntityStore.open(database));

  Future<LegRepository> legs() async =>
      LegRepository(await EntityStore.open(database));

  /// An itinerary of one day with a stop in each place of [places]; null
  /// for a stop without a place.
  Future<void> createDay(List<Coordinates?> places) async {
    final trips = TripRepository(await EntityStore.open(database));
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
    final repository = await stops();
    for (final (index, place) in places.indexed) {
      await repository.addStop(
        tripId: trip,
        dayId: day,
        name: 'Stop $index',
        place: place == null
            ? null
            : PlaceSnapshot(name: 'Stop $index', coordinates: place),
      );
    }
  }

  Future<List<DayLeg>> storedLegs() async =>
      (await legs()).legsOfDay(day, await (await stops()).stopsOfDay(day));

  /// Opens the day, as the day screen does, and lets it start.
  Future<ProviderSubscription<DayRoutesState>> open() async {
    final subscription = container.listen(
      dayRoutesProvider((tripId: trip, dayId: day)),
      (_, _) {},
    );
    await pumpEventQueue();
    return subscription;
  }

  DayRoutes routes() =>
      container.read(dayRoutesProvider((tripId: trip, dayId: day)).notifier);

  DayRoutesState state() =>
      container.read(dayRoutesProvider((tripId: trip, dayId: day)));

  /// The status of the leg at [index], travelled on foot.
  Future<LegRouteStatus?> statusOf(int index) async =>
      state().statuses[(await storedLegs())[index].routeRequest(LegMode.walk)];

  /// What changed in the day reaches the calculation, as on screen.
  Future<void> reread() async {
    container.invalidate(dayLegsProvider(day));
    await pumpEventQueue();
  }

  Future<void> goToBackground() async {
    binding
      ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
      ..handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    await pumpEventQueue();
  }

  Future<void> comeBack() async {
    binding
      ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
      ..handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await pumpEventQueue();
  }

  test('calculates the legs one at a time, and saves their routes', () async {
    await createDay([_uffizi, _duomo, _pitti]);
    await open();

    expect(routing.calls, hasLength(1));
    expect(routing.calls.single.from.lat, _uffizi.lat);
    expect(routing.calls.single.mode, LegMode.walk);
    expect(await statusOf(0), LegRouteStatus.calculating);
    expect(await statusOf(1), LegRouteStatus.calculating, reason: 'next');

    routing.answer(12);
    await pumpEventQueue();
    expect(routing.calls, hasLength(2));
    expect(routing.calls.last.from.lat, _duomo.lat);
    expect((await storedLegs()).first.route?.durationMin, 12);
    expect((await storedLegs()).first.route?.provider, 'valhalla-fossgis');

    routing.answer(15);
    await pumpEventQueue();
    expect((await storedLegs()).last.countedMinutes(LegMode.walk), 15);
    expect(state().statuses, isEmpty);
    expect(routing.calls, hasLength(2));
  });

  group('with alternatives (F1.6)', () {
    /// A route on foot for [leg] through a point of the user.
    Route edited(DayLeg leg, int minutes) => leg.routeOf(
      RouteCalculation(geometry: '', durationMin: minutes, distanceM: 900),
      mode: LegMode.walk,
      provider: 'valhalla-fossgis',
      now: DateTime.utc(2026, 12, 22),
      waypoints: const [_bargello],
    );

    /// Adds plan B to the first leg, by [mode]; with [minutes] on foot, by a
    /// route edited by hand.
    Future<void> addPlan(LegMode mode, {int? minutes}) async {
      final leg = (await storedLegs()).first;
      await (await legs()).addPlan(
        tripId: trip,
        dayId: day,
        leg: leg,
        mode: mode,
        route: minutes == null ? null : edited(leg, minutes),
      );
    }

    /// Puts the other plan of the first leg in use, as its sheet does.
    Future<void> change() async {
      final other = (await storedLegs()).first.alternatives.single;
      await (await legs()).setActivePlan(other.legId!);
      await reread();
    }

    test('only the plan in use is calculated; another one once it is in '
        'use', () async {
      await createDay([_uffizi, _duomo]);
      await addPlan(LegMode.bike);
      await open();

      expect(routing.calls.map((call) => call.mode), [LegMode.walk]);
      routing.answer(12);
      await pumpEventQueue();
      expect(routing.calls, hasLength(1));

      await change();
      expect(routing.calls.map((call) => call.mode), [
        LegMode.walk,
        LegMode.bike,
      ]);
      routing.answer(4);
      await pumpEventQueue();
      final leg = (await storedLegs()).first;
      expect((leg.plan, leg.route?.durationMin), (Plan.b, 4));
      expect(leg.alternatives.single.route?.durationMin, 12);

      // Both have their route: nothing more to ask.
      await change();
      expect(routing.calls, hasLength(2));
      expect(state().statuses, isEmpty);
    });

    test('an answer that comes after the change goes to the plan it was '
        'asked for', () async {
      await createDay([_uffizi, _duomo]);
      await addPlan(LegMode.walk, minutes: 40);
      await open();
      expect(routing.calls, hasLength(1));

      await change();
      routing.answer(12);
      await pumpEventQueue();

      final leg = (await storedLegs()).first;
      expect((leg.plan, leg.route?.durationMin), (Plan.b, 40));
      expect(leg.route?.editedByUser, isTrue);
      expect(leg.alternatives.single.route?.durationMin, 12);
    });

    test('"Recalculate" waits for the plan it was asked for', () async {
      await createDay([_uffizi, _duomo, _pitti]);
      await addPlan(LegMode.walk, minutes: 40);
      final first = (await storedLegs()).first;
      await (await legs()).saveRoute(
        tripId: trip,
        dayId: day,
        leg: first,
        route: edited(first, 30),
      );
      await open();
      expect(routing.calls, hasLength(1), reason: 'the second leg');

      routes().recalculate((await storedLegs()).first, LegMode.walk);
      await change();
      routing.answer(15);
      await pumpEventQueue();
      expect(routing.calls, hasLength(1));
      expect((await storedLegs()).first.route?.durationMin, 40);

      await change();
      expect(routing.calls, hasLength(2));
      routing.answer(12);
      await pumpEventQueue();
      final leg = (await storedLegs()).first;
      expect((leg.plan, leg.route?.durationMin), (Plan.a, 12));
      expect(leg.alternatives.single.route?.durationMin, 40);
    });

    // A bug: a route saved in a plan took the requests of all of them away.
    for (final stopped in [true, false]) {
      test('"Recalculate" of a plan, ${stopped ? 'stopped' : 'under way'}, '
          'does not end with a route the user saves in another', () async {
        await createDay([_uffizi, _duomo]);
        await addPlan(LegMode.walk, minutes: 40);
        final first = (await storedLegs()).single;
        await (await legs()).saveRoute(
          tripId: trip,
          dayId: day,
          leg: first,
          route: edited(first, 30),
        );
        await open();
        routes().recalculate((await storedLegs()).single, LegMode.walk);
        await pumpEventQueue();
        const failure = ServiceFailure(ServiceFailureKind.noConnection);
        if (stopped) routing.fail(failure);
        await change();

        final other = (await storedLegs()).single;
        expect(other.plan, Plan.b);
        routes().leaveToUser(other);
        await (await legs()).saveEditedRoute(
          tripId: trip,
          dayId: day,
          leg: other,
          profile: null,
          route: edited(other, 50),
        );
        await reread();
        if (!stopped) routing.fail(failure);
        await pumpEventQueue();
        expect(routing.calls, hasLength(1));

        await change();
        expect(routing.calls, hasLength(1));
        routes().retry();
        await pumpEventQueue();
        expect(routing.calls, hasLength(2));
        routing.answer(12);
        await pumpEventQueue();
        final leg = (await storedLegs()).single;
        expect((leg.plan, leg.route?.durationMin), (Plan.a, 12));
        expect(leg.alternatives.single.route?.durationMin, 50);
      });
    }

    test('an error that comes after a route is saved in another plan is seen '
        'in its own', () async {
      await createDay([_uffizi, _duomo]);
      await addPlan(LegMode.walk, minutes: 40);
      final first = (await storedLegs()).single;
      await (await legs()).saveRoute(
        tripId: trip,
        dayId: day,
        leg: first,
        route: edited(first, 30),
      );
      await open();
      routes().recalculate((await storedLegs()).single, LegMode.walk);
      await pumpEventQueue();
      await change();
      routes().leaveToUser((await storedLegs()).single);
      const failure = RouteFailure(RouteFailureKind.noRoute);
      routing.fail(failure);
      await pumpEventQueue();
      expect(state().statuses, isEmpty);

      await change();
      expect(routing.calls, hasLength(2));
      routing.fail(failure);
      await pumpEventQueue();
      expect(await statusOf(0), LegRouteStatus.noRoute);
      expect(routing.calls, hasLength(2));
    });
  });

  group('"Recalculate" of a route edited by hand, while it waits,', () {
    /// A leg on foot with a route of 40 minutes, asked for again.
    Future<void> recalculate() async {
      await createDay([_uffizi, _duomo]);
      final leg = (await storedLegs()).single;
      await (await legs()).saveRoute(
        tripId: trip,
        dayId: day,
        leg: leg,
        route: leg.routeOf(
          const RouteCalculation(geometry: '', durationMin: 40, distanceM: 900),
          mode: LegMode.walk,
          provider: 'valhalla-fossgis',
          now: DateTime.now(),
          waypoints: const [_pitti],
        ),
      );
      await open();
      routes().recalculate((await storedLegs()).single, LegMode.walk);
      await pumpEventQueue();
      expect(routing.calls, hasLength(1));
    }

    Future<void> chooseBike() async {
      await (await legs()).setMode(
        tripId: trip,
        dayId: day,
        leg: (await storedLegs()).single,
        mode: LegMode.bike,
      );
      await reread();
    }

    const stop = ServiceFailure(ServiceFailureKind.noConnection);

    // A bug: it was forgotten, and "Retry" asked for nothing.
    test('follows the means chosen meanwhile', () async {
      await recalculate();
      routing.fail(stop);
      await pumpEventQueue();
      await chooseBike();
      expect(routing.calls, hasLength(1));

      routes().retry();
      await pumpEventQueue();
      expect(routing.calls.last.mode, LegMode.bike);
      routing.answer(5);
      await pumpEventQueue();
      expect((await storedLegs()).single.route?.durationMin, 5);
    });

    test('follows the preferences chosen meanwhile', () async {
      await recalculate();
      routing.fail(stop);
      await pumpEventQueue();
      await (await legs()).setMode(
        tripId: trip,
        dayId: day,
        leg: (await storedLegs()).single,
        mode: LegMode.car,
      );
      await (await legs()).setRouteProfile(
        tripId: trip,
        dayId: day,
        leg: (await storedLegs()).single,
        profile: const RouteProfile(avoidHighways: true),
      );
      await reread();

      routes().retry();
      await pumpEventQueue();
      expect(routing.calls.last.profile.avoidHighways, isTrue);
      routing.answer(6);
      await pumpEventQueue();
      expect((await storedLegs()).single.route?.durationMin, 6);
    });

    test('follows the means chosen before its answer', () async {
      await recalculate();
      await chooseBike();
      routing.answer(12);
      await pumpEventQueue();
      expect((await storedLegs()).single.route?.durationMin, 40);

      expect(routing.calls.last.mode, LegMode.bike);
      routing.answer(5);
      await pumpEventQueue();
      expect((await storedLegs()).single.route?.durationMin, 5);
      expect(routing.calls, hasLength(2));
    });

    // A bug: the error of the old means, seen nowhere, took it away.
    test('follows the means chosen before an error of the old one', () async {
      await recalculate();
      await chooseBike();
      routing.fail(const RouteFailure(RouteFailureKind.noRoute));
      await pumpEventQueue();
      expect(routing.calls, hasLength(2));
      expect(routing.calls.last.mode, LegMode.bike);
      routing.answer(5);
      await pumpEventQueue();
      expect((await storedLegs()).single.route?.durationMin, 5);
    });

    test('follows a stop put in another place meanwhile', () async {
      await recalculate();
      routing.fail(stop);
      await pumpEventQueue();
      final repository = await stops();
      final to = (await repository.stopsOfDay(day)).last;
      final plan = await repository.addPlan(
        tripId: trip,
        slotId: to.slotId,
        name: 'Bargello',
        place: const PlaceSnapshot(name: 'Bargello', coordinates: _bargello),
      );
      await repository.setActivePlan(to.slotId, plan);
      container.invalidate(dayStopsProvider(day));
      await reread();

      routes().retry();
      await pumpEventQueue();
      expect(routing.calls.last.to.lat, _bargello.lat);
      routing.answer(7);
      await pumpEventQueue();
      expect((await storedLegs()).single.route?.durationMin, 7);
    });

    for (final reading in [false, true]) {
      test('ends with an error of its own, shown on the leg'
          '${reading ? ', also while the day is being read' : ''}', () async {
        await recalculate();
        if (reading) container.invalidate(dayLegsProvider(day));
        routing.fail(const RouteFailure(RouteFailureKind.noRoute));
        await pumpEventQueue();
        expect(await statusOf(0), LegRouteStatus.noRoute);

        await chooseBike();
        routes().retry();
        await pumpEventQueue();
        expect(routing.calls, hasLength(1));
        expect((await storedLegs()).single.route?.durationMin, 40);
      });
    }

    test('is not over with an error that comes in another plan', () async {
      await recalculate();
      final leg = (await storedLegs()).single;
      await (await legs()).addPlan(
        tripId: trip,
        dayId: day,
        leg: leg,
        mode: LegMode.train,
      );
      final other = (await storedLegs()).single.alternatives.single;
      await (await legs()).setActivePlan(other.legId!);
      await reread();
      routing.fail(const RouteFailure(RouteFailureKind.noRoute));
      await pumpEventQueue();

      await (await legs()).setActivePlan(leg.legId!);
      await chooseBike();
      expect(routing.calls.last.mode, LegMode.bike);
      routing.answer(5);
      await pumpEventQueue();
      expect((await storedLegs()).single.route?.durationMin, 5);
    });
  });

  test('asks only for the legs with a route to calculate', () async {
    await createDay([
      _uffizi, _duomo, // a route that fits
      null, // a stop without a place
      _pitti, _pisa, // too far apart to be a walk: to be chosen
      _bargello, _uffizi, // by train
      _pitti, // a route edited by hand, for another means
      _duomo, // a route for another means: to calculate again
    ]);
    final repository = await legs();
    var all = await storedLegs();
    await repository.saveRoute(
      tripId: trip,
      dayId: day,
      leg: all[0],
      route: all[0].routeOf(
        const RouteCalculation(geometry: '', durationMin: 9, distanceM: 700),
        mode: LegMode.walk,
        provider: 'valhalla-fossgis',
        now: DateTime.utc(2026, 12, 17),
      ),
    );
    await repository.setMode(
      tripId: trip,
      dayId: day,
      leg: all[5],
      mode: LegMode.train,
    );
    for (final (index, edited) in [(6, true), (7, false)]) {
      final car = all[index].routeOf(
        const RouteCalculation(geometry: '', durationMin: 4, distanceM: 900),
        mode: LegMode.car,
        provider: 'valhalla-fossgis',
        now: DateTime.utc(2026, 12, 17),
      );
      await repository.saveRoute(
        tripId: trip,
        dayId: day,
        leg: all[index],
        route: Route.fromJson({...car.toJson(), 'editedByUser': edited}),
      );
    }
    all = await storedLegs();

    await open();

    expect(routing.calls, hasLength(1));
    expect(routing.calls.single.from.lat, _pitti.lat);
    expect(routing.calls.single.mode, LegMode.walk);
    expect(state().statuses.keys, [all[7].routeRequest(LegMode.walk)]);
  });

  test('a means changed while the day is open is calculated for it', () async {
    await createDay([_uffizi, _duomo]);
    await open();
    routing.answer(12);
    await pumpEventQueue();

    await (await legs()).setMode(
      tripId: trip,
      dayId: day,
      leg: (await storedLegs()).single,
      mode: LegMode.bike,
    );
    await reread();

    expect(routing.calls, hasLength(2));
    expect(routing.calls.last.mode, LegMode.bike);
    routing.answer(5);
    await pumpEventQueue();
    expect((await storedLegs()).single.countedMinutes(LegMode.bike), 5);
  });

  // A bug: the route on foot had been calculated once, so it was not
  // calculated again when the leg went back on foot.
  test('a means changed and changed back is calculated again', () async {
    await createDay([_uffizi, _duomo]);
    await open();
    routing.answer(12);
    await pumpEventQueue();

    Future<void> travel(LegMode mode) async {
      await (await legs()).setMode(
        tripId: trip,
        dayId: day,
        leg: (await storedLegs()).single,
        mode: mode,
      );
      await reread();
    }

    await travel(LegMode.bike);
    routing.answer(5);
    await pumpEventQueue();
    await travel(LegMode.walk);

    expect(routing.calls.map((call) => call.mode), [
      LegMode.walk,
      LegMode.bike,
      LegMode.walk,
    ]);
    routing.answer(12);
    await pumpEventQueue();
    expect((await storedLegs()).single.countedMinutes(LegMode.walk), 12);
  });

  test('new preferences are calculated at once, and so are the old ones '
      'again', () async {
    await createDay([_uffizi, _duomo]);
    final repository = await legs();
    await repository.setMode(
      tripId: trip,
      dayId: day,
      leg: (await storedLegs()).single,
      mode: LegMode.car,
    );
    await open();
    routing.answer(6);
    await pumpEventQueue();

    Future<void> prefer(RouteProfile? profile) async {
      await repository.setRouteProfile(
        tripId: trip,
        dayId: day,
        leg: (await storedLegs()).single,
        profile: profile,
      );
      await reread();
    }

    await prefer(const RouteProfile(avoidHighways: true));
    expect(routing.calls.last.profile.avoidHighways, isTrue);
    // Until the new route comes, the old one counts, to recalculate.
    final leg = (await storedLegs()).single;
    expect(leg.routeFit(LegMode.car), RouteFit.otherPreferences);
    expect(leg.countedMinutes(LegMode.car), 6);
    routing.answer(9);
    await pumpEventQueue();
    expect((await storedLegs()).single.countedMinutes(LegMode.car), 9);

    await prefer(null);
    expect(routing.calls, hasLength(3));
    expect(routing.calls.last.profile, const RouteProfile());
    routing.answer(6);
    await pumpEventQueue();
    final back = (await storedLegs()).single;
    expect(back.routeFit(LegMode.car), RouteFit.fits);
    expect(back.countedMinutes(LegMode.car), 6);
  });

  group('without a route found', () {
    for (final (kind, status) in [
      (RouteFailureKind.tooLong, LegRouteStatus.tooLong),
      (RouteFailureKind.unconnected, LegRouteStatus.unconnected),
      (RouteFailureKind.noRoadNearby, LegRouteStatus.noRoadNearby),
      (RouteFailureKind.noRoute, LegRouteStatus.noRoute),
    ]) {
      test('(${kind.name}) says why, and goes on with the next leg', () async {
        await createDay([_uffizi, _duomo, _pitti]);
        await open();

        routing.fail(RouteFailure(kind));
        await pumpEventQueue();

        expect(await statusOf(0), status);
        expect(routing.calls, hasLength(2));
      });
    }

    test('an error of the service leaves the duration by hand, and goes on '
        'with the next leg', () async {
      await createDay([_uffizi, _duomo, _pitti]);
      await open();

      routing.fail(const ServiceFailure(ServiceFailureKind.badResponse));
      await pumpEventQueue();

      expect(await statusOf(0), LegRouteStatus.failed);
      expect(state().stoppedBy, isNull);
      expect(routing.calls, hasLength(2));
    });

    test('the leg is tried once while the day is open; "Retry" tries it '
        'again at once', () async {
      await createDay([_uffizi, _duomo, _pitti]);
      await open();
      routing.fail(const RouteFailure(RouteFailureKind.noRoute));
      await pumpEventQueue();
      routing.answer(15);
      await pumpEventQueue();

      await reread();
      expect(routing.calls, hasLength(2));

      routes().recalculate((await storedLegs()).first, LegMode.walk);
      await pumpEventQueue();
      expect(routing.calls, hasLength(3));
      expect(routing.calls.last.from.lat, _uffizi.lat);
      expect(await statusOf(0), LegRouteStatus.calculating);
    });
  });

  for (final kind in [
    ServiceFailureKind.noConnection,
    ServiceFailureKind.busy,
  ]) {
    test('${kind.name} stops the calculation at the first request, until '
        '"Retry"', () async {
      await createDay([_uffizi, _duomo, _pitti]);
      await open();

      routing.fail(ServiceFailure(kind));
      await pumpEventQueue();
      expect(state().stoppedBy, kind);
      expect(state().statuses, isEmpty, reason: 'both wait for "Retry"');
      await reread();
      expect(routing.calls, hasLength(1));

      routes().retry();
      await pumpEventQueue();
      expect(state().stoppedBy, isNull);
      expect(routing.calls, hasLength(2));
      expect(routing.calls.last.from.lat, _uffizi.lat);
    });

    test('stopped by ${kind.name}, the legs that wait for a route say why, '
        'and no other', () async {
      await createDay([_uffizi, _duomo, _pitti, _bargello]);
      final [first, _, last] = await storedLegs();
      for (final (leg, mode, waypoints) in [
        (first, LegMode.walk, const <Coordinates>[]),
        // Edited by hand for another means: only the user replaces it.
        (last, LegMode.bike, const [_pisa]),
      ]) {
        await (await legs()).saveRoute(
          tripId: trip,
          dayId: day,
          leg: leg,
          route: leg.routeOf(
            const RouteCalculation(
              geometry: '',
              durationMin: 40,
              distanceM: 900,
            ),
            mode: mode,
            provider: 'valhalla-fossgis',
            now: DateTime.now(),
            waypoints: waypoints,
          ),
        );
      }
      await open();
      Future<List<ServiceFailureKind?>> waiting() async => [
        for (final leg in await storedLegs())
          routes().waitsFor(leg, LegMode.walk),
      ];
      expect(await waiting(), [null, null, null], reason: 'not stopped');

      routing.fail(ServiceFailure(kind));
      await pumpEventQueue();
      expect(await waiting(), [null, kind, null]);
      // Nothing is calculated for a train, or for a means to be chosen.
      for (final mode in [LegMode.train, null]) {
        expect(routes().waitsFor((await storedLegs())[1], mode), isNull);
      }

      routes().recalculate((await storedLegs()).last, LegMode.walk);
      await pumpEventQueue();
      routing.fail(ServiceFailure(kind));
      await pumpEventQueue();
      expect(await waiting(), [null, kind, kind], reason: 'asked by the user');

      routes().retry();
      await pumpEventQueue();
      expect(await waiting(), [null, null, null]);
    });
  }

  /// What starts the calculation again once it has stopped.
  final restarts = {
    '"Retry"': () async {
      routes().retry();
      await pumpEventQueue();
    },
    'back in the foreground': () async {
      await goToBackground();
      await comeBack();
    },
  };

  // A bug: the request was forgotten, and the route left as it was.
  for (final kind in [
    ServiceFailureKind.noConnection,
    ServiceFailureKind.busy,
  ]) {
    for (final MapEntry(key: how, value: restart) in restarts.entries) {
      for (final (what, edited, days) in [
        ('edited by hand', true, 1),
        ('of over 180 days ago', false, 200),
      ]) {
        test('"Recalculate" stopped by ${kind.name} is asked again, $how: a '
            'route $what', () async {
          await createDay([_uffizi, _duomo]);
          final leg = (await storedLegs()).single;
          await (await legs()).saveRoute(
            tripId: trip,
            dayId: day,
            leg: leg,
            route: leg.routeOf(
              const RouteCalculation(
                geometry: '',
                durationMin: 40,
                distanceM: 900,
              ),
              mode: LegMode.walk,
              provider: 'valhalla-fossgis',
              now: DateTime.now().subtract(Duration(days: days)),
              waypoints: [if (edited) _pitti],
            ),
          );
          await open();
          routing.calls.clear();

          routes().recalculate((await storedLegs()).single, LegMode.walk);
          await pumpEventQueue();
          // Stopped twice: it is not forgotten the second time either.
          for (final asked in [1, 2]) {
            expect(routing.calls, hasLength(asked));
            routing.fail(ServiceFailure(kind));
            await pumpEventQueue();
            expect(state().stoppedBy, kind);
            final waiting = (await storedLegs()).single;
            expect(waiting.route?.durationMin, 40);
            // Shown by the details of the leg: reading it forgets nothing.
            expect(routes().waitsFor(waiting, LegMode.walk), kind);
            await restart();
          }
          expect(routing.calls, hasLength(3));
          expect(state().stoppedBy, isNull);
          expect(await statusOf(0), LegRouteStatus.calculating);
          routing.answer(11);
          await pumpEventQueue();
          final route = (await storedLegs()).single.route;
          expect(route?.durationMin, 11);
          expect(route?.editedByUser, isFalse);

          // Answered: nothing is left to ask.
          await reread();
          await restart();
          expect(routing.calls, hasLength(3));
        });
      }
    }
  }

  test('a route edited by hand is replaced only when the user asks', () async {
    await createDay([_uffizi, _duomo]);
    final leg = (await storedLegs()).single;
    final edited = leg.routeOf(
      const RouteCalculation(geometry: '', durationMin: 40, distanceM: 900),
      mode: LegMode.walk,
      provider: 'valhalla-fossgis',
      now: DateTime.utc(2026, 1, 2),
    );
    await (await legs()).saveRoute(
      tripId: trip,
      dayId: day,
      leg: leg,
      route: Route.fromJson({...edited.toJson(), 'editedByUser': true}),
    );
    await open();
    expect(routing.calls, isEmpty);

    routes().recalculate((await storedLegs()).single, LegMode.walk);
    await pumpEventQueue();
    routing.answer(11);
    await pumpEventQueue();

    final route = (await storedLegs()).single.route;
    expect(route?.durationMin, 11);
    expect(route?.editedByUser, isFalse);
  });

  group('a route the user is saving (S07)', () {
    /// Saves for the only leg a route of 40 minutes edited by hand.
    Future<void> saveEdited() async {
      final leg = (await storedLegs()).single;
      routes().leaveToUser(leg);
      await (await legs()).saveEditedRoute(
        tripId: trip,
        dayId: day,
        leg: leg,
        profile: null,
        route: leg.routeOf(
          const RouteCalculation(geometry: '', durationMin: 40, distanceM: 900),
          mode: LegMode.walk,
          provider: 'valhalla-fossgis',
          now: DateTime.utc(2026, 12, 22),
          waypoints: const [_pitti],
        ),
      );
      await reread();
    }

    test('is not replaced by the answer to an earlier "Recalculate"', () async {
      await createDay([_uffizi, _duomo]);
      await open();
      routing.answer(12);
      await pumpEventQueue();
      routes().recalculate((await storedLegs()).single, LegMode.walk);
      await pumpEventQueue();
      expect(routing.calls, hasLength(2));

      await saveEdited();
      routing.answer(11);
      await pumpEventQueue();

      final route = (await storedLegs()).single.route;
      expect(route?.durationMin, 40);
      expect(route?.editedByUser, isTrue);
      expect(routing.calls, hasLength(2));
    });

    for (final MapEntry(key: how, value: restart) in restarts.entries) {
      for (final saved in ['before', 'after']) {
        test('is not replaced by a "Recalculate" that the connection stopped, '
            '$how: saved $saved it did', () async {
          await createDay([_uffizi, _duomo]);
          await open();
          routing.answer(12);
          await pumpEventQueue();
          routes().recalculate((await storedLegs()).single, LegMode.walk);
          await pumpEventQueue();

          if (saved == 'before') await saveEdited();
          routing.fail(const ServiceFailure(ServiceFailureKind.noConnection));
          await pumpEventQueue();
          if (saved == 'after') await saveEdited();
          await restart();

          expect(routing.calls, hasLength(2));
          expect(await statusOf(0), isNull);
          final route = (await storedLegs()).single.route;
          expect(route?.durationMin, 40);
          expect(route?.editedByUser, isTrue);
        });
      }
    }

    test('is not replaced by a calculation the connection stopped, that nobody '
        'asked for, wherever it was saved', () async {
      await createDay([_uffizi, _duomo]);
      // Saved already, as a leg whose means was chosen.
      await (await legs()).setMode(
        tripId: trip,
        dayId: day,
        leg: (await storedLegs()).single,
        mode: LegMode.walk,
      );
      await open();
      routing.fail(const ServiceFailure(ServiceFailureKind.noConnection));
      await pumpEventQueue();
      final leg = (await storedLegs()).single;
      await (await legs()).saveRoute(
        tripId: trip,
        dayId: day,
        leg: leg,
        route: leg.routeOf(
          const RouteCalculation(geometry: '', durationMin: 40, distanceM: 900),
          mode: LegMode.walk,
          provider: 'valhalla-fossgis',
          now: DateTime.now(),
          waypoints: const [_pitti],
        ),
      );
      await reread();

      routes().retry();
      await pumpEventQueue();
      expect(routing.calls, hasLength(1));
      expect((await storedLegs()).single.route?.durationMin, 40);
    });

    test('in a new plan is not replaced by a "Recalculate" asked for a plan '
        'that is gone, though it takes its letter', () async {
      await createDay([_uffizi, _duomo]);
      await open();
      routing.answer(12);
      await pumpEventQueue();
      routes().recalculate((await storedLegs()).single, LegMode.walk);
      await pumpEventQueue();
      routing.fail(const ServiceFailure(ServiceFailureKind.noConnection));
      await pumpEventQueue();

      final repository = await legs();
      Future<DayLeg> inUse() async => (await storedLegs()).single;
      Future<void> addPlan(LegMode mode, {Route? route}) async =>
          repository.addPlan(
            tripId: trip,
            dayId: day,
            leg: await inUse(),
            mode: mode,
            route: route,
          );
      Future<void> use(Plan plan) async => repository.setActivePlan(
        (await inUse()).alternatives
            .singleWhere((one) => one.plan == plan)
            .legId!,
      );
      final gone = await inUse();
      await addPlan(LegMode.car);
      await use(Plan.b);
      await repository.deletePlan(gone.legId!);
      await addPlan(
        LegMode.walk,
        route: gone.routeOf(
          const RouteCalculation(geometry: '', durationMin: 40, distanceM: 900),
          mode: LegMode.walk,
          provider: 'valhalla-fossgis',
          now: DateTime.now(),
          waypoints: const [_pitti],
        ),
      );
      await use(Plan.a);
      await reread();
      final asked = routing.calls.length;

      routes().retry();
      await pumpEventQueue();
      expect(routing.calls, hasLength(asked));
      expect((await inUse()).plan, Plan.a);
      expect((await inUse()).route?.durationMin, 40);
    });

    test('takes away an earlier failure, also one still to come', () async {
      await createDay([_uffizi, _duomo]);
      await open();
      routing.fail(const RouteFailure(RouteFailureKind.noRoute));
      await pumpEventQueue();
      expect(await statusOf(0), LegRouteStatus.noRoute);

      await saveEdited();
      expect(await statusOf(0), isNull);

      routes().recalculate((await storedLegs()).single, LegMode.walk);
      await pumpEventQueue();
      await saveEdited();
      routing.fail(const RouteFailure(RouteFailureKind.noRoute));
      await pumpEventQueue();
      expect(await statusOf(0), isNull);
      expect((await storedLegs()).single.route?.durationMin, 40);
    });
  });

  test('closing the day stops the calculation: the answer under way is not '
      'saved', () async {
    await createDay([_uffizi, _duomo, _pitti]);
    final day = await open();

    day.close();
    await pumpEventQueue();
    routing.answer(12);
    await pumpEventQueue();

    expect(routing.calls, hasLength(1));
    expect((await storedLegs()).first.route, isNull);
  });

  group('in the background', () {
    test('no request starts; the one under way ends and is saved; back in '
        'the foreground the calculation goes on', () async {
      await createDay([_uffizi, _duomo, _pitti]);
      await open();

      await goToBackground();
      routing.answer(12);
      await pumpEventQueue();
      expect((await storedLegs()).first.route?.durationMin, 12);
      await reread();
      expect(routing.calls, hasLength(1));
      expect(await statusOf(1), isNull, reason: 'it waits');

      await comeBack();
      expect(routing.calls, hasLength(2));
      expect(routing.calls.last.from.lat, _duomo.lat);
    });

    test('back in the foreground, the legs stopped by the connection are '
        'tried again, those without a route are not', () async {
      await createDay([_uffizi, _duomo, _pitti]);
      await open();
      routing.fail(const RouteFailure(RouteFailureKind.unconnected));
      await pumpEventQueue();
      routing.fail(const ServiceFailure(ServiceFailureKind.noConnection));
      await pumpEventQueue();

      await goToBackground();
      await comeBack();

      expect(routing.calls, hasLength(3));
      expect(routing.calls.last.from.lat, _duomo.lat);
      expect(await statusOf(0), LegRouteStatus.unconnected);
      expect(state().stoppedBy, isNull);
    });
  });
}
