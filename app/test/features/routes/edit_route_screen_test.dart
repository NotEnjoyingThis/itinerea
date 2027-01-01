// SPDX-License-Identifier: GPL-3.0-or-later

// The screen that edits the route of a leg (S07, F1.5), over the screen of
// its trip: on a real database in memory, with a routing service that
// answers when the test says so. Never the network.

import 'dart:async';
import 'dart:ui' show AppExitResponse;

import 'package:drift/drift.dart' show ApplyInterceptor;
import 'package:drift/native.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:itinerea/core/database/data_database.dart';
import 'package:itinerea/core/database/entity_store.dart';
import 'package:itinerea/core/models/ids.dart';
import 'package:itinerea/core/models/place.dart';
import 'package:itinerea/core/models/route.dart' hide Route;
import 'package:itinerea/core/models/stop.dart';
import 'package:itinerea/core/models/trip.dart';
import 'package:itinerea/core/net/http_transport.dart';
import 'package:itinerea/core/net/throttle.dart';
import 'package:itinerea/core/providers/providers.dart';
import 'package:itinerea/core/providers/service_providers.dart';
import 'package:itinerea/core/providers/valhalla_routing.dart';
import 'package:itinerea/features/day/leg_repository.dart';
import 'package:itinerea/features/day/stop_repository.dart';
import 'package:itinerea/features/map/trip_map.dart';
import 'package:itinerea/features/routes/edit_route_screen.dart';
import 'package:itinerea/features/trips/trip_plan.dart';
import 'package:itinerea/features/trips/trip_repository.dart';
import 'package:itinerea/features/trips/trip_screen.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/fake_routing.dart';
import '../../support/fake_transport.dart';
import '../../support/test_app.dart';
import '../../support/valhalla_samples.dart';

const _phone = Size(390, 844);
const _desktop = Size(1440, 900);

const _florence = Coordinates(lat: 43.7696, lon: 11.2558);
const _siena = Coordinates(lat: 43.3188, lon: 11.3308);
const _greve = Coordinates(lat: 43.5839, lon: 11.3176);
const _radda = Coordinates(lat: 43.4867, lon: 11.3745);
const _arezzo = Coordinates(lat: 43.4633, lon: 11.8796);

/// Lets the screen do what it can. While a route is calculated its spinner
/// never stops: `pumpAndSettle` would wait for ever.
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

/// Taps the map, and waits longer than the pause of a double tap.
Future<void> _tapMap(WidgetTester tester, Offset at) async {
  await tester.tapAt(at);
  await _settle(tester);
}

/// Drags what [finder] finds by [by], in two moves.
Future<void> _drag(
  WidgetTester tester,
  Finder finder,
  Offset by, {
  PointerDeviceKind kind = PointerDeviceKind.touch,
}) async {
  final gesture = await tester.startGesture(
    tester.getCenter(finder),
    kind: kind,
  );
  for (var i = 0; i < 2; i++) {
    await gesture.moveBy(by / 2);
    await tester.pump();
  }
  await gesture.up();
  await _settle(tester);
}

Finder _handle(int index) => find.byKey(Key('editRouteHandle-$index'));

Finder _waypoint(int index) => find.byKey(Key('editRouteWaypoint-$index'));

final Finder _passHere = find.byKey(const Key('editRoutePassHere'));

final Finder _screen = find.byType(EditRouteScreen);

/// The waypoints the user sees.
List<Coordinates> _waypoints(WidgetTester tester) =>
    tester.widget<EditRouteMap>(find.byType(EditRouteMap)).step.waypoints;

/// The figures of the route the user sees; null without a route.
String? _estimate(WidgetTester tester) => tester
    .widgetList<Text>(find.byKey(const Key('editRouteEstimate')))
    .firstOrNull
    ?.data;

bool _enabled(WidgetTester tester, String key) =>
    tester.widget<ButtonStyleButton>(find.byKey(Key(key))).enabled;

MapCamera _camera(WidgetTester tester) =>
    tester.widget<FlutterMap>(find.byType(FlutterMap)).mapController!.camera;

/// Where [point] is on the screen.
Offset _onScreen(WidgetTester tester, Coordinates point) =>
    tester.getTopLeft(find.byType(FlutterMap)) +
    _camera(tester).latLngToScreenOffset(LatLng(point.lat, point.lon));

Matcher _about(Offset at) => offsetMoreOrLessEquals(at, epsilon: 1);

List<(double, double)> _latLon(List<Coordinates> points) => [
  for (final point in points) (point.lat, point.lon),
];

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

  /// A roadtrip of one day from Florence to Siena, and on to [then].
  Future<void> createTrip({
    VehicleKind vehicle = VehicleKind.car,
    List<(String, Coordinates)> then = const [],
  }) async {
    final store = await EntityStore.open(database);
    final trips = TripRepository(store);
    trip = await trips.createTrip(
      TripDraft(
        type: SegmentType.roadtrip,
        vehicleKind: vehicle,
        name: 'Toscana',
        dayCount: 1,
        timezone: 'Europe/Rome',
        currency: 'EUR',
      ),
    );
    day = (await trips.days(trip)).first.id;
    final stops = StopRepository(store);
    for (final (name, at) in [
      ('Florence', _florence),
      ('Siena', _siena),
      ...then,
    ]) {
      await stops.addStop(
        tripId: trip,
        dayId: day,
        name: name,
        place: PlaceSnapshot(name: name, coordinates: at),
      );
    }
  }

  /// The first leg as saved.
  Future<DayLeg> storedLeg() async {
    final store = await EntityStore.open(database);
    final stops = await StopRepository(store).stopsOfDay(day);
    return (await LegRepository(store).legsOfDay(day, stops)).first;
  }

  Future<LegRepository> legs() async =>
      LegRepository(await EntityStore.open(database));

  /// Saves for the first leg a route of [minutes] through [waypoints].
  Future<void> saveRoute(
    int minutes, {
    List<Coordinates> waypoints = const [],
    LegMode mode = LegMode.car,
    String geometry = florenceSienaLine,
    DateTime? at,
  }) async {
    final leg = await storedLeg();
    await (await legs()).saveEditedRoute(
      tripId: trip,
      dayId: day,
      leg: leg,
      profile: null,
      route: leg.routeOf(
        RouteCalculation(
          geometry: geometry,
          durationMin: minutes,
          distanceM: minutes * 1000,
        ),
        mode: mode,
        provider: 'valhalla-fossgis',
        now: at ?? DateTime.now(),
        waypoints: waypoints,
      ),
    );
  }

  /// Starts the app on a window of [size], with the trip open.
  Future<void> openTrip(
    WidgetTester tester, {
    Size size = _desktop,
    Brightness brightness = Brightness.light,
    double textScale = 1,
    Locale locale = const Locale('en'),
    RoutingProvider? service,
    Future<BaseMap> Function(MapLook look)? baseMap,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.view.reset);
    await pumpItinerea(
      tester,
      database: database,
      systemBrightness: brightness,
      systemLocale: locale,
      baseMap: baseMap,
      overrides: [routingProvider.overrideWithValue(service ?? routing)],
    );
    await tapKey(tester, 'trip-${trip.value}');
  }

  /// Opens S07 for the first leg, over the trip.
  Future<void> openEditor(WidgetTester tester) async {
    final trips = TripRepository(await EntityStore.open(database));
    unawaited(
      openEditRoute(
        tester.element(find.byType(TripScreen)),
        tripId: trip,
        dayId: day,
        leg: await storedLeg(),
        segment: (await trips.segments(trip)).single,
        number: 1,
      ),
    );
    await _settle(tester);
    expect(_screen, findsOneWidget);
  }

  /// The trip with a saved route of 40 minutes through [waypoints], and S07
  /// open on it.
  Future<void> openSaved(
    WidgetTester tester, {
    List<Coordinates> waypoints = const [],
    Size size = _desktop,
    Future<BaseMap> Function(MapLook look)? baseMap,
  }) async {
    await createTrip();
    await saveRoute(40, waypoints: waypoints);
    await openTrip(tester, size: size, baseMap: baseMap);
    await openEditor(tester);
  }

  testWidgets(
    'a route dated in the future says that its date is unknown (T4)',
    (tester) async {
      await createTrip();
      await saveRoute(40, at: DateTime.now().add(const Duration(days: 400)));
      await openTrip(tester);
      await openEditor(tester);

      expect(
        find.descendant(
          of: _screen,
          matching: find.text(
            'Estimate by Valhalla (FOSSGIS), calculation date unknown',
          ),
        ),
        findsOneWidget,
      );
      expect(find.textContaining('calculated on'), findsNothing);
    },
  );

  testWidgets('the whole route shows again when the window changes size, '
      'unless the user has moved the map', (tester) async {
    await openSaved(tester, size: const Size(800, 1000));
    void expectWhole() {
      final map = tester.getRect(find.byType(FlutterMap));
      for (final point in [_florence, _siena]) {
        expect(map.deflate(16).contains(_onScreen(tester, point)), isTrue);
      }
    }

    expectWhole();
    final before = _camera(tester).zoom;
    tester.view.physicalSize = const Size(1000, 420);
    await _settle(tester);
    expectWhole();
    expect(_camera(tester).zoom, lessThan(before - 1));

    await _tap(tester, 'mapZoomIn');
    final left = _camera(tester);
    tester.view.physicalSize = const Size(800, 1000);
    await _settle(tester);
    expect(_camera(tester).zoom, left.zoom);
    expect(_camera(tester).center, left.center);

    await _tap(tester, 'mapFrame');
    tester.view.physicalSize = const Size(1000, 420);
    await _settle(tester);
    expectWhole();
  });

  testWidgets('on a low map the route takes the height there is', (
    tester,
  ) async {
    await openSaved(tester, size: const Size(500, 450));
    final height = tester.getSize(find.byType(FlutterMap)).height;
    expect(height, lessThan(276));
    expect(
      _onScreen(tester, _siena).dy - _onScreen(tester, _florence).dy,
      greaterThan(height - 40),
    );
  });

  testWidgets('"Offline" comes and goes without moving the map', (
    tester,
  ) async {
    final offline = ValueNotifier(false);
    addTearDown(offline.dispose);
    await openSaved(
      tester,
      size: const Size(411, 914),
      baseMap: (_) async => BaseMap(
        layer: const SizedBox.shrink(),
        offline: offline,
        attribution: '',
      ),
    );
    final before = _camera(tester);
    for (final (value, labels) in [
      (true, findsOneWidget),
      (false, findsNothing),
    ]) {
      offline.value = value;
      await _settle(tester);
      expect(find.byKey(const Key('mapOffline')), labels);
      await _tap(tester, 'mapFrame');
      expect(_camera(tester).zoom, closeTo(before.zoom, 1e-6));
      expect(_camera(tester).center, before.center);
    }
  });

  // A bug: the tiles stayed those of the view from before.
  testWidgets('with the tiles of the new view', (tester) async {
    await openSaved(
      tester,
      size: const Size(800, 1000),
      baseMap: (_) async => tiledBaseMap(),
    );
    expectTiled(tester);

    for (final size in const [Size(1000, 420), Size(800, 1000)]) {
      tester.view.physicalSize = size;
      await _settle(tester);
      expectTiled(tester);
    }
  });

  testWidgets('offline over the map of the trip: one check whether the network '
      'is back, not two; then "Offline" goes from both', (tester) async {
    final transport = FakeTransport.offline();
    final label = find.byKey(const Key('mapOffline'), skipOffstage: false);
    await createTrip();
    await saveRoute(40);
    await openTrip(tester, baseMap: (_) => offlineBaseMap(transport));
    await openEditor(tester);
    expect(label, findsNWidgets(2));

    transport.requests.clear();
    await tester.pump(const Duration(seconds: 15));
    await _settle(tester);
    expect(transport.requests, hasLength(1));

    transport.handler = (_) => jsonAnswer(const {});
    await tester.pump(const Duration(seconds: 30));
    await _settle(tester);
    expect(transport.requests, hasLength(2));
    expect(label, findsNothing);
  });

  testWidgets('takes no touch while it saves, then closes', (tester) async {
    await openSaved(tester, waypoints: [_greve]);
    await _drag(tester, _handle(0), const Offset(80, 0));
    routing.answer(50);
    await _settle(tester);
    final waypoints = _waypoints(tester);
    final answer = disk.answer = Completer<void>();
    await _tap(tester, 'editRouteSave');

    await tester.tap(_waypoint(0), warnIfMissed: false);
    await _settle(tester);
    expect(find.byKey(const Key('editRouteRemoveWaypoint')), findsNothing);
    await tester.tap(
      find.byKey(const Key('editRouteUndo')),
      warnIfMissed: false,
    );
    await _settle(tester);
    expect(_waypoints(tester), waypoints);

    answer.complete();
    await _settle(tester);
    expect(_screen, findsNothing);
    expect(find.byType(TripScreen), findsOneWidget);
  });

  group('the window that closes', () {
    final question = find.text('Leave without saving?');
    AppExitResponse? answer;

    /// The route changed, over the details of the stop with [name]: without
    /// one it cannot be saved.
    Future<void> openChanged(WidgetTester tester, {String name = ''}) async {
      answer = null;
      await createTrip();
      await saveRoute(40);
      await openTrip(tester);
      final stops = StopRepository(await EntityStore.open(database));
      final stop = (await stops.stopsOfDay(day)).first;
      await tapKey(tester, 'stop-${stop.slotId.value}');
      await tester.enterText(find.byKey(const Key('stopName')), name);
      await openEditor(tester);
      await _drag(tester, _handle(0), const Offset(80, 0));
      routing.answer(50);
      await _settle(tester);
    }

    Future<void> closeWindow(WidgetTester tester) async {
      unawaited(
        tester.binding.handleRequestAppExit().then((said) => answer = said),
      );
      await _settle(tester);
    }

    for (final asPlan in [false, true]) {
      testWidgets('asks over the screen that saves${asPlan ? ' a plan' : ''}, '
          'and that closes', (tester) async {
        await openChanged(tester);
        final saved = disk.answer = Completer<void>();
        await _tap(tester, asPlan ? 'editRouteSaveAsPlan' : 'editRouteSave');
        await closeWindow(tester);
        expect(question, findsOneWidget);

        saved.complete();
        await _settle(tester);
        expect(tester.takeException(), isNull);
        expect(question, findsOneWidget);
        expect(_screen, findsNothing);
        await _tap(tester, 'editRouteStay');

        expect(answer, AppExitResponse.cancel);
        expect(find.byType(TripScreen), findsOneWidget);
        expect(
          find.text('Saved as plan B'),
          asPlan ? findsOneWidget : findsNothing,
        );
        final leg = await storedLeg();
        final route = asPlan ? leg.alternatives.single.route : leg.route;
        expect(route!.durationMin, 50);
      });
    }

    for (final name in ['', 'Florence']) {
      testWidgets('waits for the answer to the question of the screen, over a '
          'stop named "$name"', (tester) async {
        await openChanged(tester, name: name);
        await _tap(tester, 'closeEditRoute');
        expect(question, findsOneWidget);

        await closeWindow(tester);
        expect(question, findsOneWidget);
        expect(answer, AppExitResponse.cancel);
        await _tap(tester, 'editRouteLeave');
        expect(question, findsNothing);
        expect(_screen, findsNothing);
        expect(find.byType(TripScreen), findsOneWidget);
      });
    }
  });

  testWidgets('can be left after a mistake of the app while it saves', (
    tester,
  ) async {
    final mistake = StateError('A mistake');
    await openSaved(tester);
    await _drag(tester, _handle(0), const Offset(80, 0));
    routing.answer(50);
    await _settle(tester);
    final answer = disk.answer = Completer<void>();
    await _tap(tester, 'editRouteSave');
    // Only of that save: the changes are still kept as a draft.
    disk.answer = null;
    answer.completeError(mistake);
    await _settle(tester);

    expect(tester.takeException(), mistake);
    expect(
      find.text('The change could not be saved. Try again.').hitTestable(),
      findsOneWidget,
    );
    expect(_enabled(tester, 'editRouteSave'), isTrue);
    await _tap(tester, 'closeEditRoute');
    await _tap(tester, 'editRouteLeave');
    expect(_screen, findsNothing);
  });

  group('opens', () {
    testWidgets('with the saved route and its points, without asking '
        'anything', (tester) async {
      await openSaved(tester, waypoints: [_greve]);

      expect(routing.calls, isEmpty);
      expect(_estimate(tester), '≈ 40 min · 40 km');
      expect(_latLon(_waypoints(tester)), _latLon([_greve]));
      expect(find.text('1 waypoint'), findsOneWidget);
      // Nothing to save, nothing to undo.
      expect(_enabled(tester, 'editRouteSave'), isFalse);
      expect(_enabled(tester, 'editRouteUndo'), isFalse);
      // The whole route is framed, clear of the controls.
      final map = tester.getRect(find.byType(EditRouteMap));
      for (final stop in [_florence, _siena]) {
        expect(map.deflate(30).contains(_onScreen(tester, stop)), isTrue);
      }
    });

    testWidgets('a few metres of the route are never "0 m"', (tester) async {
      await createTrip();
      await saveRoute(40, geometry: 'damaged');
      await openTrip(tester);
      await openEditor(tester);
      routing.answer(42, unpaved: 4);
      await _settle(tester);

      expect(find.text('4 m unpaved').hitTestable(), findsOneWidget);
    });

    testWidgets('without a route, or with one that cannot be read, it asks '
        'for it', (tester) async {
      await createTrip();
      await saveRoute(40, geometry: 'damaged');
      await openTrip(tester);
      await openEditor(tester);

      expect(routing.calls, hasLength(1));
      expect(find.text('Calculating the route…'), findsOneWidget);
      expect(_enabled(tester, 'editRouteSave'), isFalse);

      routing.answer(42);
      await _settle(tester);
      expect(_estimate(tester), startsWith('≈ 42 min'));
      expect(_enabled(tester, 'editRouteSave'), isTrue);
    });

    testWidgets('with a route edited for another means, it keeps the points '
        'and asks again through them', (tester) async {
      await createTrip();
      await saveRoute(40, waypoints: [_greve], mode: LegMode.bike);
      await openTrip(tester);
      // The day never replaces a route edited by hand.
      expect(routing.calls, isEmpty);

      await openEditor(tester);
      expect(routing.calls.single.mode, LegMode.car);
      expect(_latLon(routing.calls.single.waypoints), _latLon([_greve]));
      expect(_estimate(tester), isNull);
    });
  });

  group('dragging', () {
    for (final kind in [PointerDeviceKind.touch, PointerDeviceKind.mouse]) {
      testWidgets('the route becomes a point where it is let go, and is asked '
          'only then (${kind.name})', (tester) async {
        await openSaved(tester);
        final from = tester.getCenter(_handle(0));
        final before = _camera(tester);

        final gesture = await tester.startGesture(from, kind: kind);
        for (var i = 0; i < 4; i++) {
          await gesture.moveBy(const Offset(20, 10));
          await tester.pump();
        }
        expect(routing.calls, isEmpty);
        expect(_waypoints(tester), isEmpty);

        await gesture.up();
        await _settle(tester);
        final point = _waypoints(tester).single;
        expect(_onScreen(tester, point), _about(from + const Offset(80, 40)));
        expect(_latLon(routing.calls.single.waypoints), _latLon([point]));
        // The map stayed where it was.
        expect(_camera(tester).center, before.center);
        expect(_camera(tester).zoom, before.zoom);

        routing.answer(50);
        await _settle(tester);
        expect(_estimate(tester), startsWith('≈ 50 min'));
        expect(routing.calls, hasLength(1));
      });
    }

    testWidgets('a point moves, in its place among the others', (tester) async {
      await openSaved(tester, waypoints: [_greve, _radda]);
      final from = tester.getCenter(_waypoint(0));

      await _drag(tester, _waypoint(0), const Offset(-60, 30));

      final [moved, other] = _waypoints(tester);
      expect(_onScreen(tester, moved), _about(from + const Offset(-60, 30)));
      expect(_latLon([other]), _latLon([_radda]));
      expect(routing.calls, hasLength(1));
    });

    testWidgets('interrupted by the system, it changes nothing', (
      tester,
    ) async {
      await openSaved(tester);

      final gesture = await tester.startGesture(tester.getCenter(_handle(0)));
      await gesture.moveBy(const Offset(80, 0));
      await tester.pump();
      await gesture.cancel();
      await _settle(tester);

      expect(_waypoints(tester), isEmpty);
      expect(routing.calls, isEmpty);
      expect(_handle(0), findsOneWidget);
    });

    testWidgets('a second finger does not drag another point', (tester) async {
      await openSaved(tester, waypoints: [_greve]);

      final first = await tester.startGesture(tester.getCenter(_waypoint(0)));
      final second = await tester.startGesture(
        tester.getCenter(_handle(1)),
        pointer: 7,
      );
      await second.moveBy(const Offset(80, 0));
      await tester.pump();
      await second.up();
      await first.up();
      await _settle(tester);

      expect(_waypoints(tester), hasLength(1));
      expect(routing.calls, isEmpty);
    });

    testWidgets('changes made during a request: then only the last one is '
        'asked', (tester) async {
      await openSaved(tester);

      await _drag(tester, _handle(0), const Offset(80, 0));
      await _drag(tester, _waypoint(0), const Offset(0, 40));
      await _drag(tester, _waypoint(0), const Offset(0, 40));
      expect(routing.calls, hasLength(1));

      routing.answer(50);
      await _settle(tester);
      expect(routing.calls, hasLength(2));
      expect(
        _latLon(routing.calls.last.waypoints),
        _latLon(_waypoints(tester)),
      );
      expect(_estimate(tester), isNull);

      routing.answer(60);
      await _settle(tester);
      expect(_estimate(tester), startsWith('≈ 1 h'));
      expect(routing.calls, hasLength(2));
    });
  });

  group('without dragging (WCAG 2.5.7)', () {
    testWidgets('a tap on the map offers "Go through here": the point is '
        'added only by that button', (tester) async {
      await openSaved(tester);
      final at =
          tester.getCenter(find.byType(EditRouteMap)) + const Offset(150, 60);

      await _tapMap(tester, at);
      expect(find.text('Go through here'), findsOneWidget);
      expect(_waypoints(tester), isEmpty);
      expect(routing.calls, isEmpty);

      // Another tap moves it.
      final other = at + const Offset(-20, 80);
      await _tapMap(tester, other);
      expect(_passHere, findsOneWidget);
      expect(_waypoints(tester), isEmpty);

      await tester.tap(_passHere);
      await _settle(tester);
      expect(_onScreen(tester, _waypoints(tester).single), _about(other));
      expect(_passHere, findsNothing);
      expect(routing.calls, hasLength(1));
    });

    testWidgets('its "×" and Esc take "Go through here" away, and nothing '
        'else', (tester) async {
      await openSaved(tester);
      final at =
          tester.getCenter(find.byType(EditRouteMap)) + const Offset(150, 60);

      await _tapMap(tester, at);
      await _tap(tester, 'editRoutePassHereClose');
      expect(_passHere, findsNothing);

      await _tapMap(tester, at);
      expect(_passHere, findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await _settle(tester);
      expect(_passHere, findsNothing);
      expect(_screen, findsOneWidget);
      expect(_waypoints(tester), isEmpty);
      expect(routing.calls, isEmpty);
    });

    testWidgets('a drag takes "Go through here" away', (tester) async {
      await openSaved(tester);
      await _tapMap(
        tester,
        tester.getCenter(find.byType(EditRouteMap)) + const Offset(150, 60),
      );
      expect(_passHere, findsOneWidget);

      final gesture = await tester.startGesture(tester.getCenter(_handle(0)));
      await gesture.moveBy(const Offset(60, 0));
      await tester.pump();
      expect(_passHere, findsNothing);
      await gesture.up();
      await _settle(tester);
      expect(_waypoints(tester), hasLength(1));
    });

    testWidgets('"Go through here" stays inside the map, also in its corners', (
      tester,
    ) async {
      await openSaved(tester, size: _phone);
      final map = tester.getRect(find.byType(EditRouteMap));

      for (final at in [
        map.topCenter + const Offset(0, 5),
        map.centerLeft + const Offset(5, 0),
        map.centerRight + const Offset(-5, 40),
        map.bottomLeft + const Offset(5, -5),
      ]) {
        await _tapMap(tester, at);
        final label = tester
            .getRect(_passHere)
            .expandToInclude(
              tester.getRect(find.byKey(const Key('editRoutePassHereClose'))),
            );
        expect(map.expandToInclude(label), map, reason: '$at');
        await _tap(tester, 'editRoutePassHereClose');
      }
    });

    testWidgets('"Add point here" adds the point under the crosshair', (
      tester,
    ) async {
      await openSaved(tester);
      final crosshair = tester.getCenter(
        find.byKey(const Key('editRouteCrosshair')),
      );
      expect(crosshair, _about(tester.getCenter(find.byType(EditRouteMap))));

      await _tap(tester, 'editRouteAddHere');
      expect(_onScreen(tester, _waypoints(tester).single), _about(crosshair));
      expect(routing.calls, hasLength(1));

      // Pressed twice, one point.
      await _tap(tester, 'editRouteAddHere');
      expect(_waypoints(tester), hasLength(1));
    });

    testWidgets('with the keyboard only: the arrows move the map, Tab reaches '
        '"Add point here", Enter adds the point', (tester) async {
      await openSaved(tester);
      final before = _camera(tester).center;

      await tester.sendKeyDownEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump(const Duration(milliseconds: 300));
      await tester.sendKeyUpEvent(LogicalKeyboardKey.arrowRight);
      await _settle(tester);
      final centre = _camera(tester).center;
      expect(centre.longitude, greaterThan(before.longitude));

      bool onButton() =>
          Focus.of(tester.element(find.text('Add point here'))).hasPrimaryFocus;
      for (var i = 0; i < 20 && !onButton(); i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
      }
      expect(onButton(), isTrue);

      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await _settle(tester);
      final point = _waypoints(tester).single;
      expect(point.lat, closeTo(centre.latitude, 1e-6));
      expect(point.lon, closeTo(centre.longitude, 1e-6));
    });

    testWidgets('with ten points it says so, and offers no other', (
      tester,
    ) async {
      await openSaved(
        tester,
        waypoints: [
          for (var i = 1; i <= 10; i++)
            Coordinates(lat: 43.7696 - i * 0.04, lon: 11.26),
        ],
      );

      expect(find.text('At most 10 waypoints'), findsOneWidget);
      expect(find.byKey(const Key('editRouteAddHere')), findsNothing);
      expect(_handle(5), findsNothing);
      await _tapMap(
        tester,
        tester.getCenter(find.byType(EditRouteMap)) + const Offset(200, 0),
      );
      expect(_passHere, findsNothing);

      // Removed one, another can be added.
      await tester.tap(_waypoint(4));
      await _settle(tester);
      await _tap(tester, 'editRouteRemoveWaypoint');
      expect(find.byKey(const Key('editRouteAddHere')), findsOneWidget);
    });
  });

  group('a point touched', () {
    testWidgets('opens its menu and stays; only the menu removes it', (
      tester,
    ) async {
      await openSaved(tester, waypoints: [_greve, _radda]);

      await tester.tap(_waypoint(0));
      await _settle(tester);
      expect(find.text('Remove the waypoint'), findsOneWidget);
      expect(_waypoints(tester), hasLength(2));

      // Esc closes the menu, not the screen.
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await _settle(tester);
      expect(find.text('Remove the waypoint'), findsNothing);
      expect(_screen, findsOneWidget);
      expect(_waypoints(tester), hasLength(2));
      expect(routing.calls, isEmpty);

      await tester.tap(_waypoint(0));
      await _settle(tester);
      await _tap(tester, 'editRouteRemoveWaypoint');
      expect(_latLon(_waypoints(tester)), _latLon([_radda]));
      expect(routing.calls, hasLength(1));
    });

    testWidgets('with Tab, screen readers hear which one it is', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await openSaved(tester, waypoints: [_greve, _radda]);

      final heard = await heardWithTab(tester, times: 20);

      for (final label in ['Waypoint 1 of 2', 'Waypoint 2 of 2']) {
        expect(heard, contains(label), reason: '$heard');
        expect(find.bySemanticsLabel(label), findsOneWidget);
      }
      expect(heard, isNot(contains('')), reason: '$heard');
      semantics.dispose();
    });

    testWidgets('with the keyboard, Enter opens its menu', (tester) async {
      await openSaved(tester, waypoints: [_greve]);

      bool onPoint() => Focus.of(
        tester.element(
          find.descendant(of: _waypoint(0), matching: find.byType(Container)),
        ),
      ).hasPrimaryFocus;
      for (var i = 0; i < 20 && !onPoint(); i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
      }
      expect(onPoint(), isTrue);

      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await _settle(tester);
      expect(find.text('Remove the waypoint'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await _settle(tester);
      expect(_waypoints(tester), isEmpty);
    });
  });

  group('"Undo the last change"', () {
    testWidgets('goes back one change at a time, each with its points and its '
        'route, without asking anything', (tester) async {
      await openSaved(tester);
      final seen = [(_latLon(_waypoints(tester)), _estimate(tester))];

      Future<void> answered(int minutes) async {
        routing.answer(minutes);
        await _settle(tester);
        seen.add((_latLon(_waypoints(tester)), _estimate(tester)));
      }

      await _drag(tester, _handle(0), const Offset(80, 0));
      await answered(45);
      await _drag(tester, _waypoint(0), const Offset(0, 40));
      await answered(50);
      await _tap(tester, 'routeAvoidHighways');
      await answered(55);
      expect(routing.calls, hasLength(3));
      expect({for (final (_, estimate) in seen) estimate}, hasLength(4));

      for (final before in seen.reversed.skip(1)) {
        await _tap(tester, 'editRouteUndo');
        expect(_latLon(_waypoints(tester)), before.$1);
        expect(_estimate(tester), before.$2);
      }
      expect(routing.calls, hasLength(3));
      expect(_enabled(tester, 'editRouteUndo'), isFalse);
      expect(_enabled(tester, 'editRouteSave'), isFalse);
    });

    testWidgets('an answer that comes after does not replace the route put '
        'back', (tester) async {
      await openSaved(tester);

      await _drag(tester, _handle(0), const Offset(80, 0));
      expect(_estimate(tester), isNull);
      await _tap(tester, 'editRouteUndo');
      expect(_estimate(tester), '≈ 40 min · 40 km');

      routing.answer(50);
      await _settle(tester);
      expect(_estimate(tester), '≈ 40 min · 40 km');
      expect(_waypoints(tester), isEmpty);
      expect(routing.calls, hasLength(1));
      expect(_enabled(tester, 'editRouteSave'), isFalse);
    });

    testWidgets('a change left without a route asks for it again: the answers '
        'kept in memory give it, without the network', (tester) async {
      await createTrip();
      await saveRoute(40);
      final answers = <Completer<TransportResponse>>[];
      final transport = FakeTransport((uri) {
        answers.add(Completer());
        return answers.last.future;
      });
      await openTrip(
        tester,
        service: ValhallaRouting(
          transport: transport,
          throttle: Throttle(Duration.zero),
        ),
      );
      await openEditor(tester);

      // Without motorways: answered.
      await _tap(tester, 'routeAvoidHighways');
      answers[0].complete(valhallaAnswer(seconds: 3000));
      await _settle(tester);
      expect(_estimate(tester), startsWith('≈ 50 min'));

      // Three more changes while the first is being calculated: only the
      // last one is asked, and the memory of the service answers it.
      await _tap(tester, 'routeAvoidHighways');
      await _tap(tester, 'routeAvoidHighways');
      await _tap(tester, 'routeAvoidHighways');
      expect(answers, hasLength(2));
      answers[1].complete(valhallaAnswer(seconds: 2700));
      await _settle(tester);
      expect(_estimate(tester), startsWith('≈ 45 min'));
      expect(transport.requests, hasLength(2));

      await _tap(tester, 'editRouteUndo');
      expect(_estimate(tester), startsWith('≈ 50 min'));
      expect(transport.requests, hasLength(2));
    });

    testWidgets('undoes "Restore the proposed route" too', (tester) async {
      await openSaved(tester, waypoints: [_greve, _radda]);

      await _tap(tester, 'editRouteReset');
      expect(_waypoints(tester), isEmpty);
      expect(find.byKey(const Key('editRouteReset')), findsNothing);
      expect(routing.calls.single.waypoints, isEmpty);
      routing.answer(35);
      await _settle(tester);
      expect(_estimate(tester), startsWith('≈ 35 min'));

      await _tap(tester, 'editRouteUndo');
      expect(_latLon(_waypoints(tester)), _latLon([_greve, _radda]));
      expect(_estimate(tester), '≈ 40 min · 40 km');
      expect(routing.calls, hasLength(1));
    });

    testWidgets('under a finger that drags a point, the finger lets go', (
      tester,
    ) async {
      await openSaved(tester);
      await _drag(tester, _handle(0), const Offset(80, 0));

      final gesture = await tester.startGesture(tester.getCenter(_waypoint(0)));
      await gesture.moveBy(const Offset(60, 0));
      await tester.pump();
      await tester.tap(find.byKey(const Key('editRouteUndo')), pointer: 9);
      await tester.pump();
      await gesture.moveBy(const Offset(60, 0));
      await tester.pump();
      await gesture.up();
      await _settle(tester);

      expect(tester.takeException(), isNull);
      expect(_waypoints(tester), isEmpty);
    });
  });

  group('without a route for the points', () {
    testWidgets('offline it says so, saves nothing, and "Try again" asks '
        'again', (tester) async {
      await openSaved(tester);

      await _drag(tester, _handle(0), const Offset(80, 0));
      routing.fail(const ServiceFailure(ServiceFailureKind.noConnection, ''));
      await _settle(tester);
      expect(find.text('Route not calculated: no connection.'), findsOneWidget);
      expect(
        find.text('Dashed: as the crow flies, not the road'),
        findsOneWidget,
      );
      expect(_enabled(tester, 'editRouteSave'), isFalse);
      // It does not try by itself.
      expect(routing.calls, hasLength(1));

      await _tap(tester, 'editRouteRetry');
      expect(routing.calls, hasLength(2));
      expect(
        _latLon(routing.calls.last.waypoints),
        _latLon(_waypoints(tester)),
      );
      routing.answer(50);
      await _settle(tester);
      expect(_estimate(tester), startsWith('≈ 50 min'));
      expect(_enabled(tester, 'editRouteSave'), isTrue);
      // "Try again" is not a change.
      await _tap(tester, 'editRouteUndo');
      expect(_enabled(tester, 'editRouteUndo'), isFalse);
    });

    testWidgets('a busy service, an answer that cannot be used: each has its '
        'text and "Try again"', (tester) async {
      await openSaved(tester);
      await _drag(tester, _handle(0), const Offset(80, 0));

      for (final (kind, text) in [
        (
          ServiceFailureKind.busy,
          'Route not calculated: the service is busy. Try again shortly.',
        ),
        (ServiceFailureKind.badResponse, 'The route cannot be calculated now.'),
      ]) {
        routing.fail(ServiceFailure(kind, ''));
        await _settle(tester);
        expect(find.text(text), findsOneWidget);
        await _tap(tester, 'editRouteRetry');
      }
    });

    testWidgets('no route through the points: the text speaks of them, and '
        'trying again is no use', (tester) async {
      await openSaved(tester);
      await _drag(tester, _handle(0), const Offset(80, 0));

      for (final (kind, text) in [
        (
          RouteFailureKind.noRoadNearby,
          'No road for cars near a stop or a waypoint: move it',
        ),
        (
          RouteFailureKind.unconnected,
          'No way by car between the stops and the waypoints: they are in '
              'areas that are not connected',
        ),
        (
          RouteFailureKind.tooLong,
          'Route too long for the service: remove a waypoint or add a stop in '
              'between',
        ),
        (RouteFailureKind.noRoute, 'No route by car through these points'),
      ]) {
        routing.fail(RouteFailure(kind));
        await _settle(tester);
        expect(find.text(text), findsOneWidget, reason: kind.name);
        expect(find.byKey(const Key('editRouteRetry')), findsNothing);
        expect(_enabled(tester, 'editRouteSave'), isFalse);
        await _drag(tester, _waypoint(0), const Offset(0, 30));
      }
    });

    testWidgets('without points, it is the text of the details', (
      tester,
    ) async {
      await createTrip();
      await openTrip(tester);
      routing.fail(const RouteFailure(RouteFailureKind.noRoute));
      await tester.pumpAndSettle();
      await openEditor(tester);
      routing.fail(const RouteFailure(RouteFailureKind.noRoute));
      await _settle(tester);

      expect(find.text('No route by car between these stops'), findsOneWidget);
    });
  });

  group('"Save"', () {
    testWidgets('keeps the route with its points and closes; the day shows it '
        'and never calculates it again by itself (CA 2)', (tester) async {
      await openSaved(tester);
      await _drag(tester, _handle(0), const Offset(80, 0));
      final point = _waypoints(tester).single;
      routing.answer(50);
      await _settle(tester);

      await tester.tap(find.byKey(const Key('editRouteSave')));
      await tester.pumpAndSettle();

      expect(_screen, findsNothing);
      final route = (await storedLeg()).route!;
      expect(route.durationMin, 50);
      expect(route.editedByUser, isTrue);
      expect(_latLon(route.waypoints), _latLon([point]));
      expect(find.textContaining('50 min'), findsOneWidget);
      expect(routing.calls, hasLength(1));
    });

    testWidgets('without points the route is again the one the app calculates; '
        'its preferences become those of the leg', (tester) async {
      await openSaved(tester, waypoints: [_greve]);
      await _tap(tester, 'editRouteReset');
      routing.answer(35);
      await _settle(tester);
      await _tap(tester, 'routeAvoidTolls');
      expect(routing.calls.last.profile, const RouteProfile(avoidTolls: true));
      routing.answer(38);
      await _settle(tester);

      await tester.tap(find.byKey(const Key('editRouteSave')));
      await tester.pumpAndSettle();

      final leg = await storedLeg();
      expect(leg.route!.durationMin, 38);
      expect(leg.route!.editedByUser, isFalse);
      expect(leg.routeProfile, const RouteProfile(avoidTolls: true));
      expect(leg.routeFit(LegMode.car), RouteFit.fits);
      expect(routing.calls, hasLength(2));
    });

    testWidgets('of a leg that changed meanwhile saves nothing and says it', (
      tester,
    ) async {
      await openSaved(tester);
      await _drag(tester, _handle(0), const Offset(80, 0));
      routing.answer(50);
      await _settle(tester);
      await (await legs()).setMode(
        tripId: trip,
        dayId: day,
        leg: await storedLeg(),
        mode: LegMode.bike,
      );

      await tester.tap(find.byKey(const Key('editRouteSave')));
      await _settle(tester);

      expect(_screen, findsOneWidget);
      expect(find.textContaining('The leg changed meanwhile'), findsOneWidget);
      expect((await storedLeg()).route!.durationMin, 40);
    });
  });

  group('what could not be saved', () {
    const error = 'The change could not be saved. Try again.';
    final save = find.byKey(const Key('editRouteSave'));

    /// [text] is read in the panel, without scrolling and once by a screen
    /// reader, and nothing is over the map.
    void expectLine(WidgetTester tester, String text) {
      expect(find.byType(SnackBar), findsNothing);
      expect(find.text(text).hitTestable(), findsOneWidget);
      expect(announced(text), 1);
    }

    for (final (device, size) in [
      ('a phone', _phone),
      ('a desktop', _desktop),
    ]) {
      testWidgets('is said above "Save", not over the map, until something '
          'changes, on $device', (tester) async {
        await openSaved(tester, size: size);
        await _drag(tester, _handle(0), const Offset(60, 0));
        routing.answer(50);
        await _settle(tester);
        await breakDisk(database);

        await _tap(tester, 'editRouteSave');
        await tester.pump(const Duration(minutes: 1));
        expectLine(tester, error);
        expect(
          tester.getBottomLeft(find.text(error)).dy,
          lessThanOrEqualTo(tester.getTopLeft(save).dy),
        );

        await _drag(tester, _waypoint(0), const Offset(0, 30));
        expect(find.text(error), findsNothing);
        routing.answer(52);
        await _settle(tester);
        await _tap(tester, 'editRouteSave');
        expectLine(tester, error);
        await repairDisk(database);
        await tester.tap(save);
        await tester.pumpAndSettle();
        expect(_screen, findsNothing);
        expect((await storedLeg()).route!.durationMin, 52);
      });
    }

    testWidgets('is said again at every try', (tester) async {
      await openSaved(tester);
      await _drag(tester, _handle(0), const Offset(60, 0));
      routing.answer(50);
      await _settle(tester);
      await breakDisk(database);
      await _tap(tester, 'editRouteSave');
      final first = tester.getSemantics(find.text(error)).id;

      await _tap(tester, 'editRouteSave');

      // Only what is new is read by itself.
      expect(tester.getSemantics(find.text(error)).id, isNot(first));
    });

    testWidgets('is in sight with system text at 200% on a small phone', (
      tester,
    ) async {
      await createTrip();
      await saveRoute(40);
      await openTrip(tester, size: const Size(360, 640), textScale: 2);
      await openEditor(tester);
      await _drag(tester, _handle(0), const Offset(40, 0));
      routing.answer(50);
      await _settle(tester);
      await breakDisk(database);

      await _tap(tester, 'editRouteSave');

      expectLine(tester, error);
      expect(tester.takeException(), isNull);
    });

    testWidgets('because the leg changed is said there too', (tester) async {
      await openSaved(tester);
      await _drag(tester, _handle(0), const Offset(60, 0));
      routing.answer(50);
      await _settle(tester);
      await (await legs()).setMode(
        tripId: trip,
        dayId: day,
        leg: await storedLeg(),
        mode: LegMode.bike,
      );

      await _tap(tester, 'editRouteSave');

      expectLine(
        tester,
        'The leg changed meanwhile: the route was not saved. Close and open '
        'it again.',
      );
    });
  });

  group('with "Restore" on the screen of the trip', () {
    /// The trip with a saved route, a third stop just deleted and "Restore".
    Future<void> openDeleted(WidgetTester tester, Size size) async {
      await createTrip();
      await saveRoute(40);
      await StopRepository(await EntityStore.open(database))
          .addStop(tripId: trip, dayId: day, name: 'Pranzo');
      await openTrip(tester, size: size);
      await tester.longPress(find.text('Pranzo'));
      await tester.pumpAndSettle();
      await tapKey(tester, 'menuDeleteStop');
    }

    final restore = find.text('Restore').hitTestable();

    for (final (device, size) in [
      ('a phone', _phone),
      ('a desktop', _desktop),
    ]) {
      testWidgets('"Save" stays free, and it comes back on $device', (
        tester,
      ) async {
        await openDeleted(tester, size);
        expect(restore, findsOneWidget);

        await openEditor(tester);
        expect(restore, findsNothing);
        expect(
          find.byKey(const Key('editRouteSave')).hitTestable(),
          findsOneWidget,
        );
        await tester.tap(find.byKey(const Key('closeEditRoute')));
        await tester.pumpAndSettle();
        expect(restore, findsOneWidget);
      });

      testWidgets('"Saved as plan B" is read at once on $device', (
        tester,
      ) async {
        await openDeleted(tester, size);
        final leg = await storedLeg();
        await tapKey(
          tester,
          'leg-${leg.from.slotId.value}-${leg.to.slotId.value}',
        );
        await _tap(tester, 'legEditRoute');
        await _drag(tester, _handle(0), const Offset(60, 0));
        routing.answer(50);
        await _settle(tester);

        await _tap(tester, 'editRouteSaveAsPlan');

        expect(find.text('Saved as plan B').hitTestable(), findsOneWidget);
        await tester.pump(const Duration(seconds: 5));
        await tester.pumpAndSettle();
        expect(restore, findsOneWidget);
      });
    }
  });

  group('"Save as alternative"', () {
    /// The first leg with an alternative for each of [modes].
    Future<void> addPlans(List<LegMode> modes) async {
      for (final mode in modes) {
        await (await legs()).addPlan(
          tripId: trip,
          dayId: day,
          leg: await storedLeg(),
          mode: mode,
        );
      }
    }

    testWidgets('makes the route a new plan with its preferences, closes and '
        'says its letter; the plan in use stays as it was', (tester) async {
      await openSaved(tester, waypoints: [_greve]);
      expect(_enabled(tester, 'editRouteSaveAsPlan'), isFalse);
      await _drag(tester, _handle(0), const Offset(80, 0));
      final points = _waypoints(tester);
      routing.answer(50);
      await _settle(tester);
      await _tap(tester, 'routeAvoidTolls');
      expect(_enabled(tester, 'editRouteSaveAsPlan'), isFalse);
      routing.answer(55);
      await _settle(tester);

      await _tap(tester, 'editRouteSaveAsPlan');

      expect(_screen, findsNothing);
      expect(find.text('Saved as plan B'), findsOneWidget);
      final leg = await storedLeg();
      expect(leg.plan, Plan.a);
      expect(leg.route!.durationMin, 40);
      expect(_latLon(leg.route!.waypoints), _latLon([_greve]));
      expect(leg.routeProfile, isNull);
      final other = leg.alternatives.single;
      expect((other.plan, other.chosenMode), (Plan.b, LegMode.car));
      expect(other.route!.durationMin, 55);
      expect(other.route!.editedByUser, isTrue);
      expect(_latLon(other.route!.waypoints), _latLon(points));
      expect(other.routeProfile, const RouteProfile(avoidTolls: true));
      expect(find.text('+1'), findsOneWidget);
      expect(routing.calls, hasLength(2));
    });

    testWidgets('that cannot be saved says so and makes no plan, until it is '
        'tried again', (tester) async {
      await openSaved(tester);
      await _drag(tester, _handle(0), const Offset(80, 0));
      routing.answer(50);
      await _settle(tester);
      await breakDisk(database);

      await _tap(tester, 'editRouteSaveAsPlan');

      expect(_screen, findsOneWidget);
      expect(
        find.text('The change could not be saved. Try again.').hitTestable(),
        findsOneWidget,
      );
      expect((await storedLeg()).alternatives, isEmpty);
      await repairDisk(database);
      await _tap(tester, 'editRouteSaveAsPlan');
      expect(_screen, findsNothing);
      expect(find.text('Saved as plan B'), findsOneWidget);
      expect((await storedLeg()).alternatives.single.plan, Plan.b);
    });

    testWidgets('with 4 plans is off and says why; "Save" is not', (
      tester,
    ) async {
      await createTrip();
      await saveRoute(40);
      await addPlans([LegMode.train, LegMode.bus]);
      await openTrip(tester);
      await openEditor(tester);
      expect(find.text('Save as alternative'), findsOneWidget);
      await _tap(tester, 'closeEditRoute');

      await addPlans([LegMode.taxi]);
      await openEditor(tester);
      await _drag(tester, _handle(0), const Offset(80, 0));
      routing.answer(50);
      await _settle(tester);

      expect(find.text('Save as alternative'), findsNothing);
      expect(find.text('There are already 4 plans'), findsOneWidget);
      expect(_enabled(tester, 'editRouteSaveAsPlan'), isFalse);
      expect(_enabled(tester, 'editRouteSave'), isTrue);
    });

    testWidgets('of a leg whose stops changed meanwhile saves nothing and says '
        'it', (tester) async {
      await openSaved(tester);
      await _drag(tester, _handle(0), const Offset(80, 0));
      routing.answer(50);
      await _settle(tester);
      final siena = (await storedLeg()).to;
      await StopRepository(await EntityStore.open(database))
          .deleteStop(siena.slotId);

      await _tap(tester, 'editRouteSaveAsPlan');

      expect(_screen, findsOneWidget);
      expect(find.textContaining('The leg changed meanwhile'), findsOneWidget);
    });

    testWidgets('with alternatives the title says which plan "Save" changes, '
        'and the map shows the routes of the others', (tester) async {
      List<Polyline<Object>> lines() => tester
          .widget<PolylineLayer<Object>>(
            find.descendant(
              of: find.byType(EditRouteMap),
              matching: find.byType(PolylineLayer<Object>),
            ),
          )
          .polylines;
      await createTrip();
      await saveRoute(40);
      await openTrip(tester);
      await openEditor(tester);
      expect(find.text('Plan A'), findsNothing);
      expect(lines(), hasLength(1));
      await _tap(tester, 'closeEditRoute');

      await addPlans([LegMode.car, LegMode.train]);
      final byCar = (await storedLeg()).alternatives.first;
      await (await legs()).setActivePlan(byCar.legId!);
      await saveRoute(50, geometry: '_kh`sAojjiTo~mT~moZ');
      await openEditor(tester);

      expect(find.text('Plan B'), findsOneWidget);
      final [other, edited] = lines();
      expect((other.strokeWidth, edited.strokeWidth), (3, 7));
      expect(
        other.points,
        hasLength(decodePolyline6(florenceSienaLine).length),
      );
      expect(other.points, isNot(edited.points));
    });
  });

  group('leaving', () {
    testWidgets('without changes closes at once: "×", Esc and "back"', (
      tester,
    ) async {
      await openSaved(tester);
      await tester.tap(find.byKey(const Key('closeEditRoute')));
      await tester.pumpAndSettle();
      expect(_screen, findsNothing);

      await openEditor(tester);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(_screen, findsNothing);

      await openEditor(tester);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(_screen, findsNothing);
      expect(find.byType(TripScreen), findsOneWidget);
    });

    testWidgets('with changes asks first', (tester) async {
      await openSaved(tester);
      await _drag(tester, _handle(0), const Offset(80, 0));
      routing.answer(50);
      await _settle(tester);

      for (final leave in <Future<void> Function()>[
        () => tester.tap(find.byKey(const Key('closeEditRoute'))),
        () => tester.sendKeyEvent(LogicalKeyboardKey.escape),
        () => tester.binding.handlePopRoute(),
      ]) {
        await leave();
        await _settle(tester);
        expect(find.text('Leave without saving?'), findsOneWidget);
        await _tap(tester, 'editRouteStay');
        expect(_screen, findsOneWidget);
        expect(_waypoints(tester), hasLength(1));
      }

      await tester.tap(find.byKey(const Key('closeEditRoute')));
      await _settle(tester);
      await tester.tap(find.byKey(const Key('editRouteLeave')));
      await tester.pumpAndSettle();
      expect(_screen, findsNothing);
      final route = (await storedLeg()).route!;
      expect(route.durationMin, 40);
      expect(route.editedByUser, isFalse);
    });

    testWidgets('during a request: its answer goes nowhere', (tester) async {
      await openSaved(tester);
      await _drag(tester, _handle(0), const Offset(80, 0));
      await tester.tap(find.byKey(const Key('closeEditRoute')));
      await _settle(tester);
      await tester.tap(find.byKey(const Key('editRouteLeave')));
      await tester.pumpAndSettle();

      routing.answer(50);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect((await storedLeg()).route!.durationMin, 40);
    });

    testWidgets('the day still calculates its other routes', (tester) async {
      await createTrip(then: [('Arezzo', _arezzo)]);
      await openTrip(tester);
      await openEditor(tester);
      // The first leg, asked by the day and by the screen.
      routing
        ..answer(40, call: 0)
        ..answer(40, call: 1);
      await _settle(tester);
      await tester.tap(find.byKey(const Key('closeEditRoute')));
      await tester.pumpAndSettle();

      expect(routing.calls, hasLength(3));
      expect(_latLon([routing.calls.last.to]), _latLon([_arezzo]));
      routing.answer(60);
      await tester.pumpAndSettle();
      expect(find.textContaining('≈ 1 h'), findsOneWidget);
      expect(routing.calls, hasLength(3));
    });
  });

  group('layout', () {
    testWidgets('on a phone the map is above the panel, on wide screens '
        'beside it; it is the same map', (tester) async {
      await openSaved(tester);
      final map = tester.state(find.byType(EditRouteMap));
      Rect panel() => tester.getRect(find.byKey(const Key('editRoutePanel')));
      expect(panel().width, 360);
      expect(tester.getTopLeft(find.byType(EditRouteMap)).dx, greaterThan(360));

      tester.view.physicalSize = _phone;
      await tester.pumpAndSettle();
      expect(tester.state(find.byType(EditRouteMap)), same(map));
      expect(
        tester.getRect(find.byType(EditRouteMap)).bottom,
        lessThanOrEqualTo(panel().top),
      );
      // The map keeps more than half of the screen.
      expect(
        tester.getSize(find.byType(EditRouteMap)).height,
        greaterThan(_phone.height / 2),
      );
    });

    for (final (device, size) in [
      ('small phone', const Size(360, 640)),
      ('desktop', _desktop),
    ]) {
      for (final locale in ['en', 'it']) {
        testWidgets('dark, with system text at 200% on a $device, in '
            '"$locale": no overflow', (tester) async {
          await createTrip(vehicle: VehicleKind.motorbike);
          await saveRoute(
            40,
            waypoints: [_greve, _radda],
            mode: LegMode.motorbike,
          );
          await openTrip(
            tester,
            size: size,
            brightness: Brightness.dark,
            textScale: 2,
            locale: Locale(locale),
          );
          await openEditor(tester);
          expect(tester.takeException(), isNull);
          // The credits of the base map are always in full view.
          expect(
            tester
                .getRect(find.text(plainBaseMap().attribution).last)
                .overlaps(
                  tester.getRect(find.byKey(const Key('editRouteAddHere'))),
                ),
            isFalse,
          );

          await _tapMap(
            tester,
            tester.getCenter(find.byType(EditRouteMap)) +
                const Offset(-110, -40),
          );
          expect(_passHere, findsOneWidget);
          expect(tester.takeException(), isNull);

          await _tap(tester, 'editRouteReset');
          routing.fail(
            const ServiceFailure(ServiceFailureKind.noConnection, ''),
          );
          await _settle(tester);
          expect(tester.takeException(), isNull);
          // What it takes is reachable.
          for (final key in [
            'editRouteRetry',
            'routeCurvy',
            'editRouteUndo',
            'editRouteSaveAsPlan',
            'editRouteSave',
          ]) {
            await tester.ensureVisible(find.byKey(Key(key)));
            await tester.pump();
            expect(find.byKey(Key(key)).hitTestable(), findsOneWidget);
          }
        });
      }
    }
  });

  testWidgets('screen readers hear the map, the stops, each point with its '
      'action, and the figures when they change', (tester) async {
    final semantics = tester.ensureSemantics();
    await openSaved(tester, waypoints: [_greve, _radda]);

    expect(
      find.bySemanticsLabel('Map of the route from Florence to Siena'),
      findsOneWidget,
    );
    expect(find.bySemanticsLabel('Stop 1: Florence'), findsOneWidget);
    expect(find.bySemanticsLabel('Stop 2: Siena'), findsOneWidget);
    expect(
      tester.getSemantics(_waypoint(1)),
      isSemantics(label: 'Waypoint 2 of 2', isButton: true, hasTapAction: true),
    );
    expect(
      tester.getSemantics(find.byKey(const Key('editRouteEstimate'))),
      isSemantics(label: 'about 40 min, 40 km', isLiveRegion: true),
    );
    semantics.dispose();
  });
}
