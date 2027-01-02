// SPDX-License-Identifier: GPL-3.0-or-later

// Calculated routes on screen (F1.5, T4): the row of a leg, its details
// (S05), where the editing of the route opens from, the note of a day that
// could not calculate them, and the legend of "≈". The whole app on a database in memory, with a routing service that
// answers when the test says so.

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:itinerea/core/database/data_database.dart';
import 'package:itinerea/core/database/entity_store.dart';
import 'package:itinerea/core/models/ids.dart';
import 'package:itinerea/core/models/place.dart';
import 'package:itinerea/core/models/route.dart' as model show Route;
import 'package:itinerea/core/models/route.dart' hide Route;
import 'package:itinerea/core/models/stop.dart';
import 'package:itinerea/core/models/trip.dart';
import 'package:itinerea/core/net/http_transport.dart';
import 'package:itinerea/core/providers/providers.dart';
import 'package:itinerea/core/providers/service_providers.dart';
import 'package:itinerea/features/day/leg_repository.dart';
import 'package:itinerea/features/day/leg_row.dart';
import 'package:itinerea/features/day/stop_repository.dart';
import 'package:itinerea/features/routes/edit_route_screen.dart';
import 'package:itinerea/features/routes/leg_panel.dart';
import 'package:itinerea/features/trips/trip_plan.dart';
import 'package:itinerea/features/trips/trip_repository.dart';
import 'package:itinerea/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/fake_routing.dart';
import '../../support/test_app.dart';
import '../../support/valhalla_samples.dart';

const _uffizi = Coordinates(lat: 43.76783, lon: 11.25529);
const _duomo = Coordinates(lat: 43.77311, lon: 11.25598);
const _pitti = Coordinates(lat: 43.76510, lon: 11.25000);

void main() {
  late DataDatabase database;
  late FakeRouting routing;
  late EntityId trip;
  late EntityId day;

  setUp(() {
    database = DataDatabase(NativeDatabase.memory());
    routing = FakeRouting();
  });
  tearDown(() => database.close());

  Future<LegRepository> legs() async =>
      LegRepository(await EntityStore.open(database));

  Future<StopRepository> stops() async =>
      StopRepository(await EntityStore.open(database));

  Future<List<DayLeg>> storedLegs() async =>
      (await legs()).legsOfDay(day, await (await stops()).stopsOfDay(day));

  /// An itinerary of one day with a stop in each place of [places].
  /// Returns their positions.
  Future<List<EntityId>> createDay(List<Coordinates> places) async {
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
    return [
      for (final (index, place) in places.indexed)
        await repository.addStop(
          tripId: trip,
          dayId: day,
          name: 'Stop ${index + 1}',
          place: PlaceSnapshot(name: 'Stop ${index + 1}', coordinates: place),
        ),
    ];
  }

  Future<void> openDay(
    WidgetTester tester, {
    Locale locale = const Locale('en'),
    double textScale = 1,
  }) async {
    tester.view.physicalSize = const Size(390, 844);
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
  }

  /// Lets the answer of the service reach the day.
  Future<void> settle(WidgetTester tester) => tester.pumpAndSettle();

  String legKey(EntityId from, EntityId to) => 'leg-${from.value}-${to.value}';

  testWidgets('a calculated duration shows "≈" with the distance, and the '
      'day explains "≈"', (tester) async {
    final semantics = tester.ensureSemantics();
    final [a, b] = await createDay([_uffizi, _duomo]);
    await openDay(tester);
    expect(find.text('Calculating the route…'), findsOneWidget);
    expect(find.byKey(const Key('dayRoutesLegend')), findsNothing);

    routing.answer(12, metres: 960, unpaved: 1240);
    await settle(tester);

    final row = find.byKey(Key(legKey(a, b)));
    expect(
      find.descendant(of: row, matching: find.text('≈ 12 min · 960 m')),
      findsOneWidget,
    );
    expect(find.bySemanticsLabel(RegExp('about 12 min, 960 m')), findsOne);
    expect(find.text('1.2 km unpaved'), findsOneWidget);
    expect(find.text('Calculating the route…'), findsNothing);
    expect(
      find.text('≈ estimate by Valhalla (FOSSGIS), without traffic'),
      findsOneWidget,
    );
    expect(
      find.bySemanticsLabel(
        'Durations marked "about" are estimates by Valhalla (FOSSGIS), '
        'without traffic',
      ),
      findsOneWidget,
    );
    expect(find.byKey(const Key('dayLegsWithoutDuration')), findsNothing);
    semantics.dispose();
  });

  test('a distance is rounded to tens, then to tenths and to kilometres', () {
    final l10n = lookupAppLocalizations(const Locale('en'));

    for (final (metres, text) in [
      (0, '0 m'),
      (1, '1 m'),
      (4, '4 m'),
      (5, '10 m'),
      (994, '990 m'),
      (995, '1 km'),
      (1240, '1.2 km'),
      (80400, '80 km'),
    ]) {
      expect(formatDistance(l10n, metres), text, reason: '$metres');
    }
  });

  testWidgets('a few metres are never "0 m", in the row and in the details', (
    tester,
  ) async {
    final [a, b] = await createDay([_uffizi, _duomo]);
    final leg = (await storedLegs()).single;
    await (await legs()).setMode(
      tripId: trip,
      dayId: day,
      leg: leg,
      mode: LegMode.car,
    );
    await (await legs()).setRouteProfile(
      tripId: trip,
      dayId: day,
      leg: (await storedLegs()).single,
      profile: const RouteProfile(avoidHighways: true),
    );
    await openDay(tester);
    routing.answer(12, metres: 960, unpaved: 4, highway: 3);
    await settle(tester);

    expect(find.text('4 m unpaved'), findsOneWidget);
    expect(find.text('Uses a motorway anyway (3 m)'), findsOneWidget);

    await tapKey(tester, legKey(a, b));
    expect(find.text('4 m unpaved').hitTestable(), findsOneWidget);
    expect(find.textContaining(RegExp(r'\b0 m\b')), findsNothing);
  });

  testWidgets('the details of the leg say where the route comes from; '
      '"Use the calculated one" removes the duration by hand', (tester) async {
    final [a, b] = await createDay([_uffizi, _duomo]);
    await openDay(tester);
    routing.answer(12, metres: 960);
    await settle(tester);

    await tapKey(tester, legKey(a, b));
    expect(find.byType(LegPanel), findsOneWidget);
    expect(find.text('Distance: 960 m'), findsOneWidget);
    expect(find.text('Calculated duration: 12 min'), findsOneWidget);
    expect(
      find.textContaining(
        RegExp(r'^Estimate by Valhalla \(FOSSGIS\), calculated on '),
      ),
      findsOneWidget,
    );
    expect(find.text('© OpenStreetMap contributors'), findsOneWidget);
    expect(find.byKey(const Key('legRouteUseCalculated')), findsNothing);
    expect(find.byKey(const Key('legRouteRetry')), findsNothing);

    await tester.enterText(find.byKey(const Key('legMinutes')), '20');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await settle(tester);
    expect((await storedLegs()).single.countedMinutes(LegMode.walk), 20);

    await tapKey(tester, 'legRouteUseCalculated');
    final leg = (await storedLegs()).single;
    expect(leg.manualDuration, ManualDuration.none);
    expect(leg.countedMinutes(LegMode.walk), 12);
    expect(find.byKey(const Key('legRouteUseCalculated')), findsNothing);
    expect(routing.calls, hasLength(1), reason: 'nothing to calculate');
  });

  testWidgets('without a route, the row and the details say why for the '
      'means of the leg, and "Try again" calculates it again', (tester) async {
    final [a, b] = await createDay([_uffizi, _duomo]);
    await (await legs()).setMode(
      tripId: trip,
      dayId: day,
      leg: (await storedLegs()).single,
      mode: LegMode.bike,
    );
    await openDay(tester);
    expect(routing.calls.single.mode, LegMode.bike);

    routing.fail(const RouteFailure(RouteFailureKind.noRoute));
    await settle(tester);

    const why = 'No route by bicycle between these stops';
    expect(
      find.descendant(
        of: find.byKey(Key(legKey(a, b))),
        matching: find.text(why),
      ),
      findsOneWidget,
    );
    expect(find.text('Duration to enter'), findsOneWidget);
    expect(
      find.text('1 leg has no duration: the times leave it out'),
      findsOneWidget,
    );

    await tapKey(tester, legKey(a, b));
    expect(
      find.descendant(of: find.byType(LegPanel), matching: find.text(why)),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const Key('legRouteRetry')));
    await tester.pump();

    expect(routing.calls, hasLength(2));
    expect(
      find.descendant(
        of: find.byType(LegPanel),
        matching: find.text('Calculating the route…'),
      ),
      findsOneWidget,
    );
    routing.answer(6);
    await settle(tester);
    expect(find.text(why), findsNothing);
    expect(find.text('Calculated duration: 6 min'), findsOneWidget);
  });

  testWidgets('without a connection the day says so, and "Retry" starts '
      'again', (tester) async {
    await createDay([_uffizi, _duomo, _pitti]);
    await openDay(tester);

    routing.fail(const ServiceFailure(ServiceFailureKind.noConnection));
    await settle(tester);

    expect(find.text('Routes not calculated: no connection.'), findsOne);
    expect(find.text('To be calculated'), findsNWidgets(2));
    expect(routing.calls, hasLength(1));

    await tapKey(tester, 'dayRoutesRetry');
    expect(find.byKey(const Key('dayRoutesStopped')), findsNothing);
    expect(routing.calls, hasLength(2));
    expect(find.text('Calculating the route…'), findsNWidgets(2));
  });

  // A bug: only the top of the day said why, and the details of the leg cover
  // it on a phone.
  group('without a connection, the details of a leg', () {
    const why = 'Routes not calculated: no connection.';

    Finder inDetails(String text) =>
        find.descendant(of: find.byType(LegPanel), matching: find.text(text));

    Future<void> goOffline(WidgetTester tester) async {
      routing.fail(const ServiceFailure(ServiceFailureKind.noConnection));
      await settle(tester);
    }

    testWidgets('say why it waits, until it is calculated', (tester) async {
      final [a, b, c] = await createDay([_uffizi, _duomo, _pitti]);
      await openDay(tester);
      routing.answer(12);
      await settle(tester);
      await goOffline(tester);

      await tapKey(tester, legKey(a, b));
      expect(inDetails('Calculated duration: 12 min'), findsOneWidget);
      expect(inDetails(why), findsNothing, reason: 'it has its route');
      await tapKey(tester, 'closeLegDetail');

      await tapKey(tester, legKey(b, c));
      expect(inDetails(why).hitTestable(), findsOneWidget);
      await tester.tap(find.byKey(const Key('legRouteRetry')));
      await tester.pump();
      expect(inDetails(why), findsNothing);
      expect(inDetails('Calculating the route…'), findsOneWidget);
      await goOffline(tester);
      expect(inDetails(why), findsOneWidget);

      await tester.tap(find.byKey(const Key('legRouteRetry')));
      await tester.pump();
      routing.answer(15);
      await settle(tester);
      expect(inDetails(why), findsNothing);
      expect(inDetails('Calculated duration: 15 min'), findsOneWidget);
    });

    testWidgets('say why a route edited by hand is not calculated again, and '
        'it is when the app comes back with one', (tester) async {
      final [a, b] = await createDay([_uffizi, _duomo]);
      final leg = (await storedLegs()).single;
      await (await legs()).saveEditedRoute(
        tripId: trip,
        dayId: day,
        leg: leg,
        profile: null,
        route: leg.routeOf(
          const RouteCalculation(geometry: '', durationMin: 40, distanceM: 900),
          mode: LegMode.walk,
          provider: 'valhalla-fossgis',
          now: DateTime.now(),
          waypoints: const [_pitti],
        ),
      );
      await openDay(tester);
      await tapKey(tester, legKey(a, b));
      expect(inDetails(why), findsNothing);

      await tester.tap(find.byKey(const Key('legRouteRecalculate')));
      await tester.pump();
      await goOffline(tester);
      expect(inDetails(why).hitTestable(), findsOneWidget);
      // The route of before is still there, and still counts.
      expect(inDetails('Calculated duration: 40 min'), findsOneWidget);

      await background(tester, on: true);
      for (final state in [
        AppLifecycleState.hidden,
        AppLifecycleState.inactive,
        AppLifecycleState.resumed,
      ]) {
        tester.binding.handleAppLifecycleStateChanged(state);
      }
      await tester.pump();
      expect(routing.calls, hasLength(2));
      routing.answer(11);
      await settle(tester);
      expect(inDetails(why), findsNothing);
      expect(inDetails('Calculated duration: 11 min'), findsOneWidget);
      expect((await storedLegs()).single.route?.editedByUser, isFalse);
    });

    testWidgets('or with a busy service, say which of the two', (tester) async {
      final [a, b] = await createDay([_uffizi, _duomo]);
      await openDay(tester);
      routing.fail(const ServiceFailure(ServiceFailureKind.busy));
      await settle(tester);
      const busy =
          'Routes not calculated: the service is busy. Try again shortly.';
      expect(find.text(busy), findsOneWidget);

      await tapKey(tester, legKey(a, b));
      expect(inDetails(busy).hitTestable(), findsOneWidget);
      expect(find.text(why), findsNothing);
    });

    testWidgets('show an error of its own first', (tester) async {
      final [a, b, _] = await createDay([_uffizi, _duomo, _pitti]);
      await openDay(tester);
      routing.fail(const RouteFailure(RouteFailureKind.noRoute));
      await settle(tester);
      await goOffline(tester);

      await tapKey(tester, legKey(a, b));
      expect(inDetails('No route on foot between these stops'), findsOneWidget);
      expect(inDetails(why), findsNothing);
    });
  });

  testWidgets('a route calculated long ago shows its date, and can be '
      'calculated again', (tester) async {
    final [a, b] = await createDay([_uffizi, _duomo]);
    final leg = (await storedLegs()).single;
    await (await legs()).saveRoute(
      tripId: trip,
      dayId: day,
      leg: leg,
      route: leg.routeOf(
        const RouteCalculation(geometry: '', durationMin: 14, distanceM: 1100),
        mode: LegMode.walk,
        provider: 'valhalla-fossgis',
        now: DateTime.utc(2026, 1, 2, 10),
      ),
    );
    await openDay(tester);

    expect(routing.calls, isEmpty, reason: 'never by itself');
    expect(find.text('≈ 14 min · 1.1 km'), findsOneWidget);
    expect(find.text('Calculated on Jan 2, 2026'), findsOneWidget);

    await tapKey(tester, legKey(a, b));
    await tester.tap(find.byKey(const Key('legRouteRecalculate')));
    await tester.pump();
    expect(routing.calls, hasLength(1));
    routing.answer(13);
    await settle(tester);

    expect(find.text('Calculated on Jan 2, 2026'), findsNothing);
    expect((await storedLegs()).single.route?.durationMin, 13);
  });

  // A bug: "calculated on Jan 30, 2028", and no way to calculate it again.
  testWidgets('a route dated in the future (a clock that was wrong) says that '
      'its date is unknown, and can be calculated again', (tester) async {
    final [a, b] = await createDay([_uffizi, _duomo]);
    final leg = (await storedLegs()).single;
    await (await legs()).saveRoute(
      tripId: trip,
      dayId: day,
      leg: leg,
      route: leg.routeOf(
        const RouteCalculation(geometry: '', durationMin: 14, distanceM: 1100),
        mode: LegMode.walk,
        provider: 'valhalla-fossgis',
        now: DateTime.now().add(const Duration(days: 400)),
      ),
    );
    await openDay(tester);
    expect(find.text('Calculation date unknown'), findsOneWidget);
    expect(find.textContaining('Calculated on'), findsNothing);

    await tapKey(tester, legKey(a, b));
    String source() =>
        tester.widget<Text>(find.byKey(const Key('legRouteSource'))).data!;
    expect(
      source(),
      'Estimate by Valhalla (FOSSGIS), calculation date unknown',
    );
    await tester.tap(find.byKey(const Key('legRouteRecalculate')));
    await tester.pump();
    routing.answer(13);
    await settle(tester);

    expect(find.text('Calculation date unknown'), findsNothing);
    expect(source(), contains(', calculated on '));
    expect((await storedLegs()).single.route?.durationMin, 13);
  });

  testWidgets('a route for another means is to be calculated again, and does '
      'not count meanwhile', (tester) async {
    await createDay([_uffizi, _duomo]);
    final leg = (await storedLegs()).single;
    final byCar = leg.routeOf(
      const RouteCalculation(geometry: '', durationMin: 4, distanceM: 1300),
      mode: LegMode.car,
      provider: 'valhalla-fossgis',
      now: DateTime.utc(2026, 12, 1),
    );
    // Edited by hand: never replaced by itself.
    await (await legs()).saveRoute(
      tripId: trip,
      dayId: day,
      leg: leg,
      route: model.Route.fromJson({...byCar.toJson(), 'editedByUser': true}),
    );
    await openDay(tester);

    expect(routing.calls, isEmpty);
    expect(find.text('To be calculated again'), findsOneWidget);
    expect(
      find.text('1 leg has no duration: the times leave it out'),
      findsOneWidget,
    );
  });

  testWidgets('in Italian: "circa" for screen readers, and the means in the '
      'message', (tester) async {
    final semantics = tester.ensureSemantics();
    await createDay([_uffizi, _duomo, _pitti]);
    await (await legs()).setMode(
      tripId: trip,
      dayId: day,
      leg: (await storedLegs()).first,
      mode: LegMode.car,
    );
    await openDay(tester, locale: const Locale('it'));

    routing.fail(const RouteFailure(RouteFailureKind.unconnected));
    await settle(tester);
    routing.answer(71, metres: 79754);
    await settle(tester);

    expect(
      find.text(
        'Nessun collegamento in auto tra queste tappe: sono in zone non '
        'collegate',
      ),
      findsOneWidget,
    );
    expect(find.text('≈ 1 h 11 min · 80 km'), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('circa 1 h 11 min, 80 km')), findsOne);
    expect(
      find.text('≈ stima di Valhalla (FOSSGIS), senza traffico'),
      findsOneWidget,
    );
    semantics.dispose();
  });

  group('editing the route', () {
    /// A day with one leg by [mode], and its route of 12 minutes through
    /// [waypoints], calculated for [routeMode].
    Future<String> createLeg({
      required LegMode mode,
      List<Coordinates> waypoints = const [],
      LegMode? routeMode,
    }) async {
      final [a, b] = await createDay([_uffizi, _duomo]);
      final repository = await legs();
      await repository.setMode(
        tripId: trip,
        dayId: day,
        leg: (await storedLegs()).single,
        mode: mode,
      );
      final leg = (await storedLegs()).single;
      await repository.saveEditedRoute(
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
          mode: routeMode ?? mode,
          provider: 'valhalla-fossgis',
          now: DateTime.now(),
          waypoints: waypoints,
        ),
      );
      return legKey(a, b);
    }

    String editKey(String legKey) =>
        legKey.replaceFirst('leg-', 'legEditRoute-');

    testWidgets('"Route" on the row opens it at once, without the details', (
      tester,
    ) async {
      final leg = await createLeg(mode: LegMode.car);
      await openDay(tester);

      expect(find.text('Route'), findsOneWidget);
      await tapKey(tester, editKey(leg));
      expect(find.byType(EditRouteScreen), findsOneWidget);
      // The numbers of the stops are those of the day.
      final screen = tester.widget<EditRouteScreen>(
        find.byType(EditRouteScreen),
      );
      expect((screen.number, screen.mode), (1, LegMode.car));

      await tapKey(tester, 'closeEditRoute');
      expect(find.byType(EditRouteScreen), findsNothing);
      expect(find.byType(LegPanel), findsNothing);
    });

    testWidgets('the row has "Route" by car, by motorbike and by bicycle, '
        'between stops with a position', (tester) async {
      await createDay([_uffizi, _duomo, _pitti, _uffizi, _duomo, _pitti]);
      await (await stops()).addStop(tripId: trip, dayId: day, name: 'Lunch');
      final repository = await legs();
      const modes = [
        LegMode.car,
        LegMode.motorbike,
        LegMode.bike,
        LegMode.walk,
        LegMode.bus,
        // To a stop without a position.
        LegMode.car,
      ];
      for (final (index, mode) in modes.indexed) {
        await repository.setMode(
          tripId: trip,
          dayId: day,
          leg: (await storedLegs())[index],
          mode: mode,
        );
      }
      await openDay(tester);

      for (final (index, leg) in (await storedLegs()).indexed) {
        final button = find.byKey(
          Key(editKey(legKey(leg.from.slotId, leg.to.slotId))),
          skipOffstage: false,
        );
        await tester.scrollUntilVisible(
          find.byKey(Key(legKey(leg.from.slotId, leg.to.slotId))),
          100,
          scrollable: find.byType(Scrollable).last,
        );
        expect(button, index < 3 ? findsOneWidget : findsNothing);
      }
    });

    testWidgets('for screen readers "Route" is apart from the row, and names '
        'its stops', (tester) async {
      final semantics = tester.ensureSemantics();
      final leg = await createLeg(mode: LegMode.motorbike);
      await openDay(tester);

      expect(
        tester.getSemantics(find.byKey(Key(editKey(leg)))),
        isSemantics(
          label: 'Edit the route from Stop 1 to Stop 2',
          isButton: true,
          hasTapAction: true,
        ),
      );
      final row = tester.getSemantics(find.byKey(Key(leg)));
      expect(row, isSemantics(hasTapAction: true));
      expect(row.label, contains('Motorbike'));
      expect(row.label, contains('about 12 min, 3 km'));
      expect(row.label, contains('Leg details'));
      expect(row.label, isNot(contains('Edit the route')));
      semantics.dispose();
    });

    testWidgets('with large text "Route" goes under the facts', (tester) async {
      final leg = await createLeg(mode: LegMode.car);
      await openDay(tester, textScale: 2);

      final facts = tester.getRect(find.text('≈ 12 min · 3 km'));
      final button = tester.getRect(find.byKey(Key(editKey(leg))));
      expect(button.top, greaterThanOrEqualTo(facts.bottom));
      expect(tester.takeException(), isNull);
    });

    testWidgets('"Edit route" in the details opens it also on foot, and comes '
        'back to the details', (tester) async {
      final leg = await createLeg(mode: LegMode.walk);
      await openDay(tester);
      await tapKey(tester, leg);

      await tapKey(tester, 'legEditRoute');
      expect(find.byType(EditRouteScreen), findsOneWidget);
      expect(find.text('On foot'), findsOneWidget);
      // No preferences on foot.
      expect(find.byKey(const Key('routeFastest')), findsNothing);

      await tapKey(tester, 'closeEditRoute');
      expect(find.byType(LegPanel), findsOneWidget);
    });

    testWidgets('without the places of both stops there is nothing to edit', (
      tester,
    ) async {
      final [a] = await createDay([_uffizi]);
      final b = await (await stops()).addStop(
        tripId: trip,
        dayId: day,
        name: 'Lunch',
      );
      await openDay(tester);
      await tapKey(tester, legKey(a, b));

      expect(find.byKey(const Key('legRoute')), findsOneWidget);
      expect(find.byKey(const Key('legEditRoute')), findsNothing);
    });

    testWidgets('a route edited by hand says so in the details, with its '
        'points', (tester) async {
      final leg = await createLeg(
        mode: LegMode.car,
        waypoints: [_pitti, _uffizi],
      );
      await openDay(tester);
      await tapKey(tester, leg);

      expect(find.text('Edited by hand'), findsOneWidget);
      expect(find.text('2 waypoints'), findsOneWidget);
      expect(find.byKey(const Key('legRouteRecalculate')), findsOneWidget);
      expect(find.byKey(const Key('legEditRoute')), findsOneWidget);
    });

    testWidgets('one edited for another means is not calculated again by '
        'itself: "Calculate again" gives the proposed route', (tester) async {
      final leg = await createLeg(
        mode: LegMode.car,
        routeMode: LegMode.bike,
        waypoints: [_pitti],
      );
      await openDay(tester);
      await tapKey(tester, leg);
      expect(routing.calls, isEmpty);
      expect(
        find.text(
          'Route edited by hand for other stops or another means: it is not '
          'calculated again by itself',
        ),
        findsOneWidget,
      );
      expect(find.byKey(const Key('legRouteRetry')), findsNothing);

      await tester.tap(find.byKey(const Key('legRouteRecalculate')));
      await tester.pump();
      expect(routing.calls.single.waypoints, isEmpty);
      routing.answer(9);
      await settle(tester);
      final route = (await storedLegs()).single.route!;
      expect((route.mode, route.durationMin), (LegMode.car, 9));
      expect(route.editedByUser, isFalse);
      expect(find.text('Calculated duration: 9 min'), findsOneWidget);
    });

    testWidgets('one edited for another means keeps its points with "Edit '
        'route"', (tester) async {
      final leg = await createLeg(
        mode: LegMode.car,
        routeMode: LegMode.bike,
        waypoints: [_pitti],
      );
      await openDay(tester);
      await tapKey(tester, leg);

      await tester.tap(find.byKey(const Key('legEditRoute')));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      final asked = routing.calls.single;
      expect(asked.mode, LegMode.car);
      expect(asked.waypoints.single.lat, _pitti.lat);
      routing.answer(10);
      await settle(tester);
      await tapKey(tester, 'editRouteSave');

      // Back in the details, with the new route.
      expect(find.byType(EditRouteScreen), findsNothing);
      expect(find.text('Calculated duration: 10 min'), findsOneWidget);
      expect(find.text('Edited by hand'), findsOneWidget);
      expect(find.text('1 waypoint'), findsOneWidget);
    });
  });
}
