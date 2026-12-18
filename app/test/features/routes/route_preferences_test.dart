// SPDX-License-Identifier: GPL-3.0-or-later

// Route preferences on screen (F1.5): those of the trip, from its menu,
// and those of a leg in its details, with "Curvy" by motorbike; and what a
// route says about them: roads it uses anyway, the cost of the bends, a
// curvy route not found. The whole app on a database in memory, with a
// routing service that answers when the test says so.

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:itinerea/core/database/data_database.dart';
import 'package:itinerea/core/database/entity_store.dart';
import 'package:itinerea/core/models/ids.dart';
import 'package:itinerea/core/models/place.dart';
import 'package:itinerea/core/models/route.dart' hide Route;
import 'package:itinerea/core/models/stop.dart';
import 'package:itinerea/core/models/trip.dart';
import 'package:itinerea/core/providers/service_providers.dart';
import 'package:itinerea/features/day/leg_repository.dart';
import 'package:itinerea/features/day/stop_repository.dart';
import 'package:itinerea/features/routes/leg_panel.dart';
import 'package:itinerea/features/trips/trip_plan.dart';
import 'package:itinerea/features/trips/trip_repository.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/fake_routing.dart';
import '../../support/test_app.dart';

const _florence = Coordinates(lat: 43.7696, lon: 11.2558);
const _siena = Coordinates(lat: 43.3188, lon: 11.3308);
const _uffizi = Coordinates(lat: 43.76783, lon: 11.25529);
const _duomo = Coordinates(lat: 43.77311, lon: 11.25598);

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

  Future<TripRepository> trips() async =>
      TripRepository(await EntityStore.open(database));

  Future<LegRepository> legs() async =>
      LegRepository(await EntityStore.open(database));

  Future<StopRepository> stops() async =>
      StopRepository(await EntityStore.open(database));

  Future<List<DayLeg>> storedLegs() async =>
      (await legs()).legsOfDay(day, await (await stops()).stopsOfDay(day));

  /// A trip of one day with a stop in each place of [places]: a roadtrip by
  /// motorbike, or with [draft] another one. Returns their positions.
  Future<List<EntityId>> createDay(
    List<Coordinates> places, {
    TripDraft draft = const TripDraft(
      type: SegmentType.roadtrip,
      vehicleKind: VehicleKind.motorbike,
      name: 'Toscana',
      dayCount: 1,
      timezone: 'Europe/Rome',
      currency: 'EUR',
    ),
  }) async {
    final repository = await trips();
    trip = await repository.createTrip(draft);
    day = (await repository.days(trip)).first.id;
    return [
      for (final (index, place) in places.indexed)
        await (await stops()).addStop(
          tripId: trip,
          dayId: day,
          name: 'Stop ${index + 1}',
          place: PlaceSnapshot(name: 'Stop ${index + 1}', coordinates: place),
        ),
    ];
  }

  /// Saves for the only leg a route of [minutes] calculated with its
  /// preferences of now.
  Future<void> saveRoute(
    int minutes, {
    LegMode mode = LegMode.motorbike,
    int highway = 0,
    int? fastest,
  }) async {
    final leg = (await storedLegs()).single;
    await (await legs()).saveRoute(
      tripId: trip,
      dayId: day,
      leg: leg,
      route: leg.routeOf(
        RouteCalculation(
          geometry: '',
          durationMin: minutes,
          distanceM: minutes * 1000,
          highwayM: highway,
          fastestMin: fastest,
        ),
        mode: mode,
        provider: 'valhalla-fossgis',
        now: DateTime.now(),
      ),
    );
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

  String legKey(EntityId from, EntityId to) => 'leg-${from.value}-${to.value}';

  /// Taps [key] and lets what it starts run: while a route is calculated
  /// its progress indicator turns, and the screen never settles.
  Future<void> tapToCalculate(WidgetTester tester, String key) async {
    await tester.ensureVisible(find.byKey(Key(key)));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(Key(key)));
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Finder inPanel(Finder finder) =>
      find.descendant(of: find.byType(LegPanel), matching: finder);

  testWidgets('"Curvy" in the details of a leg by motorbike: for this leg '
      'only, with the cost of the bends; "Same as the trip" takes it '
      'back', (tester) async {
    final [a, b] = await createDay([_florence, _siena]);
    await openDay(tester);
    routing.answer(71);
    await tester.pumpAndSettle();
    await tapKey(tester, legKey(a, b));
    expect(inPanel(find.text('Same as the trip')), findsOneWidget);

    await tapToCalculate(tester, 'routeCurvy');
    expect(routing.calls, hasLength(2));
    expect(routing.calls.last.profile.preference, RoutePreference.curvy);
    routing.answer(152, fastest: 71);
    await tester.pumpAndSettle();

    expect(
      (await storedLegs()).single.routeProfile?.preference,
      RoutePreference.curvy,
    );
    expect(inPanel(find.text('Calculated duration: 2 h 32 min')), findsOne);
    expect(
      find.text('+1 h 21 min compared with the fastest'),
      findsNWidgets(2),
      reason: 'in the row and in the details',
    );
    expect(inPanel(find.text('Only for this leg')), findsOneWidget);

    await tapToCalculate(tester, 'routePreferencesUseTrip');
    expect((await storedLegs()).single.routeProfile, isNull);
    expect(routing.calls, hasLength(3));
    expect(routing.calls.last.profile, const RouteProfile());
    routing.answer(71);
    await tester.pumpAndSettle();
    expect(find.textContaining('compared with the fastest'), findsNothing);
  });

  testWidgets('without a curvy route the leg says so, with the fastest one, '
      'and "Try curvy again"', (tester) async {
    final [a, b] = await createDay([_florence, _siena]);
    await (await legs()).setRouteProfile(
      tripId: trip,
      dayId: day,
      leg: (await storedLegs()).single,
      profile: const RouteProfile(preference: RoutePreference.curvy),
    );
    await saveRoute(71);
    await openDay(tester);

    expect(routing.calls, isEmpty, reason: 'not again by itself');
    expect(
      find.text('No curvy route available: this is the fastest'),
      findsOneWidget,
    );

    await tapKey(tester, legKey(a, b));
    await tester.tap(find.byKey(const Key('legRouteCurvyRetry')));
    await tester.pump();
    expect(routing.calls.single.profile.preference, RoutePreference.curvy);
    routing.answer(152, fastest: 71);
    await tester.pumpAndSettle();

    expect(find.textContaining('No curvy route available'), findsNothing);
    expect(find.byKey(const Key('legRouteCurvyRetry')), findsNothing);
    expect(
      inPanel(find.text('+1 h 21 min compared with the fastest')),
      findsOne,
    );
  });

  testWidgets('by car "Curvy" cannot be chosen yet, and the details say '
      'why', (tester) async {
    final [a, b] = await createDay([_florence, _siena]);
    await (await legs()).setMode(
      tripId: trip,
      dayId: day,
      leg: (await storedLegs()).single,
      mode: LegMode.car,
    );
    await openDay(tester);
    routing.answer(66);
    await tester.pumpAndSettle();

    await tapKey(tester, legKey(a, b));

    final curvy = tester.widget<ChoiceChip>(
      find.byKey(const Key('routeCurvy')),
    );
    expect(curvy.onSelected, isNull);
    expect(curvy.selected, isFalse);
    expect(find.text('Curvy: only by motorbike for now'), findsOneWidget);
  });

  testWidgets('a road the route uses though the leg avoids it is a warning, '
      'in the row and in the details', (tester) async {
    final [a, b] = await createDay([_florence, _siena]);
    await (await trips()).setRouteProfile(
      trip,
      const RouteProfile(avoidHighways: true),
    );
    await saveRoute(80, highway: 12000);
    await openDay(tester);

    expect(routing.calls, isEmpty);
    expect(find.text('Uses a motorway anyway (12 km)'), findsOneWidget);

    await tapKey(tester, legKey(a, b));
    expect(inPanel(find.text('Uses a motorway anyway (12 km)')), findsOne);
    final avoid = tester.widget<FilterChip>(
      find.byKey(const Key('routeAvoidHighways')),
    );
    expect(avoid.selected, isTrue);
  });

  testWidgets('the preferences of the trip, from its menu: the legs by car '
      'are calculated again with them, those on foot are not', (tester) async {
    await createDay(
      [_uffizi, _duomo, _florence],
      draft: const TripDraft(
        type: SegmentType.itinerary,
        name: 'Firenze',
        dayCount: 1,
        timezone: 'Europe/Rome',
        currency: 'EUR',
      ),
    );
    await (await legs()).setMode(
      tripId: trip,
      dayId: day,
      leg: (await storedLegs()).last,
      mode: LegMode.car,
    );
    await openDay(tester);
    routing.answer(12);
    await tester.pumpAndSettle();
    routing.answer(3);
    await tester.pumpAndSettle();
    expect(routing.calls.map((call) => call.mode), [LegMode.walk, LegMode.car]);

    await tapKey(tester, 'tripMenu');
    await tapKey(tester, 'tripRoutePreferences');
    expect(find.text('Route preferences'), findsOneWidget);
    await tapKey(tester, 'tripAvoidTolls');

    expect(
      (await (await trips()).trip(trip))!.routeProfile,
      const RouteProfile(avoidTolls: true),
    );
    expect(routing.calls, hasLength(3));
    expect(routing.calls.last.mode, LegMode.car);
    expect(routing.calls.last.profile, const RouteProfile(avoidTolls: true));
    final switches = tester.widget<SwitchListTile>(
      find.byKey(const Key('tripAvoidTolls')),
    );
    expect(switches.value, isTrue);
    routing.answer(4);
    await tester.pumpAndSettle();
    expect(routing.calls, hasLength(3));
  });

  testWidgets('in Italian, as decided on 17/12/2026', (tester) async {
    final [a, b] = await createDay([_florence, _siena]);
    await (await legs()).setRouteProfile(
      tripId: trip,
      dayId: day,
      leg: (await storedLegs()).single,
      profile: const RouteProfile(preference: RoutePreference.curvy),
    );
    await saveRoute(152, fastest: 71);
    await openDay(tester, locale: const Locale('it'));

    await tapKey(tester, legKey(a, b));
    expect(
      inPanel(find.text('+1 h 21 min rispetto al più veloce')),
      findsOneWidget,
    );
    expect(inPanel(find.text('Con curve')), findsOneWidget);
    expect(inPanel(find.text('Solo per questa tratta')), findsOneWidget);

    await tapToCalculate(tester, 'legMode-car');
    expect(
      inPanel(find.text('Con curve: per ora solo in moto')),
      findsOneWidget,
    );
  });
}
