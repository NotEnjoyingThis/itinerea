// SPDX-License-Identifier: GPL-3.0-or-later

// The map of a trip (F1.7, S06) in the screen of the trip: every flow on a
// real database in memory, as on a device. The base map is a plain
// background: never the network.

import 'dart:async';
import 'dart:math' show max;

import 'package:drift/native.dart';
import 'package:flutter/gestures.dart' show PointerDeviceKind;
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

import '../../support/test_app.dart';

const _phone = Size(390, 844);
const _tablet = Size(900, 800);
const _desktop = Size(1440, 900);

const _uffizi = Coordinates(lat: 43.76783, lon: 11.25529);
const _duomo = Coordinates(lat: 43.77311, lon: 11.25598);
const _siena = Coordinates(lat: 43.31822, lon: 11.33064);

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
    Future<BaseMap> Function(bool dark)? baseMap,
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

    /// The part of the map its controls leave free, more or less.
    Rect free(WidgetTester tester) => const EdgeInsets.fromLTRB(
      16,
      60,
      60,
      16,
    ).deflateRect(Offset.zero & tester.getSize(find.byType(TripMap)));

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
          final view = camera(tester);
          final at = view.latLngToScreenOffset(LatLng(centre.lat, centre.lon));
          final up =
              at.dy -
              view.latLngToScreenOffset(LatLng(north.lat, north.lon)).dy;
          final area = Rect.fromCircle(center: at, radius: up);
          final room = free(tester);
          expect(room.contains(area.topLeft), isTrue, reason: '$area $room');
          expect(
            room.contains(area.bottomRight),
            isTrue,
            reason: '$area $room',
          );
          expect(area.width, greaterThan(room.shortestSide * 0.6));
        });
      }
    }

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
