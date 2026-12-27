// SPDX-License-Identifier: GPL-3.0-or-later

// What is changed in the route of a leg and not saved yet (S07, F1.5) is still
// there when the app closes: on a real database in memory, which the app opens
// again as after a crash. Never the network.

import 'dart:async';
import 'dart:convert';
import 'dart:ui' show AppExitResponse;

import 'package:drift/drift.dart'
    show
        ApplyInterceptor,
        BooleanExpressionOperators,
        StringExpressionOperators;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:itinerea/core/database/data_database.dart';
import 'package:itinerea/core/database/entity_store.dart';
import 'package:itinerea/core/models/ids.dart';
import 'package:itinerea/core/models/place.dart';
import 'package:itinerea/core/models/route.dart';
import 'package:itinerea/core/models/stop.dart';
import 'package:itinerea/core/models/trip.dart';
import 'package:itinerea/core/net/http_transport.dart';
import 'package:itinerea/core/providers/service_providers.dart';
import 'package:itinerea/features/day/leg_repository.dart';
import 'package:itinerea/features/day/stop_repository.dart';
import 'package:itinerea/features/map/trip_map.dart';
import 'package:itinerea/features/routes/edit_route_screen.dart';
import 'package:itinerea/features/trips/trip_plan.dart';
import 'package:itinerea/features/trips/trip_repository.dart';
import 'package:itinerea/features/trips/trip_screen.dart';
import 'package:itinerea/features/trips/trips_home_screen.dart';
import 'package:material_ui/material_ui.dart' hide Route;

import '../../support/fake_routing.dart';
import '../../support/test_app.dart';
import '../../support/valhalla_samples.dart';

const _florence = Coordinates(lat: 43.7696, lon: 11.2558);
const _siena = Coordinates(lat: 43.3188, lon: 11.3308);
const _arezzo = Coordinates(lat: 43.4633, lon: 11.8796);
const _greve = Coordinates(lat: 43.5839, lon: 11.3176);

const _noConnection = ServiceFailure(ServiceFailureKind.noConnection);

const _notice = 'Florence → Siena: you have unsaved changes to the route.';
const _fromLastTime =
    'Unsaved changes from last time. The trip has not changed.';

const _undo = 'Undo the last change';
const _toSaved = 'Back to the saved route';
const _undoAll = 'Undo the changes';

/// While a route is calculated its spinner never stops: `pumpAndSettle` would
/// wait for ever.
Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 4; i++) {
    await tester.pump(const Duration(milliseconds: 300));
  }
}

Future<void> _tap(WidgetTester tester, String key) async {
  await tester.ensureVisible(find.byKey(Key(key)));
  await tester.pump();
  await tester.tap(find.byKey(Key(key)));
  await _settle(tester);
}

/// Bends the route: a point more.
Future<void> _bend(WidgetTester tester, {double by = 80}) async {
  final gesture = await tester.startGesture(
    tester.getCenter(find.byKey(const Key('editRouteHandle-0'))),
  );
  for (var i = 0; i < 2; i++) {
    await gesture.moveBy(Offset(by / 2, 0));
    await tester.pump();
  }
  await gesture.up();
  await _settle(tester);
}

final Finder _screen = find.byType(EditRouteScreen);

/// The points the user sees.
List<(double, double)> _points(WidgetTester tester) => [
  for (final point
      in tester.widget<EditRouteMap>(find.byType(EditRouteMap)).step.waypoints)
    (point.lat, point.lon),
];

/// The figures of the route the user sees; null without a route.
String? _estimate(WidgetTester tester) => tester
    .widgetList<Text>(find.byKey(const Key('editRouteEstimate')))
    .firstOrNull
    ?.data;

/// What the button that undoes says.
String? _undoSays(WidgetTester tester) => tester
    .widget<Text>(
      find.descendant(
        of: find.byKey(const Key('editRouteUndo')),
        matching: find.byType(Text),
      ),
    )
    .data;

bool _enabled(WidgetTester tester, String key) =>
    tester.widget<ButtonStyleButton>(find.byKey(Key(key))).enabled;

void main() {
  late SlowDisk disk;
  late DataDatabase database;
  late FakeRouting routing;
  late EntityId trip;
  late EntityId day;

  setUp(() {
    disk = SlowDisk();
    database = DataDatabase(NativeDatabase.memory().interceptWith(disk));
    routing = FakeRouting();
  });
  tearDown(() => database.close());

  Future<EntityStore> store() => EntityStore.open(database);
  Future<LegRepository> legs() async => LegRepository(await store());
  Future<StopRepository> stops() async => StopRepository(await store());
  Future<TripRepository> trips() async => TripRepository(await store());

  Future<EntityId> createEmptyTrip(String name) async =>
      (await trips()).createTrip(
        TripDraft(
          type: SegmentType.roadtrip,
          vehicleKind: VehicleKind.car,
          name: name,
          dayCount: 1,
          timezone: 'Europe/Rome',
          currency: 'EUR',
        ),
      );

  /// A roadtrip of one day from Florence to Siena, and on to [then]; the two
  /// stops are called [from] and [to].
  Future<void> createTrip({
    List<(String, Coordinates)> then = const [],
    String from = 'Florence',
    String to = 'Siena',
  }) async {
    trip = await createEmptyTrip('Toscana');
    day = (await (await trips()).days(trip)).first.id;
    for (final (name, at) in [(from, _florence), (to, _siena), ...then]) {
      await (await stops()).addStop(
        tripId: trip,
        dayId: day,
        name: name,
        place: PlaceSnapshot(name: name, coordinates: at),
      );
    }
  }

  /// The leg of index [index], as saved.
  Future<DayLeg> leg([int index = 0]) async => (await (await legs()).legsOfDay(
    day,
    await (await stops()).stopsOfDay(day),
  ))[index];

  /// Saves a route of [minutes] for a leg: as the app does when it calculates
  /// it or, with [waypoints], as the user does.
  Future<void> saveRoute(
    int minutes, {
    int index = 0,
    List<Coordinates> waypoints = const [],
    DateTime? calculated,
    LegMode mode = LegMode.car,
    RouteProfile? profile,
  }) async {
    final of = await leg(index);
    final saved = await (await legs()).saveRoute(
      tripId: trip,
      dayId: day,
      leg: of,
      route: of.routeOf(
        RouteCalculation(
          geometry: florenceSienaLine,
          durationMin: minutes,
          distanceM: minutes * 1000,
        ),
        mode: mode,
        provider: 'valhalla-fossgis',
        now: calculated ?? DateTime.now(),
        profile: profile,
        waypoints: waypoints,
      ),
      replaceEdited: true,
    );
    expect(saved, isTrue);
  }

  /// Starts the app, again if it was running.
  Future<void> start(
    WidgetTester tester, {
    Size size = const Size(1440, 900),
    double textScale = 1,
    Locale locale = const Locale('en'),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const SizedBox());
    await pumpItinerea(
      tester,
      database: database,
      systemLocale: locale,
      overrides: [routingProvider.overrideWithValue(routing)],
    );
  }

  /// From the trip to the home.
  Future<void> goHome(WidgetTester tester) async {
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.byType(TripScreen), findsNothing);
  }

  /// Opens S07 for a leg, over what is there.
  Future<void> openEditor(WidgetTester tester, {int index = 0}) async {
    final segment = (await (await trips()).segments(trip)).single;
    final of = await leg(index);
    final inTrip = find.byType(TripScreen).evaluate().isNotEmpty;
    unawaited(
      openEditRoute(
        tester.element(find.byType(inTrip ? TripScreen : TripsHomeScreen)),
        tripId: trip,
        dayId: day,
        leg: of,
        segment: segment,
        number: index + 1,
      ),
    );
    await _settle(tester);
    expect(_screen, findsOneWidget);
  }

  /// The drafts on the disk.
  Future<List<Map<String, Object?>>> drafts() async => [
    for (final row in await (database.select(
      database.metaRows,
    )..where((row) => row.name.like('routeDraft.%'))).get())
      (jsonDecode(row.value) as Map).cast<String, Object?>(),
  ];

  /// How many points each draft on the disk has.
  Future<List<int>> drafted() async => [
    for (final draft in await drafts()) (draft['waypoints']! as List).length,
  ];

  /// Changes the route of a leg to one of 50 minutes, in the app just started,
  /// and leaves it there.
  Future<void> change(WidgetTester tester, {int index = 0}) async {
    await start(tester);
    await openEditor(tester, index: index);
    await _bend(tester);
    routing.answer(50);
    await _settle(tester);
    expect(_estimate(tester), startsWith('≈ 50 min'));
  }

  /// The trip with a route of 40 minutes, changed and not saved.
  Future<void> leaveChanged(
    WidgetTester tester, {
    String from = 'Florence',
    String to = 'Siena',
  }) async {
    await createTrip(from: from, to: to);
    await saveRoute(40);
    await change(tester);
  }

  /// Closes the window; the function says what the app answered, if it did.
  AppExitResponse? Function() closeWindow(WidgetTester tester) {
    AppExitResponse? answer;
    unawaited(
      tester.binding.handleRequestAppExit().then((said) => answer = said),
    );
    return () => answer;
  }

  /// What is saved of the trip, and the changes to send to other devices.
  Future<List<Object?>> saved() async => [
    for (final row in await database.select(database.entityRows).get())
      row.toJson(),
    for (final row in await database.select(database.operationRows).get())
      row.toJson(),
  ];

  /// From now on nothing can be written.
  void fillDisk() => disk.answer = Completer<void>()
    ..future.ignore()
    ..completeError(diskFull);

  group('an app closed after a change', () {
    testWidgets('has not changed the trip; the home says so and "Resume" '
        'brings back points, preferences and route', (tester) async {
      await createTrip();
      await saveRoute(40);
      final before = await saved();
      await start(tester);
      await openEditor(tester);
      await _bend(tester);
      routing.answer(50);
      await _settle(tester);
      await _tap(tester, 'routeAvoidHighways');
      routing.answer(55);
      await _settle(tester);
      final points = _points(tester);
      expect(points, hasLength(1));
      // On the disk already: nothing depends on how the app closes.
      expect((await drafts()).single, containsPair('route', isNotNull));

      final asked = routing.calls.length;
      await start(tester);
      expect(await saved(), before);
      expect(find.text(_notice).hitTestable(), findsOneWidget);
      await _tap(tester, 'routeDraftResume');
      expect(find.text(_fromLastTime).hitTestable(), findsOneWidget);
      expect(_points(tester), points);
      expect(_estimate(tester), startsWith('≈ 55 min'));
      expect(
        tester
            .widget<FilterChip>(find.byKey(const Key('routeAvoidHighways')))
            .selected,
        isTrue,
      );
      expect(routing.calls, hasLength(asked));

      await _tap(tester, 'editRouteSave');
      expect(_screen, findsNothing);
      final now = await leg();
      expect(now.route!.durationMin, 55);
      expect(now.route!.waypoints, hasLength(1));
      expect(now.routeProfile!.avoidHighways, isTrue);
      // Nobody has the day open: its other routes are not asked for.
      expect(routing.calls, hasLength(asked));
    });

    testWidgets('while its route was calculated has the change, and '
        'calculates it again', (tester) async {
      await createTrip();
      await saveRoute(40);
      await start(tester);
      await openEditor(tester);
      await _bend(tester);
      final points = _points(tester);
      expect(await drafts(), [containsPair('route', null)]);

      await start(tester);
      expect(find.text(_notice), findsOneWidget);
      await _tap(tester, 'routeDraftResume');
      expect(_points(tester), points);
      expect(_estimate(tester), isNull);
      expect(routing.calls, hasLength(2));
      routing.answer(52);
      await _settle(tester);
      expect(_estimate(tester), startsWith('≈ 52 min'));
      expect(find.text(_fromLastTime), findsOneWidget);
    });

    testWidgets('finds it also when its leg is opened from the day', (
      tester,
    ) async {
      await leaveChanged(tester);
      final points = _points(tester);
      await start(tester);
      await tapKey(tester, 'trip-${trip.value}');
      await openEditor(tester);
      expect(find.text(_fromLastTime), findsOneWidget);
      expect(_points(tester), points);
    });

    testWidgets('says it in Italian too', (tester) async {
      await leaveChanged(tester);
      await start(tester, locale: const Locale('it'));
      expect(
        find.text('Florence → Siena: hai modifiche al percorso non salvate.'),
        findsOneWidget,
      );
      await _tap(tester, 'routeDraftResume');
      expect(
        find.text(
          "Modifiche non salvate dell'ultima volta. Il viaggio non è cambiato.",
        ),
        findsOneWidget,
      );
      expect(_undoSays(tester), 'Torna al percorso salvato');
    });
  });

  group('nothing is left to resume after', () {
    Future<void> leave(WidgetTester tester) async {
      await _tap(tester, 'closeEditRoute');
      expect(await drafts(), hasLength(1));
      await _tap(tester, 'editRouteLeave');
    }

    for (final (what, close) in [
      ('"Save"', (WidgetTester tester) => _tap(tester, 'editRouteSave')),
      (
        '"Save as alternative"',
        (WidgetTester tester) => _tap(tester, 'editRouteSaveAsPlan'),
      ),
      ('"Leave"', leave),
    ]) {
      testWidgets(what, (tester) async {
        await leaveChanged(tester);
        expect(await drafts(), hasLength(1));
        await close(tester);
        expect(_screen, findsNothing);
        expect(await drafts(), isEmpty);
        await start(tester);
        expect(find.text(_notice), findsNothing);
      });

      testWidgets('$what of changes resumed', (tester) async {
        await leaveChanged(tester);
        await start(tester);
        await _tap(tester, 'routeDraftResume');
        await close(tester);
        expect(_screen, findsNothing);
        expect(await drafts(), isEmpty);
        await tester.pumpAndSettle();
        expect(find.text(_notice), findsNothing);
      });
    }

    testWidgets('no change', (tester) async {
      await createTrip();
      await start(tester);
      await openEditor(tester);
      routing.answer(41);
      await _settle(tester);
      expect(await drafts(), isEmpty);
      await _tap(tester, 'closeEditRoute');
      expect(_screen, findsNothing);
      expect(await drafts(), isEmpty);
    });

    testWidgets('changes undone, or taken back by hand', (tester) async {
      await leaveChanged(tester);
      expect(await drafts(), hasLength(1));
      await _tap(tester, 'editRouteUndo');
      expect(await drafts(), isEmpty);

      await _bend(tester);
      expect(await drafts(), hasLength(1));
      await _tap(tester, 'editRouteWaypoint-0');
      await _tap(tester, 'editRouteRemoveWaypoint');
      expect(_enabled(tester, 'editRouteUndo'), isTrue);
      expect(await drafts(), isEmpty);
    });
  });

  /// Adds a plan of the leg, by car, and gives it back.
  Future<DayLeg> addPlan() async {
    final letter = await (await legs()).addPlan(
      tripId: trip,
      dayId: day,
      leg: await leg(),
      mode: LegMode.car,
    );
    final now = await leg();
    return [now, ...now.alternatives].singleWhere((one) => one.plan == letter);
  }

  group('the changes no longer fit after', () {
    Future<void> useOtherStop() async {
      final slot = (await leg()).to.slotId;
      final plan = await (await stops()).addPlan(
        tripId: trip,
        slotId: slot,
        name: 'Another Siena',
        place: const PlaceSnapshot(name: 'Siena', coordinates: _siena),
      );
      await (await stops()).setActivePlan(slot, plan);
    }

    Future<void> moveSiena() async => (await stops()).setPlace(
      (await leg()).to.stopId,
      const PlaceSnapshot(name: 'Siena', coordinates: _greve),
    );

    Future<void> goByMotorbike() async => (await legs()).setMode(
      tripId: trip,
      dayId: day,
      leg: await leg(),
      mode: LegMode.motorbike,
    );

    Future<void> avoidTollsOnLeg() async => (await legs()).setRouteProfile(
      tripId: trip,
      dayId: day,
      leg: await leg(),
      profile: const RouteProfile(avoidTolls: true),
    );

    Future<void> avoidTollsOnTrip() async => (await trips()).setRouteProfile(
      trip,
      const RouteProfile(avoidTolls: true),
    );

    Future<void> deletePlan() async {
      final a = (await leg()).legId!;
      await (await legs()).setActivePlan((await addPlan()).legId!);
      await (await legs()).deletePlan(a);
    }

    Future<void> stopInBetween() async {
      final slot = await (await stops()).addStop(
        tripId: trip,
        dayId: day,
        name: 'Greve',
        place: const PlaceSnapshot(name: 'Greve', coordinates: _greve),
      );
      await (await stops()).moveStop(slot, toDayId: day, toIndex: 1);
    }

    Future<void> deleteSiena() async =>
        (await stops()).deleteStop((await leg()).to.slotId);

    // With another one: the home has a list.
    Future<void> deleteTrip() async {
      await createEmptyTrip('Umbria');
      await (await store()).delete(trip);
    }

    for (final (what, happen, stays) in [
      ('another plan of a stop', useOtherStop, true),
      ('another place of a stop', moveSiena, true),
      ('another means', goByMotorbike, true),
      ('other preferences of the leg', avoidTollsOnLeg, true),
      ('other preferences of the trip', avoidTollsOnTrip, true),
      ('"Recalculate"', () => saveRoute(40), true),
      (
        'another route of the user',
        () => saveRoute(40, waypoints: [_greve]),
        true,
      ),
      ('its plan was deleted', deletePlan, true),
      ('a stop in between', stopInBetween, true),
      ('a stop was deleted', deleteSiena, false),
      ('the trip was deleted', deleteTrip, false),
    ]) {
      testWidgets(what, (tester) async {
        await leaveChanged(tester);
        await start(tester);
        expect(find.text(_notice), findsOneWidget);

        await happen();
        if (stays) {
          // Still on the disk, but not for this leg.
          await openEditor(tester);
          expect(await drafts(), hasLength(1));
          expect(find.text(_fromLastTime), findsNothing);
          expect(_enabled(tester, 'editRouteUndo'), isFalse);
        }
        await start(tester);
        expect(find.textContaining('unsaved changes'), findsNothing);
        expect(await drafts(), isEmpty);
      });
    }

    testWidgets('other preferences of the trip, but not if the leg has its '
        'own', (tester) async {
      await createTrip();
      await avoidTollsOnLeg();
      await saveRoute(40);
      await change(tester);
      await (await trips()).setRouteProfile(
        trip,
        const RouteProfile(avoidFerries: true),
      );
      await start(tester);
      expect(find.text(_notice), findsOneWidget);
    });

    testWidgets('other preferences of the trip, but only their route if the '
        'changes were to follow the trip', (tester) async {
      await createTrip();
      await avoidTollsOnLeg();
      await saveRoute(40);
      await start(tester);
      await openEditor(tester);
      // The leg follows the trip again.
      await _tap(tester, 'routePreferencesUseTrip');
      routing.answer(50);
      await _settle(tester);
      expect(await drafts(), [containsPair('route', isNotNull)]);
      await (await trips()).setRouteProfile(
        trip,
        const RouteProfile(avoidFerries: true),
      );

      await start(tester);
      await _tap(tester, 'routeDraftResume');
      expect(find.text(_fromLastTime), findsOneWidget);
      expect(_estimate(tester), isNull);
      expect(routing.calls.last.profile.avoidFerries, isTrue);
    });

    testWidgets('a stop was deleted, until "Restore" brings it back', (
      tester,
    ) async {
      await leaveChanged(tester);
      await start(tester);
      await tapKey(tester, 'trip-${trip.value}');
      await tapKey(tester, 'stop-${(await leg()).to.slotId.value}');
      await tapKey(tester, 'stopDelete');
      await goHome(tester);
      expect(find.byType(TripScreen), findsNothing);
      expect(find.text(_notice), findsNothing);

      await tester.tap(find.text('Restore'));
      await tester.pumpAndSettle();
      expect(find.text(_notice), findsOneWidget);
    });
  });

  testWidgets('a "Recalculate" asked before the changes, and answered while '
      'they are made, does not take them away', (tester) async {
    await createTrip();
    await saveRoute(40, calculated: DateTime.utc(2026, 1, 2, 10));
    await start(tester);
    await tapKey(tester, 'trip-${trip.value}');
    final DayLeg(:from, :to) = await leg();
    await tapKey(tester, 'leg-${from.slotId.value}-${to.slotId.value}');
    await _tap(tester, 'legRouteRecalculate');
    final recalculation = routing.calls.length - 1;
    await _tap(tester, 'legEditRoute');
    await _bend(tester);
    routing.answer(50);
    await _settle(tester);

    routing.answer(41, call: recalculation);
    await _settle(tester);
    expect((await leg()).route!.durationMin, 41);
    final points = _points(tester);

    await start(tester);
    expect(find.text(_notice), findsOneWidget);
    await _tap(tester, 'routeDraftResume');
    expect(_points(tester), points);
    expect(_estimate(tester), startsWith('≈ 50 min'));
    await _tap(tester, 'editRouteUndo');
    expect(_estimate(tester), startsWith('≈ 41 min'));
  });

  // A bug: the button went back to the route of before the answer.
  testWidgets('"Back to the saved route" goes to the answer of a "Recalculate" '
      'asked before the screen opened', (tester) async {
    await createTrip();
    await saveRoute(40, calculated: DateTime.utc(2026, 1, 2, 10));
    await change(tester);
    await start(tester);
    await tapKey(tester, 'trip-${trip.value}');
    final DayLeg(:from, :to) = await leg();
    await tapKey(tester, 'leg-${from.slotId.value}-${to.slotId.value}');
    await _tap(tester, 'legRouteRecalculate');
    final recalculation = routing.calls.length - 1;
    await _tap(tester, 'legEditRoute');
    expect(find.text(_fromLastTime), findsOneWidget);
    routing.answer(41, call: recalculation);
    await _settle(tester);
    expect(_estimate(tester), startsWith('≈ 50 min'));

    expect(_undoSays(tester), _toSaved);
    await _tap(tester, 'editRouteUndo');
    expect(_estimate(tester), startsWith('≈ 41 min'));
    expect(_enabled(tester, 'editRouteSave'), isFalse, reason: 'it is saved');
    expect(await drafts(), isEmpty);
  });

  group('a "Recalculate" stopped by the connection', () {
    /// Asks for it, for a route of 40 minutes too old, from the open day.
    Future<void> recalculate(WidgetTester tester) async {
      await start(tester);
      await tapKey(tester, 'trip-${trip.value}');
      final DayLeg(:from, :to) = await leg();
      await tapKey(tester, 'leg-${from.slotId.value}-${to.slotId.value}');
      await _tap(tester, 'legRouteRecalculate');
      routing.fail(_noConnection);
      await _settle(tester);
      expect((await leg()).route!.durationMin, 40);
    }

    testWidgets('and answered while the changes of another time are there '
        'leaves them, and "Back to the saved route" goes to the answer', (
      tester,
    ) async {
      await createTrip();
      await saveRoute(40, calculated: DateTime.utc(2026, 1, 2, 10));
      await change(tester);
      await recalculate(tester);
      await _tap(tester, 'legEditRoute');
      expect(find.text(_fromLastTime), findsOneWidget);
      final points = _points(tester);
      final asked = routing.calls.length;

      await background(tester, on: true);
      await background(tester, on: false);
      expect(routing.calls, hasLength(asked + 1));
      routing.answer(41);
      await _settle(tester);
      expect((await leg()).route!.durationMin, 41);
      expect(_points(tester), points);
      expect(_estimate(tester), startsWith('≈ 50 min'));
      expect(await drafted(), [1]);

      expect(_undoSays(tester), _toSaved);
      await _tap(tester, 'editRouteUndo');
      expect(_points(tester), isEmpty);
      expect(_estimate(tester), startsWith('≈ 41 min'));
    });

    for (final again in ['"Retry"', 'the return to the foreground']) {
      testWidgets('does not replace the route the user saves meanwhile, with '
          '$again', (tester) async {
        await createTrip();
        await saveRoute(40, calculated: DateTime.utc(2026, 1, 2, 10));
        await recalculate(tester);
        await _tap(tester, 'legEditRoute');
        await _bend(tester);
        routing.answer(50);
        await _settle(tester);
        await _tap(tester, 'editRouteSave');
        expect(_screen, findsNothing);
        final asked = routing.calls.length;

        if (again == '"Retry"') {
          await _tap(tester, 'dayRoutesRetry');
        } else {
          await background(tester, on: true);
          await background(tester, on: false);
        }
        expect(find.byKey(const Key('dayRoutesRetry')), findsNothing);
        expect(routing.calls, hasLength(asked));
        final route = (await leg()).route!;
        expect(route.durationMin, 50);
        expect(route.editedByUser, isTrue);
      });
    }

    // A bug: "Save" took it away also when it saved nothing.
    testWidgets('is asked again with "Retry" if the route of the user could '
        'not be saved', (tester) async {
      await createTrip();
      await saveRoute(40, calculated: DateTime.utc(2026, 1, 2, 10));
      await recalculate(tester);
      await _tap(tester, 'legEditRoute');
      await _bend(tester);
      routing.answer(50);
      await _settle(tester);
      await breakDisk(database);
      await _tap(tester, 'editRouteSave');
      expect(_screen, findsOneWidget);
      await repairDisk(database);
      await _tap(tester, 'closeEditRoute');
      await _tap(tester, 'editRouteLeave');
      expect(_screen, findsNothing);
      final asked = routing.calls.length;

      await _tap(tester, 'dayRoutesRetry');
      expect(routing.calls, hasLength(asked + 1));
      routing.answer(41);
      await _settle(tester);
      expect((await leg()).route!.durationMin, 41);
    });
  });

  testWidgets('the answer of a "Recalculate" that comes with the menu of a '
      'waypoint open leaves nothing to remove', (tester) async {
    await createTrip();
    await saveRoute(40, waypoints: [_greve]);
    await start(tester);
    await tapKey(tester, 'trip-${trip.value}');
    final DayLeg(:from, :to) = await leg();
    await tapKey(tester, 'leg-${from.slotId.value}-${to.slotId.value}');
    await _tap(tester, 'legRouteRecalculate');
    await _tap(tester, 'legEditRoute');
    await _tap(tester, 'editRouteWaypoint-0');
    routing.answer(41);
    await _settle(tester);
    expect(_points(tester), isEmpty);
    await _tap(tester, 'editRouteRemoveWaypoint');
    expect(tester.takeException(), isNull);
    expect(_enabled(tester, 'editRouteUndo'), isFalse);
  });

  // A bug: the home spoke of changes that were none.
  testWidgets('changes that lead to the answer of a "Recalculate" asked before '
      'them are none', (tester) async {
    await createTrip();
    await saveRoute(40, waypoints: [_greve]);
    await start(tester);
    await tapKey(tester, 'trip-${trip.value}');
    final DayLeg(:from, :to) = await leg();
    await tapKey(tester, 'leg-${from.slotId.value}-${to.slotId.value}');
    await _tap(tester, 'legRouteRecalculate');
    final recalculation = routing.calls.length - 1;
    await _tap(tester, 'legEditRoute');
    await _tap(tester, 'editRouteReset');
    expect(await drafted(), [0]);
    routing.answer(41, call: recalculation);
    await _settle(tester);
    expect((await leg()).route!.durationMin, 41);

    await start(tester);
    expect(find.text(_notice), findsNothing);
  });

  group('the changes to a plan of the leg', () {
    Future<void> nothing() async {}
    // Only its means: both plans are then without a route, and nothing but
    // their identifiers tells them apart.
    Future<void> chooseCar() async => (await legs()).setMode(
      tripId: trip,
      dayId: day,
      leg: await leg(),
      mode: LegMode.car,
    );

    for (final (how, save, saved) in [
      ('', () => saveRoute(40), true),
      (', if it had no route', chooseCar, true),
      (', if nothing was saved of the leg before', nothing, false),
    ]) {
      /// A point more on the only plan, A.
      Future<void> changeA(WidgetTester tester) async {
        await createTrip();
        await save();
        await start(tester);
        await openEditor(tester);
        await _bend(tester);
        expect(await drafted(), [1]);
        expect((await leg()).legId, saved ? isNotNull : isNull);
      }

      testWidgets('wait while another plan is in use$how', (tester) async {
        await changeA(tester);
        final b = (await addPlan()).legId!;
        final a = (await leg()).legId!;
        await (await legs()).setActivePlan(b);
        await start(tester);
        expect(find.text(_notice), findsNothing);
        await openEditor(tester);
        expect(find.text(_fromLastTime), findsNothing);
        expect(await drafts(), hasLength(1));

        await (await legs()).setActivePlan(a);
        await start(tester);
        expect(find.text(_notice), findsOneWidget);
        await _tap(tester, 'routeDraftResume');
        expect(find.text(_fromLastTime), findsOneWidget);
        expect(_points(tester), hasLength(1));
      });

      testWidgets('are not for a new plan with the same letter$how', (
        tester,
      ) async {
        await changeA(tester);
        await start(tester);
        expect(find.text(_notice), findsOneWidget);
        final b = (await addPlan()).legId!;
        final a = (await leg()).legId!;
        await (await legs()).setActivePlan(b);
        await (await legs()).deletePlan(a);
        final again = await addPlan();
        expect(again.plan, Plan.a);
        await (await legs()).setActivePlan(again.legId!);
        await openEditor(tester);
        expect(find.text(_fromLastTime), findsNothing);
        await start(tester);
        expect(find.text(_notice), findsNothing);
        expect(await drafts(), isEmpty);
      });
    }
  });

  // A bug: with the time each plan was created, the changes went to B.
  testWidgets('the changes to a leg never saved stay with its first plan, also '
      'if the clock goes back', (tester) async {
    await createTrip();
    await start(tester);
    await openEditor(tester);
    await _bend(tester);
    final a = await (await legs()).addPlan(
      tripId: trip,
      dayId: day,
      leg: await leg(),
      mode: LegMode.car,
      now: DateTime.now().add(const Duration(days: 1)),
    );
    expect(a, Plan.b, reason: 'the leg itself became A');
    final DayLeg(:legId, :alternatives) = await leg();
    await (await legs()).addPlan(
      tripId: trip,
      dayId: day,
      leg: await leg(),
      mode: LegMode.car,
      now: DateTime.now(),
    );
    final c = (await leg()).alternatives.singleWhere(
      (one) => one.plan == Plan.c,
    );
    expect(alternatives, hasLength(1));

    await (await legs()).setActivePlan(c.legId!);
    await start(tester);
    expect(find.text(_notice), findsNothing);
    await (await legs()).setActivePlan(legId!);
    await start(tester);
    expect(find.text(_notice), findsOneWidget);
  });

  group('without a good route when they were made, the changes', () {
    const avoidFerries = RouteProfile(avoidFerries: true);

    testWidgets('are good also once the app has calculated again the one '
        'outdated by the preferences', (tester) async {
      await createTrip();
      await saveRoute(40);
      await (await trips()).setRouteProfile(trip, avoidFerries);
      await start(tester);
      await openEditor(tester);
      routing.answer(41);
      await _settle(tester);
      await _bend(tester);
      routing.answer(50);
      await _settle(tester);
      await start(tester);
      expect(find.text(_notice), findsOneWidget);
      await _tap(tester, 'routeDraftResume');
      expect(_undoSays(tester), _undoAll, reason: 'the saved one is not good');

      await saveRoute(41, profile: avoidFerries);
      await start(tester);
      await _tap(tester, 'routeDraftResume');
      expect(_estimate(tester), startsWith('≈ 50 min'));
      expect(_undoSays(tester), _toSaved);
    });

    // A bug: the home spoke of changes that were none.
    testWidgets('are no longer there if they led to the one the app has then '
        'calculated', (tester) async {
      await createTrip();
      await saveRoute(40, waypoints: [_greve]);
      await (await legs()).setMode(
        tripId: trip,
        dayId: day,
        leg: await leg(),
        mode: LegMode.motorbike,
      );
      await start(tester);
      await openEditor(tester);
      expect(_points(tester), hasLength(1));
      await _tap(tester, 'editRouteReset');
      expect(await drafted(), [0]);
      await start(tester);
      expect(find.text(_notice), findsOneWidget);

      await saveRoute(41, mode: LegMode.motorbike);
      await start(tester);
      expect(find.text(_notice), findsNothing);
      expect(await drafts(), isEmpty);
    });
  });

  group('without a route when they were made, the changes', () {
    /// A point more, without a connection.
    Future<void> changeOffline(WidgetTester tester) async {
      await createTrip();
      await start(tester);
      await openEditor(tester);
      routing.fail(_noConnection);
      await _settle(tester);
      await _bend(tester);
      routing.fail(_noConnection);
      await _settle(tester);
      expect(await drafted(), [1]);
    }

    testWidgets('are good also once the app has calculated the proposed one, '
        'and go back to it', (tester) async {
      await changeOffline(tester);
      await start(tester);
      await tester.tap(find.byKey(Key('trip-${trip.value}')));
      await _settle(tester);
      routing.answer(40);
      await tester.pumpAndSettle();
      expect((await leg()).route!.durationMin, 40);
      await goHome(tester);
      expect(find.text(_notice), findsOneWidget);

      await start(tester);
      await _tap(tester, 'routeDraftResume');
      expect(find.text(_fromLastTime), findsOneWidget);
      expect(_points(tester), hasLength(1));
      routing.answer(50);
      await _settle(tester);
      expect(_undoSays(tester), _toSaved);
      await _tap(tester, 'editRouteUndo');
      expect(_points(tester), isEmpty);
      expect(_estimate(tester), startsWith('≈ 40 min'));
    });

    testWidgets('are good also if they are only the preferences', (
      tester,
    ) async {
      await createTrip();
      await start(tester);
      await openEditor(tester);
      routing.fail(_noConnection);
      await _settle(tester);
      await _tap(tester, 'routeAvoidHighways');
      routing.fail(_noConnection);
      await _settle(tester);
      await saveRoute(40);
      await start(tester);
      await _tap(tester, 'routeDraftResume');
      expect(find.text(_fromLastTime), findsOneWidget);
      expect(routing.calls.last.profile.avoidHighways, isTrue);
    });

    testWidgets('are no longer good once the user has saved one', (
      tester,
    ) async {
      await changeOffline(tester);
      await start(tester);
      expect(find.text(_notice), findsOneWidget);
      await saveRoute(40, waypoints: [_greve]);
      await openEditor(tester);
      expect(find.text(_fromLastTime), findsNothing);
      await start(tester);
      expect(find.text(_notice), findsNothing);
    });
  });

  testWidgets('a route saved ten days later keeps the day it was calculated', (
    tester,
  ) async {
    await leaveChanged(tester);
    final then = DateTime.now().toUtc().subtract(const Duration(days: 10));
    final row = await (database.select(
      database.metaRows,
    )..where((row) => row.name.like('routeDraft.%'))).getSingle();
    final draft = jsonDecode(row.value) as Map<String, Object?>;
    (draft['route']! as Map)['computedAt'] = then.toIso8601String();
    await database
        .update(database.metaRows)
        .replace(row.copyWith(value: jsonEncode(draft)));

    await start(tester);
    await _tap(tester, 'routeDraftResume');
    await _tap(tester, 'editRouteSave');
    final route = (await leg()).route!;
    expect(route.durationMin, 50);
    expect(route.computedAt, then);
    expect(route.provider, 'valhalla-fossgis');
  });

  group('a disk', () {
    testWidgets('that does not save the route keeps the changes', (
      tester,
    ) async {
      await leaveChanged(tester);
      final trip = await saved();
      final draft = (await drafts()).single;
      await breakDisk(database);
      await _tap(tester, 'editRouteSave');
      expect(_screen, findsOneWidget);
      expect((await drafts()).single, draft);
      expect(await saved(), trip);

      // The changes made after it are kept too.
      await _bend(tester, by: -60);
      expect(await drafted(), [2]);
      routing.answer(60);
      await _settle(tester);
      await repairDisk(database);
      await _tap(tester, 'editRouteSave');
      expect(_screen, findsNothing);
      expect(await drafts(), isEmpty);
      expect((await leg()).route!.durationMin, 60);
    });

    testWidgets('that does not take the changes away does not save the route '
        'either', (tester) async {
      await leaveChanged(tester);
      final trip = await saved();
      await database.customStatement(
        'CREATE TRIGGER stuck BEFORE DELETE ON meta_rows '
        "BEGIN SELECT RAISE(ABORT, 'disk full'); END",
      );
      await _tap(tester, 'editRouteSave');
      expect(_screen, findsOneWidget);
      expect(await saved(), trip);
      expect(await drafts(), hasLength(1));
    });

    testWidgets('that is slow has the last of two fast changes', (
      tester,
    ) async {
      await createTrip();
      await saveRoute(40);
      await start(tester);
      await openEditor(tester);
      final slow = disk.answer = Completer<void>();
      await _bend(tester);
      await _bend(tester, by: -60);
      expect(_points(tester), hasLength(2));
      disk.answer = null;
      slow.complete();
      await _settle(tester);
      expect(await drafted(), [2]);
    });
  });

  group('changes dropped that cannot be taken away', () {
    final mayComeBack = find.text(
      'The changes you dropped may come back the next time: they could not be '
      'removed from this device.',
    );

    testWidgets('are said to be there still by "Leave"', (tester) async {
      await leaveChanged(tester);
      fillDisk();
      await _tap(tester, 'closeEditRoute');
      await _tap(tester, 'editRouteLeave');
      expect(_screen, findsNothing);
      expect(mayComeBack, findsOneWidget);
      expect(await drafted(), [1]);
    });

    testWidgets('are not said to be changes not saved', (tester) async {
      await leaveChanged(tester);
      fillDisk();
      await _tap(tester, 'editRouteUndo');
      final answer = closeWindow(tester);
      await _settle(tester);
      expect(find.text('Leave without saving?'), findsOneWidget);
      expect(mayComeBack, findsOneWidget);
      await _tap(tester, 'editRouteStay');
      expect(answer(), AppExitResponse.cancel);

      // Once the disk has room again they go.
      disk.answer = null;
      await _tap(tester, 'closeEditRoute');
      expect(_screen, findsNothing);
      expect(mayComeBack, findsNothing);
      expect(await drafts(), isEmpty);
      // A bug: the home had looked for them just before.
      expect(find.text(_notice), findsNothing);
    });
  });

  group('an answer of the service that comes after', () {
    /// A change calculated, and another undone while it is calculated.
    Future<void> undoWhileCalculated(WidgetTester tester) async {
      await leaveChanged(tester);
      await _bend(tester, by: -60);
      await _tap(tester, 'editRouteUndo');
      expect(await drafted(), [1]);
    }

    testWidgets('"Save" does not bring the changes back', (tester) async {
      await undoWhileCalculated(tester);
      final slow = disk.answer = Completer<void>();
      await _tap(tester, 'editRouteSave');
      routing.answer(70);
      await _settle(tester);
      disk.answer = null;
      slow.complete();
      await _settle(tester);
      expect(_screen, findsNothing);
      expect(await drafts(), isEmpty);
    });

    testWidgets('"Leave" does not bring the changes back', (tester) async {
      await undoWhileCalculated(tester);
      await _tap(tester, 'closeEditRoute');
      final slow = disk.answer = Completer<void>();
      await _tap(tester, 'editRouteLeave');
      routing.answer(70);
      await _settle(tester);
      disk.answer = null;
      slow.complete();
      await _settle(tester);
      expect(_screen, findsNothing);
      expect(await drafts(), isEmpty);
    });
  });

  group('the window closed right after a change', () {
    final question = find.text('Leave without saving?');
    final ofRoute = find.textContaining(
      'Your changes to the route are not saved.',
    );
    final ofText = find.textContaining('What you wrote has not been saved.');

    /// S07 over the details of the first stop, named [name] by now.
    Future<void> openOverStop(WidgetTester tester, String name) async {
      await createTrip();
      await saveRoute(40);
      await start(tester);
      await tapKey(tester, 'trip-${trip.value}');
      await tapKey(tester, 'stop-${(await leg()).from.slotId.value}');
      await tester.enterText(find.byKey(const Key('stopName')), name);
      await openEditor(tester);
    }

    testWidgets('waits until it is on the disk, without asking', (
      tester,
    ) async {
      await createTrip();
      await saveRoute(40);
      await start(tester);
      await openEditor(tester);
      final slow = disk.answer = Completer<void>();
      await _bend(tester);
      final answer = closeWindow(tester);
      await tester.pump(const Duration(seconds: 1));
      expect(answer(), isNull);

      disk.answer = null;
      slow.complete();
      await _settle(tester);
      expect(question, findsNothing);
      expect(answer(), AppExitResponse.exit);
      expect(await drafted(), [1]);
      await start(tester);
      expect(find.text(_notice), findsOneWidget);
    });

    testWidgets('waits 3 seconds in all, for a text and for the route', (
      tester,
    ) async {
      await openOverStop(tester, 'Firenze');
      final stuck = disk.answer = Completer<void>();
      await _bend(tester);
      final answer = closeWindow(tester);
      await tester.pump(const Duration(milliseconds: 2900));
      expect(answer(), isNull);
      await tester.pump(const Duration(milliseconds: 200));
      expect(answer(), AppExitResponse.exit);
      expect(question, findsNothing);
      disk.answer = null;
      stuck.complete();
      await _settle(tester);
    });

    for (final withText in [false, true]) {
      testWidgets('asks if it cannot be written, and tries again'
          '${withText ? '; once, also for a text' : ''}', (tester) async {
        await openOverStop(tester, withText ? '' : 'Florence');
        fillDisk();
        await _bend(tester);
        routing.answer(50);
        await _settle(tester);
        // Not at every change.
        expect(ofRoute, findsNothing);
        expect(find.textContaining('could not be saved'), findsNothing);

        var answer = closeWindow(tester);
        await _settle(tester);
        expect(question, findsOneWidget);
        expect(ofRoute, findsOneWidget);
        expect(ofText, withText ? findsOneWidget : findsNothing);
        await _tap(tester, 'editRouteStay');
        expect(answer(), AppExitResponse.cancel);
        expect(_points(tester), hasLength(1));

        answer = closeWindow(tester);
        await _settle(tester);
        await _tap(tester, 'editRouteLeave');
        expect(answer(), AppExitResponse.exit);

        // The disk has room again.
        disk.answer = null;
        answer = closeWindow(tester);
        await _settle(tester);
        expect(question, findsNothing);
        expect(answer(), AppExitResponse.exit);
        expect(await drafted(), [1]);
      });
    }

    testWidgets('keeps the changes that are on the disk, if those after them '
        'cannot be written', (tester) async {
      await leaveChanged(tester);
      fillDisk();
      await _bend(tester, by: -60);
      final answer = closeWindow(tester);
      await _settle(tester);
      await _tap(tester, 'editRouteLeave');
      expect(answer(), AppExitResponse.exit);
      expect(await drafted(), [1]);
    });
  });

  group('the home', () {
    const ofSiena = 'Siena → Arezzo: you have unsaved changes to the route.';

    testWidgets('speaks of the last changes that still fit', (tester) async {
      await createTrip(then: [('Arezzo', _arezzo)]);
      await saveRoute(40);
      await saveRoute(45, index: 1);
      await change(tester);
      await change(tester, index: 1);
      await start(tester);
      expect(find.text(ofSiena), findsOneWidget);
      expect(find.text(_notice), findsNothing);

      // The first ones, changed again, are now the last.
      await openEditor(tester);
      await _bend(tester, by: -60);
      await start(tester);
      expect(find.text(_notice), findsOneWidget);
      expect(find.text(ofSiena), findsNothing);

      await saveRoute(41);
      await start(tester);
      expect(find.text(ofSiena), findsOneWidget);
      expect(find.text(_notice), findsNothing);
      expect(await drafts(), hasLength(1));
    });

    testWidgets('saves the changes resumed without calculating the rest of the '
        'day, which is not open', (tester) async {
      await createTrip(then: [('Arezzo', _arezzo)]);
      await saveRoute(40);
      await change(tester);
      await start(tester);
      final asked = routing.calls.length;

      await _tap(tester, 'routeDraftResume');
      await _tap(tester, 'editRouteSave');
      expect(_screen, findsNothing);
      expect((await leg()).route!.durationMin, 50);
      expect((await leg(1)).route, isNull);
      expect(routing.calls, hasLength(asked));

      // Once its trip is open, the day does.
      await tester.tap(find.byKey(Key('trip-${trip.value}')));
      await _settle(tester);
      expect(routing.calls, hasLength(asked + 1));
    });

    testWidgets('says it until it is closed, and again at the next start', (
      tester,
    ) async {
      await leaveChanged(tester);
      await start(tester);
      await tapKey(tester, 'trip-${trip.value}');
      await goHome(tester);
      expect(find.text(_notice), findsOneWidget);

      await tapKey(tester, 'routeDraftClose');
      expect(find.text(_notice), findsNothing);
      await tapKey(tester, 'trip-${trip.value}');
      await goHome(tester);
      expect(find.text(_notice), findsNothing);

      await start(tester);
      expect(find.text(_notice), findsOneWidget);
    });

    testWidgets('says nothing, and takes nothing away, if the trip cannot be '
        'read', (tester) async {
      await leaveChanged(tester);
      final segments = await (database.select(
        database.entityRows,
      )..where((row) => row.entity.equals('Segment'))).get();
      await (database.delete(
        database.entityRows,
      )..where((row) => row.entity.equals('Segment'))).go();
      await start(tester);
      expect(find.byKey(Key('trip-${trip.value}')), findsOneWidget);
      expect(find.text(_notice), findsNothing);

      for (final row in segments) {
        await database.into(database.entityRows).insert(row);
      }
      await start(tester);
      expect(find.text(_notice), findsOneWidget);
    });

    testWidgets('speaks of those of a trip also if another trip cannot be '
        'read', (tester) async {
      await leaveChanged(tester);
      final good = trip;
      await leaveChanged(tester);
      await (database.delete(database.entityRows)..where(
            (row) =>
                row.entity.equals('Segment') & row.tripId.equals(trip.value),
          ))
          .go();
      await start(tester);
      expect(find.text(_notice), findsOneWidget);
      await _tap(tester, 'routeDraftResume');
      expect(tester.widget<EditRouteScreen>(_screen).tripId, good);
      expect(await drafts(), hasLength(2));
    });

    testWidgets('opens with changes that cannot be read, and finds those that '
        'can', (tester) async {
      await leaveChanged(tester);
      final good = (await drafts()).single;
      for (final (index, value) in [
        'not JSON',
        '[]',
        '{}',
        jsonEncode({...good, 'waypoints': 'none'}),
        jsonEncode({...good, 'route': <String, Object?>{}}),
        jsonEncode({...good, 'leg': 3}),
      ].indexed) {
        await database
            .into(database.metaRows)
            .insert(
              MetaRowsCompanion.insert(name: 'routeDraft.$index', value: value),
            );
      }
      await start(tester);
      expect(tester.takeException(), isNull);
      expect(find.text(_notice), findsOneWidget);
      await _tap(tester, 'routeDraftResume');
      expect(_points(tester), hasLength(1));
    });

    testWidgets('has room for it with system text at 200% on a small phone', (
      tester,
    ) async {
      await leaveChanged(tester);
      await start(tester, size: const Size(320, 568), textScale: 2);
      expect(tester.takeException(), isNull);
      for (final key in ['routeDraftResume', 'routeDraftClose']) {
        await tester.ensureVisible(find.byKey(Key(key)));
        await tester.pumpAndSettle();
        expect(find.byKey(Key(key)).hitTestable(), findsOneWidget);
      }
      await tapKey(tester, 'routeDraftResume');
      expect(tester.takeException(), isNull);
      expect(_undoSays(tester), _toSaved);
    });

    testWidgets('has room for it, and for the changes resumed, with system '
        'text at 200% on a phone on its side and long names', (tester) async {
      await leaveChanged(
        tester,
        from: 'Basilica di San Francesco e Sacro Convento, con il museo',
        to: 'Santuario della Madonna di Montenero, terrazza panoramica',
      );
      await start(tester, size: const Size(740, 360), textScale: 2);
      Future<void> reach(String key) async {
        await tester.ensureVisible(find.byKey(Key(key)));
        await tester.pumpAndSettle();
        expect(find.byKey(Key(key)).hitTestable(), findsOneWidget, reason: key);
        expect(tester.takeException(), isNull, reason: key);
      }

      await reach('routeDraftClose');
      await reach('routeDraftResume');
      await tapKey(tester, 'routeDraftResume');
      expect(tester.takeException(), isNull);
      expect(find.text(_fromLastTime), findsOneWidget);
      for (final key in [
        'closeEditRoute',
        'editRouteEstimate',
        'routeAvoidHighways',
        'editRouteSaveAsPlan',
        'editRouteSave',
        'editRouteUndo',
      ]) {
        await reach(key);
      }
      expect(_undoSays(tester), _toSaved);
      await tapKey(tester, 'editRouteUndo');
      expect(_estimate(tester), startsWith('≈ 40 min'));
    });
  });

  group('the button that undoes', () {
    testWidgets('goes back to the saved route from the changes resumed', (
      tester,
    ) async {
      await leaveChanged(tester);
      expect(_undoSays(tester), _undo);
      await start(tester);
      await _tap(tester, 'routeDraftResume');
      expect(_undoSays(tester), _toSaved);

      await _bend(tester, by: -60);
      expect(_undoSays(tester), _undo);
      expect(find.text(_fromLastTime), findsNothing);
      await _tap(tester, 'editRouteUndo');
      expect(_undoSays(tester), _toSaved);
      expect(find.text(_fromLastTime), findsOneWidget);
      expect(_points(tester), hasLength(1));

      await _tap(tester, 'editRouteUndo');
      expect(_points(tester), isEmpty);
      expect(_estimate(tester), startsWith('≈ 40 min'));
      expect(_undoSays(tester), _undo);
      expect(_enabled(tester, 'editRouteUndo'), isFalse);
      expect(find.text(_fromLastTime), findsNothing);
      expect(await drafts(), isEmpty);
    });

    testWidgets('does not speak of a saved route if there is none', (
      tester,
    ) async {
      await createTrip();
      await start(tester);
      await openEditor(tester);
      routing.answer(40);
      await _settle(tester);
      await _bend(tester);
      routing.answer(50);
      await _settle(tester);
      expect(_undoSays(tester), _undo);

      await start(tester);
      await _tap(tester, 'routeDraftResume');
      expect(_undoSays(tester), _undoAll);
      await _tap(tester, 'editRouteUndo');
      expect(_points(tester), isEmpty);
      expect(await drafts(), isEmpty);
    });
  });

  testWidgets('in the background and back nothing changes, and nothing is to '
      'be sent', (tester) async {
    await createTrip();
    await saveRoute(40);
    final before = await saved();
    await start(tester);
    await openEditor(tester);
    await _bend(tester);
    routing.answer(50);
    await _settle(tester);
    final points = _points(tester);
    final draft = (await drafts()).single;
    await background(tester, on: true);
    await background(tester, on: false);
    expect(_points(tester), points);
    expect(_undoSays(tester), _undo);
    expect(find.text(_fromLastTime), findsNothing);
    expect((await drafts()).single, draft);
    expect(await saved(), before);
  });
}
