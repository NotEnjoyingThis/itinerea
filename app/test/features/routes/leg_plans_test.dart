// SPDX-License-Identifier: GPL-3.0-or-later

// Plans A to D of a leg (F1.6): the chip on its row, the sheet with the
// alternatives and its details (S05). The whole app on a database in memory,
// with a routing service that answers when the test says so.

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
import 'package:itinerea/features/day/leg_row.dart';
import 'package:itinerea/features/day/stop_repository.dart';
import 'package:itinerea/features/routes/leg_panel.dart';
import 'package:itinerea/features/routes/leg_plans_sheet.dart';
import 'package:itinerea/features/trips/trip_plan.dart';
import 'package:itinerea/features/trips/trip_repository.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/fake_routing.dart';
import '../../support/test_app.dart';
import '../../support/valhalla_samples.dart';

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

  Future<LegRepository> legs() async =>
      LegRepository(await EntityStore.open(database));

  Future<DayLeg> leg() async => (await (await legs()).legsOfDay(
    day,
    await StopRepository(await EntityStore.open(database)).stopsOfDay(day),
  )).single;

  /// The letters of the plans of the leg, the one in use first.
  Future<String> letters() async {
    final saved = await leg();
    return [
      saved.plan,
      for (final other in saved.alternatives) other.plan,
    ].map((plan) => plan.name).join();
  }

  Future<void> addPlan(LegMode mode) async => (await legs()).addPlan(
    tripId: trip,
    dayId: day,
    leg: await leg(),
    mode: mode,
  );

  /// Saves for the plan in use a route of [minutes] by [mode], calculated by
  /// the service or through a point of the user.
  Future<void> saveRoute(
    LegMode mode,
    int minutes, {
    bool edited = false,
  }) async {
    final saved = await leg();
    await (await legs()).saveEditedRoute(
      tripId: trip,
      dayId: day,
      leg: saved,
      profile: null,
      route: saved.routeOf(
        RouteCalculation(
          geometry: florenceSienaLine,
          durationMin: minutes,
          distanceM: minutes * 100,
        ),
        mode: mode,
        provider: 'valhalla-fossgis',
        now: DateTime.now(),
        waypoints: [if (edited) const Coordinates(lat: 43.77, lon: 11.255)],
      ),
    );
  }

  /// A day with the leg from the Uffizi to the Duomo, 40 minutes on foot,
  /// and an alternative for each of [alternatives].
  Future<void> createLeg({List<LegMode> alternatives = const []}) async {
    final store = await EntityStore.open(database);
    final trips = TripRepository(store);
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
    for (final (name, place) in [('Uffizi', _uffizi), ('Duomo', _duomo)]) {
      await StopRepository(store).addStop(
        tripId: trip,
        dayId: day,
        name: name,
        durationMin: 60,
        place: PlaceSnapshot(name: name, coordinates: place),
      );
    }
    await saveRoute(LegMode.walk, 40);
    for (final mode in alternatives) {
      await addPlan(mode);
    }
  }

  Future<void> openDay(
    WidgetTester tester, {
    Locale locale = const Locale('en'),
    Size size = const Size(390, 844),
    double textScale = 1,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    addTearDown(tester.view.reset);
    await pumpItinerea(
      tester,
      database: database,
      systemLocale: locale,
      overrides: [routingProvider.overrideWithValue(routing)],
    );
    await tapKey(tester, 'trip-${trip.value}');
  }

  /// The end of the key of what belongs to the leg.
  Future<String> pair() async {
    final saved = await leg();
    return '${saved.from.slotId.value}-${saved.to.slotId.value}';
  }

  Future<void> openPlans(WidgetTester tester) async {
    await tapKey(tester, 'legPlans-${await pair()}');
    expect(find.byType(LegPlansSheet), findsOneWidget);
  }

  /// When the second stop starts, on screen.
  Future<String> secondStart(WidgetTester tester) async => tester
      .widget<Text>(
        find.byKey(Key('stopStart-${(await leg()).to.slotId.value}')),
      )
      .data!;

  /// What [plan] says under its means.
  String details(WidgetTester tester, String plan) => tester
      .widget<Text>(
        find.descendant(
          of: find.byKey(Key('plan-$plan')),
          matching: find.textContaining('Plan ${plan.toUpperCase()}'),
        ),
      )
      .data!;

  testWidgets('two taps put plan B in use: it is calculated, and the times '
      'follow', (tester) async {
    await createLeg(alternatives: [LegMode.car]);
    await openDay(tester);
    expect(await secondStart(tester), '10:40 AM');
    expect(routing.calls, isEmpty, reason: 'plan B is not in use');

    await openPlans(tester); // 1
    await tapKey(tester, 'plan-b'); // 2
    expect(find.byType(LegPlansSheet), findsNothing);
    expect(await letters(), 'ba');
    expect(routing.calls.single.mode, LegMode.car);
    routing.answer(9, metres: 2100);
    await tester.pumpAndSettle();
    expect(find.text('≈ 9 min · 2.1 km'), findsOneWidget);
    expect(await secondStart(tester), '10:09 AM');

    await openPlans(tester);
    await tapKey(tester, 'plan-a');
    expect(find.text('≈ 40 min · 4 km'), findsOneWidget);
    expect(await secondStart(tester), '10:40 AM');
    expect(routing.calls, hasLength(1), reason: 'plan A kept its route');
  });

  testWidgets('the chip says what it does and is easy to touch; without '
      'alternatives there is none', (tester) async {
    final semantics = tester.ensureSemantics();
    await createLeg(alternatives: [LegMode.car, LegMode.bus]);
    await openDay(tester);

    expect(find.text('+2'), findsOneWidget);
    expect(find.bySemanticsLabel('2 alternatives, change route'), findsOne);
    final chip = find.byKey(Key('legPlans-${await pair()}'));
    final size = tester.getSize(chip);
    expect(size.width, greaterThanOrEqualTo(48));
    expect(size.height, greaterThanOrEqualTo(48));

    await openPlans(tester);
    await tapKey(tester, 'removePlan-b');
    expect(find.text('+1'), findsOneWidget);
    expect(find.bySemanticsLabel('1 alternative, change route'), findsOne);
    await openPlans(tester);
    await tapKey(tester, 'removePlan-c');
    expect(chip, findsNothing);
    semantics.dispose();
  });

  testWidgets('each plan says its letter, its means and how long it takes, '
      'or what is missing', (tester) async {
    final semantics = tester.ensureSemantics();
    await createLeg(alternatives: [LegMode.car, LegMode.bus, LegMode.bike]);
    final byBus = (await leg()).alternatives[1];
    await (await legs()).setActivePlan(byBus.legId!);
    await (await legs()).setDuration(
      tripId: trip,
      dayId: day,
      leg: await leg(),
      mode: LegMode.bus,
      minutes: 15,
    );
    final byBike = (await leg()).alternatives.last;
    await (await legs()).setActivePlan(byBike.legId!);
    await saveRoute(LegMode.bike, 11, edited: true);
    await openDay(tester);
    await openPlans(tester);

    expect(find.text('Uffizi → Duomo'), findsOneWidget);
    Finder named(String plan, String mode) => find.descendant(
      of: find.byKey(Key('plan-$plan')),
      matching: find.text(mode),
    );
    expect(named('a', 'On foot'), findsOneWidget);
    expect(details(tester, 'a'), 'Plan A · ≈ 40 min · 4 km');
    expect(named('b', 'Car'), findsOneWidget);
    expect(details(tester, 'b'), 'Plan B · To be calculated');
    expect(named('c', 'Bus'), findsOneWidget);
    expect(details(tester, 'c'), 'Plan C · 15 min · Entered by hand');
    expect(named('d', 'Bike'), findsOneWidget);
    expect(
      details(tester, 'd'),
      'Plan D · In use · ≈ 11 min · 1.1 km · Edited by hand',
    );
    expect(
      find.bySemanticsLabel(RegExp('Plan A · about 40 min, 4 km')),
      findsOne,
    );
    // The one in use cannot be removed, and with 4 none can be added.
    expect(find.byKey(const Key('removePlan-d')), findsNothing);
    expect(find.byKey(const Key('addPlan')), findsNothing);
    semantics.dispose();
  });

  testWidgets('a plan not in use says when its route is old or for other '
      'preferences (T4)', (tester) async {
    await createLeg();
    final saved = await leg();
    await (await legs()).addPlan(
      tripId: trip,
      dayId: day,
      leg: saved,
      mode: LegMode.car,
      route: saved.routeOf(
        const RouteCalculation(
          geometry: florenceSienaLine,
          durationMin: 9,
          distanceM: 2100,
        ),
        mode: LegMode.car,
        provider: 'valhalla-fossgis',
        now: DateTime.utc(2026, 1, 2, 10),
        profile: const RouteProfile(avoidTolls: true),
      ),
    );
    await openDay(tester);
    await openPlans(tester);

    expect(
      details(tester, 'b'),
      'Plan B · ≈ 9 min · 2.1 km · To be calculated again · '
      'Calculated on Jan 2, 2026',
    );
  });

  testWidgets('a plan whose route is dated in the future says that its date is '
      'unknown (T4)', (tester) async {
    await createLeg();
    final saved = await leg();
    await (await legs()).addPlan(
      tripId: trip,
      dayId: day,
      leg: saved,
      mode: LegMode.car,
      route: saved.routeOf(
        const RouteCalculation(
          geometry: florenceSienaLine,
          durationMin: 9,
          distanceM: 2100,
        ),
        mode: LegMode.car,
        provider: 'valhalla-fossgis',
        now: DateTime.now().add(const Duration(days: 400)),
      ),
    );
    await openDay(tester);
    await openPlans(tester);

    expect(
      details(tester, 'b'),
      'Plan B · ≈ 9 min · 2.1 km · Calculation date unknown',
    );
  });

  testWidgets('an alternative is added from the details with its means; it is '
      'not in use, and asks nothing to the service', (tester) async {
    await createLeg();
    await openDay(tester);
    await tapKey(tester, 'leg-${await pair()}');
    expect(find.byKey(const Key('legPlanLetter')), findsNothing);
    expect(find.text('Alternatives'), findsOneWidget);

    await tapKey(tester, 'legPlans');
    await tapKey(tester, 'addPlan');
    for (final mode in LegMode.values) {
      expect(find.byKey(Key('newPlanMode-${mode.name}')), findsOneWidget);
    }
    await tapKey(tester, 'newPlanMode-taxi');

    final saved = await leg();
    expect((saved.plan, saved.chosenMode), (Plan.a, null));
    expect(saved.alternatives.single.chosenMode, LegMode.taxi);
    expect(routing.calls, isEmpty);
    // The plans stay open, with the new one.
    expect(find.byType(LegPlansSheet), findsOneWidget);
    expect(find.byKey(const Key('plan-b')), findsOneWidget);

    await tapKey(tester, 'plan-b');
    expect(find.byType(LegPanel), findsOneWidget);
    expect(find.text('Plan B'), findsOneWidget);
    expect(find.text('Alternatives (1)'), findsOneWidget);
    final chosen = tester.widget<LegModeChips>(find.byType(LegModeChips));
    expect(chosen.selected, LegMode.taxi);
  });

  testWidgets('closing the means without choosing adds nothing', (
    tester,
  ) async {
    await createLeg();
    await openDay(tester);
    await tapKey(tester, 'leg-${await pair()}');
    await tapKey(tester, 'legPlans');
    await tapKey(tester, 'addPlan');

    Navigator.of(tester.element(find.byType(LegModeChips).last)).pop();
    await tester.pumpAndSettle();

    expect(find.byType(LegPlansSheet), findsOneWidget);
    expect(await letters(), 'a');
  });

  testWidgets('a removed alternative comes back with Restore, also from the '
      'details', (tester) async {
    await createLeg(alternatives: [LegMode.car]);
    await openDay(tester);
    await tapKey(tester, 'leg-${await pair()}');
    await tapKey(tester, 'legPlans');
    await tapKey(tester, 'removePlan-b');
    expect(await letters(), 'a');
    expect(find.byType(LegPlansSheet), findsNothing);
    expect(find.byKey(const Key('legPlanLetter')), findsNothing);

    // On top of the details, or nobody could touch it.
    expect(find.text('Plan B removed').hitTestable(), findsOneWidget);
    await tester.tap(find.text('Restore').hitTestable());
    await tester.pumpAndSettle();
    expect(await letters(), 'ab');
    expect(find.text('Plan A'), findsOneWidget);
  });

  testWidgets('with 4 plans a removed one cannot come back, and says why', (
    tester,
  ) async {
    await createLeg(alternatives: [LegMode.car, LegMode.bus, LegMode.bike]);
    await openDay(tester);
    await openPlans(tester);
    await tapKey(tester, 'removePlan-d');
    await addPlan(LegMode.taxi);
    await tester.tap(find.text('Restore'));
    await tester.pumpAndSettle();

    expect(
      find.text('There are already 4 plans: this one cannot be restored.'),
      findsOneWidget,
    );
    expect(await letters(), 'abcd');
    expect((await leg()).alternatives.last.chosenMode, LegMode.taxi);
  });

  testWidgets('in Italian, on a narrow screen with large text, everything '
      'fits', (tester) async {
    await createLeg(alternatives: [LegMode.car]);
    await saveRoute(LegMode.walk, 40, edited: true);
    await openDay(
      tester,
      locale: const Locale('it'),
      size: const Size(320, 640),
      textScale: 2,
    );
    expect(tester.takeException(), isNull);

    await openPlans(tester);
    expect(find.text('Alternative'), findsOneWidget);
    // The list builds what is below only when it gets there.
    await tester.dragUntilVisible(
      find.byKey(const Key('addPlan')),
      find.byKey(const Key('plan-a')),
      const Offset(0, -100),
    );
    await tapKey(tester, 'addPlan');
    expect(tester.takeException(), isNull);
    expect(find.text('Mezzo'), findsOneWidget);
    await tapKey(tester, 'newPlanMode-train');
    expect(tester.takeException(), isNull);
    expect(await letters(), 'abc');
  });
}
