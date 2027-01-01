// SPDX-License-Identifier: GPL-3.0-or-later

// The map of a trip (F1.7, S06) in the screen of the trip: every flow on a
// real database in memory, as on a device. The base map is a plain
// background: never the network.

import 'dart:async';
import 'dart:io' show Directory;
import 'dart:math' show cos, max, min;

import 'package:drift/native.dart';
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:itinerea/core/database/data_database.dart';
import 'package:itinerea/core/database/entity_store.dart';
import 'package:itinerea/core/models/ids.dart';
import 'package:itinerea/core/models/place.dart';
import 'package:itinerea/core/models/route.dart' hide Route;
import 'package:itinerea/core/models/stop.dart';
import 'package:itinerea/core/models/trip.dart';
import 'package:itinerea/core/net/http_transport.dart';
import 'package:itinerea/core/providers/openfreemap_map.dart';
import 'package:itinerea/core/providers/service_providers.dart';
import 'package:itinerea/core/settings/app_settings.dart';
import 'package:itinerea/core/widgets/honesty_label.dart';
import 'package:itinerea/features/day/day_view.dart';
import 'package:itinerea/features/day/leg_repository.dart';
import 'package:itinerea/features/day/stop_detail_panel.dart';
import 'package:itinerea/features/day/stop_repository.dart';
import 'package:itinerea/features/map/trip_map.dart';
import 'package:itinerea/features/routes/leg_panel.dart';
import 'package:itinerea/features/trips/trip_plan.dart';
import 'package:itinerea/features/trips/trip_providers.dart';
import 'package:itinerea/features/trips/trip_repository.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/fake_transport.dart';
import '../../support/test_app.dart';

const _phone = Size(390, 844);
const _tablet = Size(900, 800);
const _desktop = Size(1440, 900);

const _uffizi = Coordinates(lat: 43.76783, lon: 11.25529);
const _duomo = Coordinates(lat: 43.77311, lon: 11.25598);
const _siena = Coordinates(lat: 43.31822, lon: 11.33064);

/// Notes the style asked for, and has none to give.
class _AskedMap extends OpenFreeMap {
  _AskedMap()
    : super(
        transport: FakeTransport.offline(),
        styleFolder: Directory('none'),
        tileFolder: Directory('none'),
      );

  final asked = <MapLook>[];

  @override
  Future<Never> style({required bool dark, required String language}) async {
    asked.add((dark: dark, language: language));
    throw const ServiceFailure(ServiceFailureKind.noConnection);
  }
}

void main() {
  late DataDatabase database;
  late EntityId trip;
  late Map<String, EntityId> slots;
  late List<EntityId> dayIds;

  setUp(() => database = DataDatabase(NativeDatabase.memory()));
  tearDown(() => database.close());

  /// Day 1: Uffizi, Lunch (no place), Duomo, Vasari Corridor (at the
  /// Uffizi); day 2: Siena; day 3: nothing. With [routed], the leg from the
  /// Duomo to the Corridor has a route on foot.
  Future<void> createTrip({bool routed = false}) async {
    final store = await EntityStore.open(database);
    final trips = TripRepository(store);
    trip = await trips.createTrip(
      const TripDraft(
        type: SegmentType.itinerary,
        name: 'Toscana',
        dayCount: 3,
        timezone: 'Europe/Rome',
        currency: 'EUR',
      ),
    );
    final days = await trips.days(trip);
    dayIds = [for (final day in days) day.id];
    final stops = StopRepository(store);
    slots = {};
    Future<void> add(int day, String name, [Coordinates? at]) async {
      slots[name] = await stops.addStop(
        tripId: trip,
        dayId: days[day - 1].id,
        name: name,
        place: at == null ? null : PlaceSnapshot(name: name, coordinates: at),
      );
    }

    await add(1, 'Uffizi', _uffizi);
    await add(1, 'Lunch');
    await add(1, 'Duomo', _duomo);
    await add(1, 'Vasari Corridor', _uffizi);
    await add(2, 'Siena', _siena);
    if (!routed) return;
    final legs = LegRepository(store);
    final day = days.first.id;
    final leg = (await legs.legsOfDay(
      day,
      await stops.stopsOfDay(day),
    )).firstWhere((leg) => leg.from.slotId == slots['Duomo']);
    await legs.saveRoute(
      tripId: trip,
      dayId: day,
      leg: leg,
      route: leg.routeOf(
        const RouteCalculation(
          geometry: '_onnrAo~~mT~moZonqC',
          durationMin: 12,
          distanceM: 900,
        ),
        mode: LegMode.walk,
        provider: 'valhalla-fossgis',
        now: DateTime.utc(2026, 12, 18, 10),
      ),
    );
  }

  /// Starts the app on a window of [size] and opens the trip; on a phone
  /// also its map, with [showMap].
  Future<void> openTrip(
    WidgetTester tester, {
    Size size = _desktop,
    bool showMap = false,
    Brightness brightness = Brightness.light,
    double textScale = 1,
    Future<BaseMap> Function(MapLook look)? baseMap,
    List<Override> overrides = const [],
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.view.reset);
    await pumpItinerea(
      tester,
      database: database,
      systemBrightness: brightness,
      baseMap: baseMap,
      overrides: overrides,
    );
    await tapKey(tester, 'trip-${trip.value}');
    if (showMap) await tapKey(tester, 'tripTabMap');
  }

  Finder marker(String name) =>
      find.byKey(Key('mapStop-${slots[name]!.value}'));

  Finder grouped(String name) =>
      find.byKey(Key('mapGroup-${slots[name]!.value}'));

  final tripView = find.descendant(
    of: find.byKey(const Key('mapView')),
    matching: find.text('Trip'),
  );

  MapCamera camera(WidgetTester tester) =>
      tester.widget<FlutterMap>(find.byType(FlutterMap)).mapController!.camera;

  /// Changes the size of the window, or turns the phone.
  Future<void> resize(WidgetTester tester, Size size) async {
    tester.view.physicalSize = size;
    await tester.pumpAndSettle();
  }

  EntityId openStop(WidgetTester tester) =>
      tester.widget<StopDetailPanel>(find.byType(StopDetailPanel)).slotId;

  String dayTitle(WidgetTester tester) =>
      tester.widget<Text>(find.byKey(const Key('dayTitle'))).data!;

  List<Polyline<Object>> lines(WidgetTester tester) => tester
      .widget<PolylineLayer<Object>>(find.byType(PolylineLayer<Object>))
      .polylines;

  group('layouts', () {
    testWidgets('on a desktop the map sits beside the day, with the stops '
        'that have a position', (tester) async {
      await createTrip();
      await openTrip(tester);

      expect(find.byType(DayView), findsOneWidget);
      expect(
        tester.getTopLeft(find.byType(TripMap)).dx,
        greaterThanOrEqualTo(tester.getTopRight(find.byType(DayView)).dx),
      );
      expect(marker('Duomo'), findsOneWidget);
      // The Uffizi and the Corridor are at the same point: one marker.
      expect(
        find.descendant(of: grouped('Uffizi'), matching: find.text('1, 4')),
        findsOneWidget,
      );
      expect(find.text('1 stop without a position'), findsOneWidget);
      // Siena is on day 2.
      expect(marker('Siena'), findsNothing);
      expect(
        find.text('OpenFreeMap © OpenMapTiles Data from OpenStreetMap'),
        findsOneWidget,
      );
    });

    testWidgets('on a tablet the map sits beside the day, and the details '
        'open over it', (tester) async {
      await createTrip();
      await openTrip(tester, size: _tablet);

      expect(find.byType(DayView), findsOneWidget);
      expect(marker('Duomo').hitTestable(), findsOneWidget);
      await tester.tap(marker('Duomo'));
      await tester.pumpAndSettle();
      expect(openStop(tester), slots['Duomo']);
      expect(find.byType(DayView), findsOneWidget);
    });

    testWidgets('on a phone one tap shows the map, and the "+" stays with '
        'the days', (tester) async {
      await createTrip();
      await openTrip(tester, size: _phone);
      // Built the first time it is shown (T2).
      expect(find.byType(TripMap, skipOffstage: false), findsNothing);
      expect(find.byKey(const Key('addStop')), findsOneWidget);

      await tapKey(tester, 'tripTabMap');
      expect(marker('Duomo').hitTestable(), findsOneWidget);
      expect(find.byKey(const Key('addStop')), findsNothing);
      // The days stay above the map.
      expect(find.byKey(const Key('day-2')), findsOneWidget);

      await tapKey(tester, 'tripTabDays');
      expect(find.byKey(const Key('addStop')), findsOneWidget);
      expect(find.byType(TripMap), findsNothing);
      expect(find.byType(TripMap, skipOffstage: false), findsOneWidget);
    });

    testWidgets('the list shows first, the map from the frame after (T2)', (
      tester,
    ) async {
      await createTrip();
      await openTrip(tester, size: _phone);

      await tester.tap(find.byKey(const Key('tripTabMap')));
      await tester.pump();
      expect(find.byType(TripMap), findsOneWidget);
      expect(find.byType(FlutterMap), findsNothing);

      await tester.pump();
      expect(find.byType(FlutterMap), findsOneWidget);
      await tester.pumpAndSettle();
    });

    testWidgets('the map is not built again when the window changes size', (
      tester,
    ) async {
      await createTrip();
      await openTrip(tester);
      final map = tester.state(find.byType(TripMap));

      for (final size in [_tablet, _phone]) {
        tester.view.physicalSize = size;
        await tester.pumpAndSettle();
        expect(
          tester.state(find.byType(TripMap, skipOffstage: false)),
          same(map),
          reason: '$size',
        );
      }
      await tapKey(tester, 'tripTabMap');
      expect(tester.state(find.byType(TripMap)), same(map));
    });
  });

  group('markers', () {
    testWidgets('a marker opens its stop, as its row does, and the map frames '
        'it beside the details', (tester) async {
      await createTrip();
      await openTrip(tester);

      await tester.tap(marker('Duomo'));
      await tester.pumpAndSettle();
      expect(openStop(tester), slots['Duomo']);

      final at = camera(tester)
          .latLngToScreenOffset(LatLng(_duomo.lat, _duomo.lon));
      final map = tester.getSize(find.byType(TripMap));
      expect(at.dx, inInclusiveRange(440, map.width));
      expect(at.dy, inInclusiveRange(0, map.height));
    });

    testWidgets('on a phone a marker opens its stop from the bottom', (
      tester,
    ) async {
      await createTrip();
      await openTrip(tester, size: _phone, showMap: true);

      await tester.tap(marker('Duomo'));
      await tester.pumpAndSettle();
      expect(openStop(tester), slots['Duomo']);
    });

    for (final (device, size) in [('desktop', _desktop), ('phone', _phone)]) {
      testWidgets('stops at the same point are one marker: a tap asks which '
          'one, $device', (tester) async {
        await createTrip();
        await openTrip(tester, size: size, showMap: size == _phone);

        await tester.tap(grouped('Uffizi'));
        await tester.pumpAndSettle();
        expect(find.text('Which stop?'), findsOneWidget);
        final choice = find.byKey(
          Key('mapChoose-${slots['Vasari Corridor']!.value}'),
        );
        // Its number keeps clear of the edge of the list.
        final number = tester.widget<ListTile>(choice).leading!;
        final list = find.ancestor(of: choice, matching: find.byType(Material));
        expect(
          tester.getRect(find.byWidget(number)).left,
          greaterThanOrEqualTo(tester.getRect(list.first).left + 8),
        );
        await tester.tap(choice);
        await tester.pumpAndSettle();
        expect(openStop(tester), slots['Vasari Corridor']);
      });
    }

    testWidgets('every marker can be touched on 48 by 48, also those of the '
        'other days', (tester) async {
      await createTrip();
      await openTrip(tester);
      await tester.tap(tripView);
      await tester.pumpAndSettle();

      // From far away the stops of Florence are one marker.
      for (final finder in [grouped('Uffizi'), marker('Siena')]) {
        final size = tester.getSize(finder);
        expect(size.width, greaterThanOrEqualTo(48));
        expect(size.height, greaterThanOrEqualTo(48));
      }
    });

    testWidgets('on a screen wide enough to see the world twice, a stop shows '
        'on each copy', (tester) async {
      await createTrip();
      await openTrip(tester, size: const Size(2560, 1200));

      tester
          .widget<FlutterMap>(find.byType(FlutterMap))
          .mapController!
          .move(const LatLng(20, 90), 2);
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.byType(FlutterMap), findsOneWidget);
      // From this far the stops of the day are one marker.
      expect(grouped('Uffizi'), findsNWidgets(2));
    });

    for (final (device, size) in [('desktop', _desktop), ('phone', _phone)]) {
      testWidgets('the map frames its markers clear of its controls, '
          '$device', (tester) async {
        await createTrip();
        await openTrip(
          tester,
          size: size,
          showMap: size == _phone,
          baseMap: (_) async => plainBaseMap(offline: true),
        );
        await tester.tap(tripView);
        await tester.pumpAndSettle();

        final controls = [
          for (final key in [
            'mapView',
            'mapOffline',
            'mapUnplaced',
            'mapZoomIn',
            'mapZoomOut',
            'mapFrame',
          ])
            tester.getRect(find.byKey(Key(key))).inflate(12),
        ];
        for (final finder in [grouped('Uffizi'), marker('Siena')]) {
          final at = tester.getCenter(finder);
          expect(controls.where((rect) => rect.contains(at)), isEmpty);
        }
      });
    }
  });

  group('a click on the empty map closes the details beside it', () {
    final free = find.byKey(const Key('mapZoomIn'));

    /// A point of the map with nothing on it, by its right edge.
    Offset empty(WidgetTester tester) =>
        tester.getCenter(free) - const Offset(0, 120);

    Future<void> click(WidgetTester tester) async {
      await tester.tapAt(empty(tester), kind: PointerDeviceKind.mouse);
      // Longer than the pause of a double click.
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pumpAndSettle();
    }

    for (final (what, open, details) in <(String, String Function(), Finder)>[
      (
        'a stop',
        () => 'stop-${slots['Lunch']!.value}',
        find.byType(StopDetailPanel),
      ),
      (
        'a leg',
        () => 'leg-${slots['Duomo']!.value}-${slots['Vasari Corridor']!.value}',
        find.byType(LegPanel),
      ),
    ]) {
      testWidgets('of $what; dragging the map does not', (tester) async {
        await createTrip();
        await openTrip(tester);
        await tapKey(tester, open());
        expect(details, findsOneWidget);

        await tester.dragFrom(
          empty(tester),
          const Offset(-80, 40),
          kind: PointerDeviceKind.mouse,
        );
        await tester.pumpAndSettle();
        expect(details, findsOneWidget);

        await click(tester);
        expect(details, findsNothing);
      });
    }

    testWidgets('with none open it does nothing', (tester) async {
      await createTrip();
      await openTrip(tester);
      final before = camera(tester);
      await click(tester);
      expect(camera(tester).center, before.center);
      expect(find.byType(TripMap), findsOneWidget);
    });
  });

  group('the day and the trip', () {
    testWidgets('another day keeps the same map, framed on its stops', (
      tester,
    ) async {
      await createTrip();
      await openTrip(tester);
      final map = tester.state(find.byType(FlutterMap));

      await tapKey(tester, 'day-2');
      expect(dayTitle(tester), 'Day 2');
      expect(tester.state(find.byType(FlutterMap)), same(map));
      expect(marker('Siena').hitTestable(), findsOneWidget);
    });

    testWidgets('the map of the trip is framed once every day is read', (
      tester,
    ) async {
      await createTrip();
      final secondDay = Completer<void>();
      await openTrip(
        tester,
        overrides: [
          dayStopsProvider.overrideWith((ref, dayId) async {
            if (dayId == dayIds[1]) await secondDay.future;
            return (await ref.watch(stopRepositoryProvider.future))
                .stopsOfDay(dayId);
          }),
        ],
      );
      await tester.tap(marker('Duomo'));
      await tester.pumpAndSettle();
      final before = camera(tester);

      await tester.tap(tripView);
      await tester.pumpAndSettle();
      expect(camera(tester).center, before.center);
      expect(camera(tester).zoom, before.zoom);

      secondDay.complete();
      await tester.pumpAndSettle();
      expect(marker('Siena').hitTestable(), findsOneWidget);
    });

    testWidgets('with a stop open, the map of the trip shows every day', (
      tester,
    ) async {
      await createTrip();
      await openTrip(tester);
      await tester.tap(marker('Duomo'));
      await tester.pumpAndSettle();

      await tester.tap(tripView);
      await tester.pumpAndSettle();
      expect(openStop(tester), slots['Duomo']);
      expect(marker('Siena').hitTestable(), findsOneWidget);
    });

    testWidgets('the map of the trip shows every day; a stop of another day '
        'opens it', (tester) async {
      await createTrip();
      await openTrip(tester);

      await tester.tap(tripView);
      await tester.pumpAndSettle();
      expect(marker('Siena'), findsOneWidget);

      await tester.tap(marker('Siena'));
      await tester.pumpAndSettle();
      expect(dayTitle(tester), 'Day 2');
    });

    testWidgets('a leg without a route is a straight dashed line, and the '
        'map says so', (tester) async {
      await createTrip();
      await openTrip(tester);

      // Only from the Duomo to the Corridor: Lunch has no position.
      expect(lines(tester), hasLength(1));
      expect(lines(tester).single.pattern, isNot(const StrokePattern.solid()));
      expect(
        find.text('Dashed: as the crow flies, not the road'),
        findsOneWidget,
      );
    });

    testWidgets('the leg open in the list is highlighted on the map', (
      tester,
    ) async {
      await createTrip(routed: true);
      await openTrip(tester);
      double widest() =>
          lines(tester).map((line) => line.strokeWidth).reduce(max);

      expect(lines(tester).single.pattern, const StrokePattern.solid());
      expect(widest(), 5);
      expect(
        find.text('Dashed: as the crow flies, not the road'),
        findsNothing,
      );

      await tapKey(
        tester,
        'leg-${slots['Duomo']!.value}-${slots['Vasari Corridor']!.value}',
      );
      expect(find.byType(LegPanel), findsOneWidget);
      expect(widest(), 7);
    });

    testWidgets('with a leg open, the routes of its other plans show in grey '
        'under it; the map of the trip leaves them out (F1.6)', (tester) async {
      await createTrip(routed: true);
      final store = await EntityStore.open(database);
      final legs = LegRepository(store);
      final day = dayIds.first;
      Future<DayLeg> leg() async => (await legs.legsOfDay(
        day,
        await StopRepository(store).stopsOfDay(day),
      )).firstWhere((leg) => leg.from.slotId == slots['Duomo']);
      final byBike = (await leg()).routeOf(
        const RouteCalculation(
          geometry: '_kh`sAojjiTo~mT~moZ',
          durationMin: 5,
          distanceM: 1200,
        ),
        mode: LegMode.bike,
        provider: 'valhalla-fossgis',
        now: DateTime.utc(2026, 12, 22, 10),
      );
      // One with a route, one without.
      for (final (mode, route) in [
        (LegMode.bike, byBike),
        (LegMode.bus, null),
      ]) {
        await legs.addPlan(
          tripId: trip,
          dayId: day,
          leg: await leg(),
          mode: mode,
          route: route,
        );
      }
      await openTrip(tester);
      expect(lines(tester), hasLength(1));

      await tapKey(
        tester,
        'leg-${slots['Duomo']!.value}-${slots['Vasari Corridor']!.value}',
      );
      final [other, inUse] = lines(tester);
      expect(inUse.strokeWidth, 7);
      expect(other.strokeWidth, 3);
      expect(other.pattern, const StrokePattern.solid());
      expect(
        other.color,
        Theme.of(tester.element(find.byType(TripMap))).colorScheme.outline,
      );

      await tester.tap(tripView);
      await tester.pumpAndSettle();
      expect(lines(tester), hasLength(1));
    });
  });

  group('the map frames the same again when its size changes', () {
    /// Where the stop called [name] is on the map, from its top left.
    Offset at(WidgetTester tester, Coordinates point) =>
        camera(tester).latLngToScreenOffset(LatLng(point.lat, point.lon));

    void expectSame(WidgetTester tester, MapCamera before) {
      expect(camera(tester).zoom, closeTo(before.zoom, 1e-6));
      expect(
        camera(tester).center.latitude,
        closeTo(before.center.latitude, 1e-6),
      );
      expect(
        camera(tester).center.longitude,
        closeTo(before.center.longitude, 1e-6),
      );
    }

    const florence = Coordinates(lat: 43.7696, lon: 11.2558);
    const gimignano = Coordinates(lat: 43.4677, lon: 11.0430);

    const towns = [
      ('Florence', florence),
      ('Siena', _siena),
      ('Greve', Coordinates(lat: 43.5838, lon: 11.3166)),
      ('San Gimignano', gimignano),
    ];

    /// Day 3 goes to [places], by default to four towns of which the third is
    /// inside the area of the others.
    Future<void> createCities([
      List<(String, Coordinates)> places = towns,
    ]) async {
      await createTrip();
      final stops = StopRepository(await EntityStore.open(database));
      for (final (name, at) in places) {
        await stops.addStop(
          tripId: trip,
          dayId: dayIds[2],
          name: name,
          place: PlaceSnapshot(name: name, coordinates: at),
        );
      }
    }

    testWidgets('a phone turned on its side: every stop of the day', (
      tester,
    ) async {
      await createCities();
      await openTrip(tester, size: const Size(411, 914), showMap: true);
      await tapKey(tester, 'day-3');
      final upright = camera(tester).zoom;

      await resize(tester, const Size(914, 411));

      expect(camera(tester).zoom, lessThan(upright - 1));
      final map = Offset.zero & tester.getSize(find.byType(TripMap));
      for (final point in [florence, _siena, gimignano]) {
        expect(map.deflate(16).contains(at(tester, point)), isTrue);
      }
      final turned = camera(tester);
      await tapKey(tester, 'mapFrame');
      expectSame(tester, turned);
    });

    // A bug: the tiles stayed those of the view from before, too large or
    // too small and with the sides empty, until the map was moved.
    testWidgets('with the tiles of the new view', (tester) async {
      await createCities();
      await openTrip(
        tester,
        size: const Size(411, 914),
        showMap: true,
        baseMap: (_) async => tiledBaseMap(),
      );
      await tapKey(tester, 'day-3');
      expectTiled(tester);

      for (final size in const [Size(914, 411), Size(411, 914)]) {
        await resize(tester, size);
        expectTiled(tester);
      }
    });

    for (final (how, move) in <(String, Future<void> Function(WidgetTester))>[
      (
        'dragged',
        (tester) =>
            tester.drag(find.byType(FlutterMap), const Offset(-120, 90)),
      ),
      ('zoomed with "+"', (tester) => tapKey(tester, 'mapZoomIn')),
    ]) {
      testWidgets('a map $how by the user stays where it is, until "Fit the '
          'day"', (tester) async {
        await createTrip();
        await openTrip(tester);
        await move(tester);
        await tester.pumpAndSettle();
        final left = camera(tester);

        await resize(tester, _tablet);
        expectSame(tester, left);

        await tapKey(tester, 'mapFrame');
        await resize(tester, const Size(1920, 900));
        final framed = camera(tester);
        await tapKey(tester, 'mapFrame');
        expectSame(tester, framed);
      });
    }

    testWidgets('the whole trip', (tester) async {
      await createTrip();
      await openTrip(tester, size: _tablet);
      await tester.tap(tripView);
      await tester.pumpAndSettle();
      final before = camera(tester);

      await resize(tester, const Size(1920, 900));

      final framed = camera(tester);
      expect(framed.zoom, isNot(closeTo(before.zoom, 0.01)));
      await tapKey(tester, 'mapFrame');
      expectSame(tester, framed);
    });

    testWidgets('while the map moves to a stop from far away: as close as '
        'without the change', (tester) async {
      await createTrip();
      await openTrip(tester);
      for (var i = 0; i < 6; i++) {
        await tapKey(tester, 'mapZoomOut');
      }
      expect(camera(tester).zoom, lessThan(11));

      await tester.tap(find.byKey(Key('stop-${slots['Duomo']!.value}')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 150));
      await resize(tester, const Size(1920, 900));

      expect(camera(tester).zoom, closeTo(14, 1e-6));
    });

    testWidgets('the stop open, beside its details, and also once they are '
        'closed', (tester) async {
      await createTrip();
      await openTrip(tester, size: const Size(1920, 900));
      await tester.tap(marker('Duomo'));
      await tester.pumpAndSettle();
      final zoom = camera(tester).zoom;

      await resize(tester, _desktop);
      double middle(double from) =>
          (from + tester.getSize(find.byType(TripMap)).width) / 2;
      expect(camera(tester).zoom, zoom);
      expect(at(tester, _duomo).dx, closeTo(middle(440), 40));

      await tapKey(tester, 'closeStopDetail');
      expect(find.byType(StopDetailPanel), findsNothing);
      await resize(tester, const Size(1920, 900));
      expect(camera(tester).zoom, zoom);
      expect(at(tester, _duomo).dx, closeTo(middle(0), 40));
      // Framed with the Uffizi, it would be higher up.
      expect(at(tester, _duomo).dy, closeTo(450, 60));
    });

    testWidgets('the leg open in the list', (tester) async {
      await createTrip();
      await openTrip(tester, size: _tablet);
      await tapKey(
        tester,
        'leg-${slots['Duomo']!.value}-${slots['Vasari Corridor']!.value}',
      );
      await resize(tester, _desktop);

      final map = tester.getSize(find.byType(TripMap));
      for (final point in [_duomo, _uffizi]) {
        expect(at(tester, point).dx, inInclusiveRange(440, map.width));
        expect(at(tester, point).dy, inInclusiveRange(0, map.height));
      }
      // As when the leg opens on a window of this size.
      final resized = camera(tester).zoom;
      await tapKey(tester, 'closeLegDetail');
      await tapKey(tester, 'mapFrame');
      await tapKey(
        tester,
        'leg-${slots['Duomo']!.value}-${slots['Vasari Corridor']!.value}',
      );
      expect(resized, closeTo(camera(tester).zoom, 1e-6));
    });

    testWidgets('at once, without the animation', (tester) async {
      await createTrip();
      await openTrip(tester);
      tester.view.physicalSize = const Size(1000, 500);
      await tester.pump();
      await tester.pump();
      final soon = camera(tester);
      await tester.pumpAndSettle();
      expectSame(tester, soon);
      expect(tester.binding.transientCallbackCount, 0);
    });

    testWidgets('the keyboard on screen does not count: nothing moves when it '
        'comes and goes; turned meanwhile, the map is framed after', (
      tester,
    ) async {
      await createTrip();
      await openTrip(tester, size: _tablet);
      final before = camera(tester);
      final height = tester.getSize(find.byType(TripMap)).height;

      Future<void> keyboard(double inset) async {
        tester.view.viewInsets = FakeViewPadding(bottom: inset);
        await tester.pumpAndSettle();
      }

      await keyboard(150);
      await keyboard(300);
      expect(tester.getSize(find.byType(TripMap)).height, height - 300);
      expectSame(tester, before);
      await keyboard(150);
      await keyboard(0);
      expectSame(tester, before);

      await keyboard(300);
      await resize(tester, const Size(800, 900));
      expectSame(tester, before);
      await keyboard(0);
      final after = camera(tester);
      await tapKey(tester, 'mapFrame');
      expectSame(tester, after);
    });

    // A bug: with "Offline" on the map the same size was framed from further
    // away, on tiles never downloaded: a part of the map went empty.
    group('and with "Offline" as without it', () {
      const upright = Size(411, 914);
      const onItsSide = Size(914, 411);
      const lower = Size(914, 363);
      final label = find.byKey(const Key('mapOffline'));
      final markers = find.byWidgetPredicate(
        (widget) => switch (widget.key) {
          ValueKey<String>(:final value) =>
            value.startsWith('mapStop-') || value.startsWith('mapGroup-'),
          _ => false,
        },
      );

      /// Opens the map on the four towns, online; the network goes when
      /// the value returned becomes true.
      Future<ValueNotifier<bool>> openCities(
        WidgetTester tester,
        Size size, {
        double textScale = 1,
      }) async {
        final offline = ValueNotifier(false);
        addTearDown(offline.dispose);
        await createCities();
        await openTrip(
          tester,
          size: size,
          showMap: size.width < 600,
          textScale: textScale,
          baseMap: (_) async => BaseMap(
            layer: const SizedBox.shrink(),
            offline: offline,
            attribution: plainBaseMap().attribution,
          ),
        );
        await tapKey(tester, 'day-3');
        return offline;
      }

      for (final (device, size, textScale) in [
        ('a phone', upright, 1.0),
        ('a phone on its side', onItsSide, 1.0),
        ('a phone on its side, less the bars of the system', lower, 1.0),
        ('a phone, with system text at 200%', upright, 2.0),
        ('a narrow window', const Size(640, 560), 1.0),
      ]) {
        testWidgets('on $device: it comes over the view there is, covers no '
            'stop, and "Fit the day" changes nothing', (tester) async {
          final offline = await openCities(tester, size, textScale: textScale);
          final framed = camera(tester);
          await tapKey(tester, 'mapFrame');
          expectSame(tester, framed);

          offline.value = true;
          await tester.pumpAndSettle();
          expectSame(tester, framed);
          expect(markers, findsAtLeast(2));
          for (final marker in markers.evaluate()) {
            final stop = tester
                .getRect(find.byWidget(marker.widget))
                .deflate(1);
            for (final over in [
              label,
              find.byKey(const Key('mapView')),
              find.byKey(const Key('mapLayers')),
              find.byType(HonestyLabel).last,
            ]) {
              expect(
                stop.overlaps(tester.getRect(over)),
                isFalse,
                reason: '${marker.widget.key} $over',
              );
            }
          }

          await tapKey(tester, 'mapFrame');
          expectSame(tester, framed);

          offline.value = false;
          await tester.pumpAndSettle();
          expect(label, findsNothing);
          expectSame(tester, framed);
        });
      }

      // Too low for the controls above and below, not for those on the right.
      testWidgets('on a map too low for all of the controls, the stops keep '
          'clear of the zoom', (tester) async {
        await createCities(const [
          ('Pisa', Coordinates(lat: 43.7159, lon: 10.4019)),
          ('Arezzo', Coordinates(lat: 43.4632, lon: 11.8796)),
        ]);
        await openTrip(tester, size: const Size(914, 300));
        await tapKey(tester, 'day-3');
        final zoom = tester
            .getRect(find.byKey(const Key('mapZoomIn')))
            .expandToInclude(tester.getRect(find.byKey(const Key('mapFrame'))));
        expect(markers, findsNWidgets(2));
        for (final marker in markers.evaluate()) {
          expect(
            tester
                .getRect(find.byWidget(marker.widget))
                .deflate(1)
                .overlaps(zoom),
            isFalse,
            reason: '${marker.widget.key}',
          );
        }
      });

      for (final (how, size, other) in [
        ('upright', upright, onItsSide),
        ('on its side', onItsSide, upright),
      ]) {
        testWidgets('a phone $how turned twice without network: the view it '
            'had', (tester) async {
          final offline = await openCities(tester, size);
          final framed = camera(tester);

          offline.value = true;
          await resize(tester, other);
          // Upright, the list of the day comes first.
          if (other == upright) await tapKey(tester, 'tripTabMap');
          expect(camera(tester).zoom, isNot(closeTo(framed.zoom, 0.5)));
          await resize(tester, size);

          expect(label, findsOneWidget);
          expectSame(tester, framed);
        });
      }
    });
  });

  group('a trip without a stop on the map opens on its destination (F1.7)', () {
    const dublin = Coordinates(lat: 53.34933, lon: -6.26056);
    const tuscany = Coordinates(lat: 43.45890, lon: 11.13896);
    const toDublin = PlaceSnapshot(name: 'Dublin', coordinates: dublin);
    const toTuscany = PlaceSnapshot(
      name: 'Tuscany',
      coordinates: tuscany,
      extentKm: 140,
    );
    late EntityId day;

    /// A trip of 2 days with [destinations] and a stop without a position.
    Future<void> createEmptyTrip(List<PlaceSnapshot> destinations) async {
      final store = await EntityStore.open(database);
      final trips = TripRepository(store);
      trip = await trips.createTrip(
        TripDraft(
          type: SegmentType.itinerary,
          name: 'Trip',
          dayCount: 2,
          destinations: destinations,
          timezone: 'Europe/Rome',
          currency: 'EUR',
        ),
      );
      dayIds = [for (final day in await trips.days(trip)) day.id];
      day = dayIds.first;
      slots = {
        'Lunch': await StopRepository(store)
            .addStop(tripId: trip, dayId: day, name: 'Lunch'),
      };
    }

    ProviderContainer container(WidgetTester tester) =>
        ProviderScope.containerOf(tester.element(find.byType(TripMap)));

    Future<void> setDestinations(
      WidgetTester tester,
      List<PlaceSnapshot> destinations,
    ) async {
      await container(tester).read(tripDestinationsProvider(trip).future);
      await container(tester)
          .read(tripDestinationsProvider(trip).notifier)
          .change((_) => destinations);
      await tester.pumpAndSettle();
    }

    /// Adds a stop at [at] to the day [dayId], as another screen does.
    Future<void> addStop(
      WidgetTester tester,
      EntityId dayId,
      Coordinates at,
    ) async {
      final stops = StopRepository(await EntityStore.open(database));
      await stops.addStop(
        tripId: trip,
        dayId: dayId,
        name: 'Stop',
        place: PlaceSnapshot(name: 'Stop', coordinates: at),
      );
      container(tester).invalidate(dayStopsProvider(dayId));
      await tester.pumpAndSettle();
    }

    /// Deletes the last stop of the first day, as another screen does.
    Future<void> deleteLastStop(WidgetTester tester) async {
      final stops = StopRepository(await EntityStore.open(database));
      await stops.deleteStop((await stops.stopsOfDay(day)).last.slotId);
      container(tester).invalidate(dayStopsProvider(day));
      await tester.pumpAndSettle();
    }

    /// The part of the map for the destination: beside the details, if any,
    /// and at least 16 px inside.
    Rect free(WidgetTester tester) => EdgeInsets.fromLTRB(
      tester.widget<TripMap>(find.byType(TripMap)).coveredLeft + 16,
      16,
      16,
      16,
    ).deflateRect(Offset.zero & tester.getSize(find.byType(TripMap)));

    /// The area [km] around [centre], on the map.
    Rect areaOf(WidgetTester tester, Coordinates centre, int km) {
      final up = km / 111.2;
      final across = up / cos(centre.lat * pi / 180);
      Offset at(double lat, double lon) =>
          camera(tester).latLngToScreenOffset(LatLng(lat, lon));
      return Rect.fromPoints(
        at(centre.lat + up, centre.lon - across),
        at(centre.lat - up, centre.lon + across),
      );
    }

    /// True if the map shows a whole area, as large as it can be.
    void expectWhole(WidgetTester tester, Rect area) {
      final room = free(tester);
      expect(
        room.inflate(0.5).expandToInclude(area),
        room.inflate(0.5),
        reason: '$area in $room',
      );
      expect(
        min(room.width - area.width, room.height - area.height),
        closeTo(0, 0.5),
        reason: '$area in $room',
      );
    }

    /// True if the map shows a point, at the zoom of a point.
    void expectOn(WidgetTester tester, Coordinates at) {
      expect(camera(tester).zoom, 12);
      expect(
        free(
          tester,
        ).contains(camera(tester).latLngToScreenOffset(LatLng(at.lat, at.lon))),
        isTrue,
      );
    }

    bool onWorld(WidgetTester tester) =>
        camera(tester).center == const LatLng(30, 0) &&
        camera(tester).zoom == 2;

    for (final (device, size) in [('desktop', _desktop), ('phone', _phone)]) {
      testWidgets('a point: close to it, $device', (tester) async {
        await createEmptyTrip([toDublin]);
        await openTrip(tester, size: size, showMap: size == _phone);
        expectOn(tester, dublin);

        await tapKey(tester, 'mapZoomIn');
        await tapKey(tester, 'mapFrame');
        expectOn(tester, dublin);
      });

      for (final (what, centre, km) in [
        ('a city', dublin, 12),
        ('a region', tuscany, 140),
        ('"500 km or more"', const Coordinates(lat: 42.6, lon: 12.7), 500),
        (
          'across the 180th meridian',
          const Coordinates(lat: -17.7, lon: 178),
          400,
        ),
      ]) {
        testWidgets('$what: the whole area and no more, $device', (
          tester,
        ) async {
          await createEmptyTrip([
            PlaceSnapshot(name: what, coordinates: centre, extentKm: km),
          ]);
          await openTrip(tester, size: size, showMap: size == _phone);

          final north = Coordinates(
            lat: centre.lat + km / 111.2,
            lon: centre.lon,
          );
          expect(centre.distanceTo(north) / 1000, closeTo(km, km / 100));
          expectWhole(tester, areaOf(tester, centre, km));
        });
      }
    }

    testWidgets('beside the details of a stop with only a name: the whole area '
        'too', (tester) async {
      await createEmptyTrip([toTuscany]);
      await openTrip(tester);
      final whole = areaOf(tester, tuscany, 140);
      expectWhole(tester, whole);

      await tapKey(tester, 'stop-${slots['Lunch']!.value}');

      expect(
        tester.widget<TripMap>(find.byType(TripMap)).coveredLeft,
        greaterThan(200),
      );
      final beside = areaOf(tester, tuscany, 140);
      expect(beside.left, greaterThan(whole.left));
      expectWhole(tester, beside);
    });

    group('its marker', () {
      final pin = find.byKey(const Key('mapDestination'));

      /// The name on the marker, with what the screen readers say.
      void expectMarked(WidgetTester tester, String name, Coordinates at) {
        final text = find.descendant(of: pin, matching: find.text(name));
        expect(text, findsOneWidget);
        expect(find.bySemanticsLabel('Destination: $name'), findsOneWidget);
        expect(
          (tester.getCenter(pin) -
                  tester.getTopLeft(find.byType(TripMap)) -
                  camera(tester).latLngToScreenOffset(LatLng(at.lat, at.lon)))
              .distance,
          lessThan(1),
        );
      }

      for (final (what, destination, at) in [
        ('a point', toDublin, dublin),
        ('an area', toTuscany, tuscany),
      ]) {
        testWidgets('has the name at the centre of $what', (tester) async {
          await createEmptyTrip([destination]);
          await openTrip(tester);
          expectMarked(tester, destination.name, at);
          await tester.tap(tripView);
          await tester.pumpAndSettle();
          expectMarked(tester, destination.name, at);
        });
      }

      testWidgets('of several destinations only the first with a position has '
          'it', (tester) async {
        await createEmptyTrip([
          const PlaceSnapshot(name: 'Home of Aiko'),
          toDublin,
          toTuscany,
        ]);
        await openTrip(tester);
        expect(pin, findsOneWidget);
        expectMarked(tester, 'Dublin', dublin);

        await setDestinations(tester, [toTuscany, toDublin]);
        expect(pin, findsOneWidget);
        expectMarked(tester, 'Tuscany', tuscany);
      });

      testWidgets('goes with the first stop with a position, and comes back '
          'without it', (tester) async {
        await createEmptyTrip([toDublin]);
        await openTrip(tester);
        expect(pin, findsOneWidget, reason: 'the stop has only a name');

        await addStop(tester, day, _siena);
        expect(pin, findsNothing);
        await tapKey(tester, 'day-2');
        expect(pin, findsNothing, reason: 'nor on an empty day');
        await tapKey(tester, 'day-1');
        await deleteLastStop(tester);
        expect(pin, findsOneWidget);
      });

      testWidgets('is not there without a position', (tester) async {
        await createEmptyTrip([const PlaceSnapshot(name: 'Home of Aiko')]);
        await openTrip(tester);
        expect(pin, findsNothing);
      });

      testWidgets('lets the taps through: one closes the details of a stop', (
        tester,
      ) async {
        await createEmptyTrip([toDublin]);
        await openTrip(tester);
        await tapKey(tester, 'stop-${slots['Lunch']!.value}');
        double covered() =>
            tester.widget<TripMap>(find.byType(TripMap)).coveredLeft;
        expect(covered(), greaterThan(0));

        await tester.tapAt(tester.getCenter(pin));
        // As long as the map waits for a second tap.
        await tester.pump(const Duration(milliseconds: 400));
        await tester.pumpAndSettle();
        expect(covered(), 0);
      });

      for (final scale in [1.0, 2.0]) {
        testWidgets('a long name takes two lines and is cut, on a phone with '
            'the text at ${(scale * 100).round()}%', (tester) async {
          const name =
              'Parco nazionale delle Foreste Casentinesi, Monte Falterona e '
              'Campigna, tra la Toscana e la Romagna';
          await createEmptyTrip([
            const PlaceSnapshot(name: name, coordinates: dublin),
          ]);
          await openTrip(tester, size: _phone, showMap: true, textScale: scale);

          expectMarked(tester, name, dublin);
          final text = tester.renderObject<RenderParagraph>(
            find.descendant(
              of: find.descendant(of: pin, matching: find.text(name)),
              matching: find.byType(RichText),
            ),
          );
          expect(text.didExceedMaxLines, isTrue);
          final panel = tester.getRect(pin);
          final map = tester.getRect(find.byType(TripMap));
          expect(map.deflate(16).expandToInclude(panel), map.deflate(16));
          expect(panel.height, greaterThan(40 * scale));
          expect(tester.takeException(), isNull);
        });
      }
    });

    testWidgets('a window made wider, then narrower, frames the whole area '
        'again', (tester) async {
      await createEmptyTrip([
        const PlaceSnapshot(
          name: 'Toscana',
          coordinates: Coordinates(lat: 43.459, lon: 11.139),
          extentKm: 136,
        ),
      ]);
      await openTrip(tester, size: const Size(960, 1009));
      expect(camera(tester).zoom, closeTo(7.78, 0.01));

      await resize(tester, const Size(1920, 1009));
      final wide = camera(tester).zoom;
      expect(wide, greaterThan(8.2));
      await tapKey(tester, 'mapFrame');
      expect(camera(tester).zoom, closeTo(wide, 1e-6));
      await resize(tester, const Size(960, 1009));
      expect(camera(tester).zoom, closeTo(7.78, 0.01));
    });

    testWidgets('the first destination with a position counts', (tester) async {
      await createEmptyTrip([
        const PlaceSnapshot(name: 'Home of Aiko'),
        toDublin,
        toTuscany,
      ]);
      await openTrip(tester);
      expectOn(tester, dublin);
    });

    testWidgets('without a destination with a position it shows the world', (
      tester,
    ) async {
      await createEmptyTrip([const PlaceSnapshot(name: 'Home of Aiko')]);
      await openTrip(tester);
      expect(onWorld(tester), isTrue);
      await tapKey(tester, 'mapFrame');
      expect(onWorld(tester), isTrue);
    });

    testWidgets('a destination added, then changed, moves a map left where it '
        'was', (tester) async {
      await createEmptyTrip([]);
      await openTrip(tester);
      expect(onWorld(tester), isTrue);

      await setDestinations(tester, [toDublin]);
      expectOn(tester, dublin);
      await setDestinations(tester, [toTuscany]);
      expect(camera(tester).zoom, lessThan(12));
      expect(camera(tester).center.latitude, closeTo(tuscany.lat, 1));
      // Taken away: there is nowhere else to go.
      final before = camera(tester).center;
      await setDestinations(tester, []);
      expect(camera(tester).center, before);
    });

    Future<void> key(WidgetTester tester, LogicalKeyboardKey key) async {
      Focus.of(tester.element(find.byType(PolylineLayer<Object>)))
          .requestFocus();
      await tester.pump();
      await tester.sendKeyDownEvent(key);
      await tester.pump(const Duration(milliseconds: 200));
      await tester.sendKeyUpEvent(key);
    }

    for (final (how, move) in <(String, Future<void> Function(WidgetTester))>[
      (
        'dragged',
        (tester) =>
            tester.drag(find.byType(FlutterMap), const Offset(-120, 90)),
      ),
      (
        'pinched',
        (tester) async {
          final middle = tester.getCenter(find.byType(FlutterMap));
          final a = await tester.startGesture(middle - const Offset(30, 0));
          final b = await tester.startGesture(
            middle + const Offset(30, 0),
            pointer: 7,
          );
          for (var step = 0; step < 5; step++) {
            await a.moveBy(const Offset(-15, 0));
            await b.moveBy(const Offset(15, 0));
            await tester.pump(const Duration(milliseconds: 16));
          }
          await a.up();
          await b.up();
        },
      ),
      (
        'zoomed with the wheel',
        (tester) async {
          final mouse = TestPointer(9, PointerDeviceKind.mouse);
          await tester.sendEventToBinding(
            mouse.hover(tester.getCenter(find.byType(FlutterMap))),
          );
          await tester.sendEventToBinding(mouse.scroll(const Offset(0, -200)));
        },
      ),
      ('moved with an arrow', (t) => key(t, LogicalKeyboardKey.arrowRight)),
      ('zoomed with the key "+"', (t) => key(t, LogicalKeyboardKey.numpadAdd)),
      ('zoomed with "+"', (tester) => tapKey(tester, 'mapZoomIn')),
      (
        'zoomed with "+" then "−"',
        (tester) async {
          await tapKey(tester, 'mapZoomIn');
          await tapKey(tester, 'mapZoomOut');
        },
      ),
    ]) {
      testWidgets('a map $how stays where it is when a destination is added, '
          'until "Fit the day"', (tester) async {
        await createEmptyTrip([]);
        await openTrip(tester);
        await move(tester);
        await tester.pumpAndSettle();
        final left = camera(tester);
        if (how != 'zoomed with "+" then "−"') {
          expect((left.center, left.zoom), isNot((const LatLng(30, 0), 2.0)));
        }

        await setDestinations(tester, [toDublin]);
        expect(camera(tester).center, left.center);
        expect(camera(tester).zoom, left.zoom);
        // Nor for another day, as empty.
        await tapKey(tester, 'day-2');
        expect(camera(tester).center, left.center);

        await tapKey(tester, 'mapFrame');
        expectOn(tester, dublin);
        await setDestinations(tester, [toTuscany]);
        expect(camera(tester).center.latitude, closeTo(tuscany.lat, 1));
      });
    }

    testWidgets('"Fit the day" forgets that the map was moved also with '
        'nothing to frame', (tester) async {
      await createEmptyTrip([]);
      await openTrip(tester);
      await tapKey(tester, 'mapZoomIn');
      await tapKey(tester, 'mapFrame');
      await setDestinations(tester, [toDublin]);
      expectOn(tester, dublin);
    });

    testWidgets('from the first stop with a position the map frames the stops, '
        'and the destination no longer counts', (tester) async {
      await createEmptyTrip([toDublin]);
      await openTrip(tester);
      await addStop(tester, day, _siena);
      // One stop alone keeps the zoom.
      expect(camera(tester).zoom, 12);
      expect(camera(tester).center.latitude, closeTo(_siena.lat, 0.1));

      final before = camera(tester);
      await setDestinations(tester, [toTuscany]);
      expect(camera(tester).center, before.center);
      // An empty day keeps the map where it is, as always.
      await tapKey(tester, 'day-2');
      expect(camera(tester).center, before.center);
      await tapKey(tester, 'mapFrame');
      expect(camera(tester).center, before.center);
      expect(camera(tester).zoom, before.zoom);
    });

    testWidgets('a map moved by the user goes to the first stop with a '
        'position; without it, it stays there', (tester) async {
      await createEmptyTrip([toDublin]);
      await openTrip(tester);
      await tester.drag(find.byType(FlutterMap), const Offset(-120, 90));
      await tester.pumpAndSettle();
      await addStop(tester, day, _siena);
      final onStop = camera(tester);
      expect(onStop.center.latitude, closeTo(_siena.lat, 0.1));

      await deleteLastStop(tester);
      expect(camera(tester).center, onStop.center);
      await tapKey(tester, 'mapFrame');
      expectOn(tester, dublin);
    });

    testWidgets('once the last stop with a position goes, the map is on the '
        'destination again', (tester) async {
      await createEmptyTrip([toDublin]);
      await openTrip(tester);
      await addStop(tester, day, _siena);
      expect(camera(tester).center.latitude, closeTo(_siena.lat, 0.1));

      await deleteLastStop(tester);
      expectOn(tester, dublin);
    });

    testWidgets('the map of the trip goes to the destination too', (
      tester,
    ) async {
      await createEmptyTrip([toDublin]);
      await openTrip(tester);
      await tester.tap(tripView);
      await tester.pumpAndSettle();
      expectOn(tester, dublin);

      await tapKey(tester, 'mapZoomIn');
      await tester.tap(find.byTooltip('Fit the trip'));
      await tester.pumpAndSettle();
      expectOn(tester, dublin);
    });

    testWidgets('another day that cannot be read does not leave the map '
        'empty', (tester) async {
      await createEmptyTrip([toDublin]);
      await openTrip(
        tester,
        overrides: [
          dayStopsProvider.overrideWith((ref, dayId) async {
            if (dayId == dayIds.last) throw Exception('Damaged');
            return (await ref.watch(stopRepositoryProvider.future))
                .stopsOfDay(dayId);
          }),
        ],
      );
      expectOn(tester, dublin);
    });

    for (final (device, size) in [('desktop', _desktop), ('phone', _phone)]) {
      testWidgets('back from "Destinations" the map is on the first one of '
          'now, $device', (tester) async {
        await createEmptyTrip([toTuscany, toDublin]);
        await openTrip(tester, size: size, showMap: size == _phone);
        expect(camera(tester).center.latitude, closeTo(tuscany.lat, 1));

        await tapKey(tester, 'tripMenu');
        await tapKey(tester, 'tripDestinations');
        await tapKey(tester, 'destinationRemove-0');
        await tester.pageBack();
        await tester.pumpAndSettle();
        expectOn(tester, dublin);
      });
    }

    testWidgets('a stop only on another day: the empty day does not go to the '
        'destination', (tester) async {
      await createEmptyTrip([toDublin]);
      await StopRepository(await EntityStore.open(database)).addStop(
        tripId: trip,
        dayId: dayIds.last,
        name: 'Siena',
        place: const PlaceSnapshot(name: 'Siena', coordinates: _siena),
      );
      await openTrip(tester);
      expect(onWorld(tester), isTrue);
    });
  });

  group('the look of the base map', () {
    testWidgets('has the theme and the language of the app, also when they '
        'change', (tester) async {
      final looks = <MapLook>[];
      await createTrip();
      await openTrip(
        tester,
        baseMap: (look) async {
          looks.add(look);
          return plainBaseMap();
        },
      );
      expect(looks, [(dark: false, language: 'en')]);

      ProviderScope.containerOf(tester.element(find.byType(TripMap)))
        ..read(localeProvider.notifier).select(const Locale('it'))
        ..read(themeModeProvider.notifier).select(ThemeMode.dark);
      await tester.pumpAndSettle();
      expect(looks.last, (dark: true, language: 'it'));
    });

    test('is the one asked to the service', () async {
      final map = _AskedMap();
      final container = ProviderContainer.test(
        overrides: [openFreeMapProvider.overrideWith((ref) => map)],
      );
      for (final look in [
        (dark: false, language: 'it'),
        (dark: true, language: 'en'),
      ]) {
        await expectLater(
          container.read(baseMapProvider(look).future),
          throwsA(isA<ServiceFailure>()),
        );
        expect(map.asked.last, look);
      }
    });
  });

  group('controls', () {
    testWidgets('"+", "−" and "Fit the day" move the map', (tester) async {
      await createTrip();
      await openTrip(tester);
      final start = camera(tester);

      await tester.tap(find.byKey(const Key('mapZoomIn')));
      await tester.pump(const Duration(milliseconds: 100));
      expect(camera(tester).zoom, lessThan(start.zoom + 1));
      await tester.pumpAndSettle();
      expect(camera(tester).zoom, closeTo(start.zoom + 1, 1e-6));

      for (final _ in [1, 2]) {
        await tester.tap(find.byKey(const Key('mapZoomOut')));
        await tester.pumpAndSettle();
      }
      expect(camera(tester).zoom, closeTo(start.zoom - 1, 1e-6));

      await tester.tap(find.byKey(const Key('mapFrame')));
      await tester.pumpAndSettle();
      expect(camera(tester).zoom, closeTo(start.zoom, 1e-6));
      expect(
        camera(tester).center.latitude,
        closeTo(start.center.latitude, 1e-6),
      );
    });

    testWidgets('with the keyboard: + and − zoom', (tester) async {
      await createTrip();
      await openTrip(tester);
      final start = camera(tester).zoom;
      Focus.of(tester.element(find.byType(PolylineLayer<Object>)))
          .requestFocus();
      await tester.pump();

      await tester.sendKeyEvent(LogicalKeyboardKey.numpadAdd);
      await tester.pumpAndSettle();
      expect(camera(tester).zoom, closeTo(start + 1, 1e-6));

      await tester.sendKeyEvent(LogicalKeyboardKey.numpadSubtract);
      await tester.pumpAndSettle();
      expect(camera(tester).zoom, closeTo(start, 1e-6));
    });

    testWidgets('the map moves at once when animations are reduced', (
      tester,
    ) async {
      await createTrip();
      await openTrip(tester);
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      await tester.pumpAndSettle();
      final start = camera(tester).zoom;

      await tester.tap(find.byKey(const Key('mapZoomIn')));
      await tester.pump();
      expect(camera(tester).zoom, closeTo(start + 1, 1e-6));
    });
  });

  group('offline and errors', () {
    testWidgets('offline, the map says only the areas already seen are '
        'shown', (tester) async {
      await createTrip();
      await openTrip(tester, baseMap: (_) async => plainBaseMap(offline: true));

      expect(
        find.text('Offline: only the areas already seen are shown'),
        findsOneWidget,
      );
    });

    final label = find.byKey(const Key('mapOffline'));
    TransportResponse online(Uri uri) => jsonAnswer(const {});

    testWidgets('back online, "Offline" goes on its own, without touching the '
        'map', (tester) async {
      final transport = FakeTransport.offline();
      await createTrip();
      await openTrip(tester, baseMap: (_) => offlineBaseMap(transport));

      await tester.pump(const Duration(seconds: 15));
      await tester.pumpAndSettle();
      expect(transport.requests, hasLength(1));
      expect(label, findsOneWidget);

      transport.handler = online;
      await tester.pump(const Duration(seconds: 30));
      await tester.pumpAndSettle();
      expect(label, findsNothing);
      await tester.pump(const Duration(minutes: 10));
      expect(transport.requests, hasLength(2));
    });

    for (final (where, hide, show)
        in <
          (
            String,
            Future<void> Function(WidgetTester),
            Future<void> Function(WidgetTester),
          )
        >[
          (
            'behind "Days"',
            (tester) => tapKey(tester, 'tripTabDays'),
            (tester) => tapKey(tester, 'tripTabMap'),
          ),
          (
            'under another page',
            (tester) async {
              await tapKey(tester, 'tripMenu');
              await tapKey(tester, 'tripDestinations');
            },
            (tester) async {
              await tester.pageBack();
              await tester.pumpAndSettle();
            },
          ),
          (
            'in the background',
            (tester) => background(tester, on: true),
            (tester) => background(tester, on: false),
          ),
        ]) {
      testWidgets('$where the map does not check whether the network is back; '
          'once seen again, it does', (tester) async {
        final transport = FakeTransport.offline();
        await createTrip();
        await openTrip(
          tester,
          size: _phone,
          showMap: true,
          baseMap: (_) => offlineBaseMap(transport),
        );

        await hide(tester);
        await tester.pump(const Duration(minutes: 10));
        expect(transport.requests, isEmpty);

        transport.handler = online;
        await show(tester);
        await tester.pump(const Duration(seconds: 1));
        await tester.pumpAndSettle();
        expect(transport.requests, hasLength(1));
        expect(label, findsNothing);
      });
    }

    testWidgets('back in the foreground after a few seconds the map checks at '
        'once', (tester) async {
      final transport = FakeTransport.offline();
      await createTrip();
      await openTrip(tester, baseMap: (_) => offlineBaseMap(transport));

      await background(tester, on: true);
      await tester.pump(const Duration(seconds: 2));
      transport.handler = online;
      await background(tester, on: false);
      await tester.pump(Duration.zero);
      await tester.pumpAndSettle();

      expect(transport.requests, hasLength(1));
      expect(label, findsNothing);
      // The places are read again.
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('back in the foreground behind "Days" the map does not check '
        'either', (tester) async {
      final transport = FakeTransport.offline();
      await createTrip();
      await openTrip(
        tester,
        size: _phone,
        showMap: true,
        baseMap: (_) => offlineBaseMap(transport),
      );
      await tapKey(tester, 'tripTabDays');

      await background(tester, on: true);
      await background(tester, on: false);
      await tester.pump(const Duration(minutes: 1));

      expect(transport.requests, isEmpty);
    });

    testWidgets('without its style the map keeps the stops clear of what it '
        'says', (tester) async {
      await createTrip();
      await openTrip(
        tester,
        size: _phone,
        showMap: true,
        baseMap: (_) async =>
            throw const ServiceFailure(ServiceFailureKind.noConnection),
      );
      await tapKey(tester, 'mapFrame');
      final said = tester.getRect(find.byKey(const Key('mapUnavailable')));
      for (final stop in [marker('Duomo'), grouped('Uffizi')]) {
        expect(tester.getRect(stop).deflate(1).overlaps(said), isFalse);
      }
    });

    testWidgets('without its style the map says why, and the stops stay', (
      tester,
    ) async {
      await createTrip();
      var failure = const ServiceFailure(ServiceFailureKind.noConnection);
      var asked = 0;
      await openTrip(
        tester,
        baseMap: (_) async {
          asked++;
          throw failure;
        },
      );

      expect(
        find.text('Map not available offline: open it once with a connection'),
        findsOneWidget,
      );
      expect(marker('Duomo'), findsOneWidget);
      // Never asked again on its own.
      await tester.pump(const Duration(minutes: 1));
      expect(asked, 1);

      failure = const ServiceFailure(ServiceFailureKind.busy);
      await tester.tap(
        find.descendant(
          of: find.byKey(const Key('mapUnavailable')),
          matching: find.text('Try again'),
        ),
      );
      await tester.pumpAndSettle();
      expect(asked, 2);
      expect(
        find.text('Map not available: the service is not answering'),
        findsOneWidget,
      );
    });
  });

  group('accessibility', () {
    testWidgets('screen readers hear the map, its markers and its groups', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await createTrip();
      await openTrip(tester);

      expect(find.bySemanticsLabel('Map of day 1, 3 stops'), findsOneWidget);
      expect(find.bySemanticsLabel('Stop 3: Duomo'), findsOneWidget);
      expect(
        find.bySemanticsLabel('2 stops here: Uffizi, Vasari Corridor'),
        findsOneWidget,
      );

      await tester.tap(tripView);
      await tester.pumpAndSettle();
      expect(find.bySemanticsLabel('Map of the trip, 4 stops'), findsOneWidget);
      expect(find.bySemanticsLabel('Day 2, stop 1: Siena'), findsOneWidget);
      semantics.dispose();
    });

    for (final (device, size) in [
      ('small phone', const Size(320, 640)),
      ('desktop', _desktop),
    ]) {
      testWidgets('dark, with system text at 200% on a $device: no overflow', (
        tester,
      ) async {
        await createTrip();
        await openTrip(
          tester,
          size: size,
          showMap: size.width < 600,
          brightness: Brightness.dark,
          textScale: 2,
          baseMap: (_) async => plainBaseMap(offline: true),
        );
        await tester.tap(tripView);
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
      });
    }

    for (final (device, size, textScale) in [
      ('a small phone', const Size(320, 640), 1.0),
      ('a small phone, with system text at 200%', const Size(320, 640), 2.0),
      ('a desktop, with system text at 200%', _desktop, 2.0),
    ]) {
      testWidgets('the credits of the base map are always in full view, on '
          '$device', (tester) async {
        await createTrip();
        await openTrip(
          tester,
          size: size,
          showMap: size.width < 600,
          textScale: textScale,
        );

        final credits = tester.getRect(find.text(plainBaseMap().attribution));
        expect(
          tester.getRect(find.byType(TripMap)).expandToInclude(credits),
          tester.getRect(find.byType(TripMap)),
        );
        for (final other in [
          find.byType(HonestyLabel),
          find.byKey(const Key('mapUnplaced')),
          find.byKey(const Key('mapZoomOut')),
          find.byKey(const Key('mapFrame')),
        ]) {
          expect(
            tester.getRect(other.last).overlaps(credits),
            isFalse,
            reason: '$other',
          );
        }
      });
    }
  });
}
