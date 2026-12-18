// SPDX-License-Identifier: GPL-3.0-or-later

// Calculated routes on screen (F1.5, T4): the row of a leg, its details
// (S05), the note of a day that could not calculate them, and the legend of
// "≈". The whole app on a database in memory, with a routing service that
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
import 'package:itinerea/features/day/stop_repository.dart';
import 'package:itinerea/features/routes/leg_panel.dart';
import 'package:itinerea/features/trips/trip_plan.dart';
import 'package:itinerea/features/trips/trip_repository.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/fake_routing.dart';
import '../../support/test_app.dart';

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
  }) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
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
}
