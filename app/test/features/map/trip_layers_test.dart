// SPDX-License-Identifier: GPL-3.0-or-later

// The layers of the map (F1.7) in the screen of the trip: the button and its
// messages, the markers of the places, the card of a place and the stop it
// becomes. On a real database in memory, as on a device; the places, the
// base map and Nominatim are fakes: never the network.

import 'dart:async';
import 'dart:math' as math;

import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:itinerea/core/database/cache_store.dart';
import 'package:itinerea/core/database/data_database.dart';
import 'package:itinerea/core/database/database_providers.dart';
import 'package:itinerea/core/database/entity_store.dart';
import 'package:itinerea/core/models/ids.dart';
import 'package:itinerea/core/models/place.dart';
import 'package:itinerea/core/models/trip.dart';
import 'package:itinerea/core/providers/map_places.dart';
import 'package:itinerea/core/providers/place_details_lookup.dart';
import 'package:itinerea/features/day/add_stop_sheet.dart';
import 'package:itinerea/features/day/stop_detail_panel.dart';
import 'package:itinerea/features/day/stop_repository.dart';
import 'package:itinerea/features/map/map_layers.dart';
import 'package:itinerea/features/map/place_card.dart';
import 'package:itinerea/features/map/trip_map.dart';
import 'package:itinerea/features/trips/trip_plan.dart';
import 'package:itinerea/features/trips/trip_providers.dart';
import 'package:itinerea/features/trips/trip_repository.dart';
import 'package:itinerea/l10n/generated/app_localizations.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/fake_links.dart';
import '../../support/fake_places.dart';
import '../../support/fake_transport.dart';
import '../../support/test_app.dart';

const _phone = Size(390, 844);
const _desktop = Size(1440, 900);

const _duomo = Coordinates(lat: 43.77311, lon: 11.25598);
const _siena = Coordinates(lat: 43.31822, lon: 11.33064);

/// The point [east] and [south] pixels away from the Duomo on a map at zoom
/// 14, where the map opens on a day with the Duomo alone.
Coordinates _at(double east, double south) {
  const world = 256 * (1 << 14);
  return Coordinates(
    lat:
        _duomo.lat -
        south / (world / 360) * math.cos(_duomo.lat * math.pi / 180),
    lon: _duomo.lon + east / (world / 360),
  );
}

final _toilet = MapPlace(
  kind: PlaceKind.toilets,
  coordinates: _at(-100, -80),
  osmId: 'N1',
);
final _hotel = MapPlace(
  kind: PlaceKind.hotel,
  coordinates: _at(80, 60),
  osmId: 'N2',
  name: 'Hotel Spagna',
);
final _church = MapPlace(
  kind: PlaceKind.church,
  coordinates: _at(100, -60),
  osmId: 'W3',
  name: 'Santa Croce',
);

/// [count] hotels, each [apart] pixels to the right of the one before, on a
/// map at zoom 14.
List<MapPlace> _hotels(int count, {double apart = 0}) => [
  for (var i = 0; i < count; i++)
    MapPlace(
      kind: PlaceKind.hotel,
      coordinates: _at(80 + i * apart, 60),
      osmId: 'N${100 + i}',
      name: 'Hotel ${String.fromCharCode(65 + i)}',
    ),
];

void main() {
  test('every layer, kind and access has its own text, and every kind its '
      'icon', () {
    for (final language in ['en', 'it']) {
      final l10n = lookupAppLocalizations(Locale(language));
      for (final kind in PlaceKind.values) {
        // What a kind without a text would be called.
        expect(l10n.placeKind(kind.name), isNot(l10n.placeKind('')));
      }
      expect({
        for (final layer in PoiLayer.values) l10n.mapLayer(layer.name),
      }, hasLength(PoiLayer.values.length));
      expect({
        for (final access in ToiletAccess.values)
          l10n.toiletAccess(access.name),
      }, hasLength(ToiletAccess.values.length));
    }
    for (final kind in PlaceKind.values) {
      // Material has no icon for a cemetery: a pin.
      if (kind == PlaceKind.cemetery) continue;
      expect(placeIcon(kind.tag), isNot(placeIcon(null)), reason: kind.name);
    }
  });

  late DataDatabase database;
  late EntityId trip;
  late EntityId duomo;
  late List<EntityId> dayIds;
  late FakePlaces places;
  late FakeTransport transport;
  late FakeLinks links;

  /// What Nominatim says of each place: its tags. It has the others without
  /// any.
  late Map<String, Map<String, String>> tags;

  setUp(() {
    database = DataDatabase(NativeDatabase.memory());
    places = FakePlaces([_toilet, _hotel, _church]);
    links = FakeLinks();
    tags = {
      'N1': {'access': 'customers', 'fee': 'yes', 'charge': '1 EUR'},
      'N2': {
        'opening_hours': '24/7',
        'phone': '+39 055 1234',
        'website': 'https://hotel.example',
      },
    };
    transport = FakeTransport((uri) {
      if (uri.path != '/lookup') return jsonAnswer(null, status: 404);
      final id = uri.queryParameters['osm_ids'];
      final place = places.all.firstWhere((place) => place.osmId == id);
      return jsonAnswer([
        {
          'lat': '${place.coordinates.lat}',
          'lon': '${place.coordinates.lon}',
          'extratags': tags[id] ?? const <String, String>{},
        },
      ]);
    });
  });
  tearDown(() => database.close());

  /// The places asked to Nominatim, in order.
  List<String?> asked() => [
    for (final uri in transport.requests)
      if (uri.path == '/lookup') uri.queryParameters['osm_ids'],
  ];

  Future<StopRepository> stops() async =>
      StopRepository(await EntityStore.open(database));

  /// A trip of [days] days; the first has the Duomo, known to OpenStreetMap
  /// as [osmId], and Siena too with [siena].
  Future<void> createTrip({
    int days = 2,
    String? osmId,
    bool siena = false,
  }) async {
    final trips = TripRepository(await EntityStore.open(database));
    trip = await trips.createTrip(
      TripDraft(
        type: SegmentType.itinerary,
        name: 'Toscana',
        dayCount: days,
        timezone: 'Europe/Rome',
        currency: 'EUR',
      ),
    );
    dayIds = [for (final day in await trips.days(trip)) day.id];
    Future<EntityId> add(String name, Coordinates at, {String? osmId}) async =>
        (await stops()).addStop(
          tripId: trip,
          dayId: dayIds.first,
          name: name,
          place: PlaceSnapshot(name: name, coordinates: at, osmId: osmId),
        );
    duomo = await add('Duomo', _duomo, osmId: osmId);
    if (siena) await add('Siena', _siena);
  }

  Future<List<String>> stopsOf(int day) async => [
    for (final stop in await (await stops()).stopsOfDay(dayIds[day - 1]))
      stop.name,
  ];

  /// Starts the app on a window of [size] and opens the map of the trip.
  Future<void> openMap(
    WidgetTester tester, {
    Size size = _phone,
    double textScale = 1,
    Future<BaseMap> Function(MapLook look)? baseMap,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.view.reset);
    await pumpItinerea(
      tester,
      database: database,
      places: places,
      transport: transport,
      baseMap: baseMap,
      overrides: [links.override],
    );
    await tapKey(tester, 'trip-${trip.value}');
    if (size.width < 600) await tapKey(tester, 'tripTabMap');
  }

  Finder marker(MapPlace place) => find.byKey(Key('mapPlace-${place.id}'));
  Finder grouped(MapPlace first) => find.byKey(Key('mapPlaces-${first.id}'));
  final card = find.byKey(const Key('placeCard'));
  Finder onCard(String text) =>
      find.descendant(of: card, matching: find.textContaining(text));

  MapController map(WidgetTester tester) =>
      tester.widget<FlutterMap>(find.byType(FlutterMap)).mapController!;

  /// Lets the pause after a movement pass, and the places come.
  Future<void> standStill(WidgetTester tester) async {
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
  }

  /// Opens the card of [place], which has not asked for its details yet.
  Future<void> open(WidgetTester tester, MapPlace place) async {
    await tester.tap(marker(place));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(card, findsOneWidget);
  }

  /// Lets the pause before the request pass, and the details come.
  Future<void> waitForDetails(WidgetTester tester) async {
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();
  }

  /// Taps "Try again" and waits for the answer: the requests go more than a
  /// second apart.
  Future<void> askAgain(WidgetTester tester) async {
    await tapKey(tester, 'placeDetailsRetry');
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
  }

  group('the button', () {
    testWidgets('no layer is on when a trip opens, and nothing is read', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await createTrip();
      await openMap(tester);
      await standStill(tester);

      expect(
        find.bySemanticsLabel('Layers of the map: none on'),
        findsOneWidget,
      );
      expect(marker(_hotel), findsNothing);
      expect(places.readings, isEmpty);
      semantics.dispose();
    });

    testWidgets('its list stays open while the user chooses, and says where '
        'the places come from; "back" closes it', (tester) async {
      final semantics = tester.ensureSemantics();
      await createTrip();
      await openMap(tester);

      await tapKey(tester, 'mapLayers');
      await tapLayers(tester, [PoiLayer.hotels, PoiLayer.toilets]);
      expect(find.byType(CheckboxMenuButton), findsNWidgets(6));
      expect(find.textContaining('Places from OpenStreetMap.'), findsOneWidget);

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(CheckboxMenuButton), findsNothing);
      expect(find.byType(TripMap), findsOneWidget);
      expect(find.bySemanticsLabel('Layers of the map: 2 on'), findsOneWidget);
      semantics.dispose();
    });

    testWidgets('"back" closes its list alone, not also what is open beside '
        'it', (tester) async {
      await createTrip();
      await openMap(tester, size: _desktop);
      await toggleLayers(tester, [PoiLayer.hotels]);

      for (final (open, details) in [
        (find.byKey(Key('stop-${duomo.value}')), find.byType(StopDetailPanel)),
        (marker(_hotel), find.byType(PlaceCard)),
      ]) {
        await tester.tap(open);
        await tester.pumpAndSettle();
        await tapKey(tester, 'mapLayers');

        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();

        expect(find.byType(CheckboxMenuButton), findsNothing);
        expect(details, findsOneWidget);
      }
    });

    for (final size in [_phone, const Size(320, 640), _desktop]) {
      testWidgets('its list keeps clear of the edges of the screen, '
          '${size.width.round()} wide', (tester) async {
        await createTrip();
        await openMap(tester, size: size);
        await tapKey(tester, 'mapLayers');

        final list = tester.getRect(
          find
              .ancestor(
                of: find.textContaining('Places from OpenStreetMap.'),
                matching: find.byType(Material),
              )
              .first,
        );
        expect(list.left, greaterThanOrEqualTo(8));
        expect(list.right, lessThanOrEqualTo(size.width - 8));
        expect(list.bottom, lessThanOrEqualTo(size.height));
      });
    }

    testWidgets('with system text at 200% its number covers neither its name '
        'nor its icon', (tester) async {
      await createTrip();
      await openMap(tester, size: const Size(320, 640), textScale: 2);
      await toggleLayers(tester, [PoiLayer.hotels]);

      Rect inside(Finder finder) => tester.getRect(
        find.descendant(
          of: find.byKey(const Key('mapLayers')),
          matching: finder,
        ),
      );
      final number = inside(find.byType(Badge));
      expect(number.overlaps(inside(find.text('Layers'))), isFalse);
      expect(
        number.overlaps(inside(find.byIcon(Icons.layers_outlined))),
        isFalse,
      );
    });

    testWidgets('a second layer reads nothing more, and both stay on in '
        'another day and in the view of the trip', (tester) async {
      await createTrip();
      await openMap(tester);

      await toggleLayers(tester, [PoiLayer.toilets]);
      expect(marker(_toilet), findsOneWidget);
      expect(marker(_hotel), findsNothing);
      await toggleLayers(tester, [PoiLayer.hotels]);
      expect(marker(_toilet), findsOneWidget);
      expect(marker(_hotel), findsOneWidget);
      expect(places.readings, hasLength(1));

      await tapKey(tester, 'day-2');
      expect(marker(_hotel), findsOneWidget);
      await tester.tap(find.text('Trip'));
      await tester.pumpAndSettle();
      expect(marker(_hotel), findsOneWidget);

      await toggleLayers(tester, [PoiLayer.hotels]);
      expect(marker(_hotel), findsNothing);
      expect(marker(_toilet), findsOneWidget);
    });

    testWidgets('nothing is read while the map moves: once, when it stands '
        'still', (tester) async {
      await createTrip();
      await openMap(tester);
      await toggleLayers(tester, [PoiLayer.hotels]);

      final gesture = await tester.startGesture(
        tester.getCenter(find.byType(TripMap)) + const Offset(0, 150),
      );
      for (var i = 0; i < 10; i++) {
        await gesture.moveBy(const Offset(-12, 0));
        await tester.pump(const Duration(milliseconds: 200));
      }
      expect(places.readings, hasLength(1));
      await gesture.up();
      await standStill(tester);
      expect(places.readings, hasLength(2));
      expect(
        places.readings.last.southWest.lon,
        greaterThan(places.readings.first.southWest.lon),
      );
    });
  });

  testWidgets('with Tab, screen readers hear the button of the layers and '
      'every marker, once each', (tester) async {
    final semantics = tester.ensureSemantics();
    places.all = [_toilet, ..._hotels(2)];
    await createTrip();
    await openMap(tester, size: _desktop);
    await toggleLayers(tester, [PoiLayer.toilets, PoiLayer.hotels]);

    final heard = await heardWithTab(tester, times: 30);

    for (final label in [
      'Layers of the map: 2 on',
      'Public toilet, Access not verified',
      '2 places here: Hotels and B&Bs',
      'Stop 1: Duomo',
    ]) {
      expect(heard, contains(label), reason: '$heard');
      expect(
        tester.getSemantics(find.bySemanticsLabel(label)),
        isSemantics(isButton: true, isFocusable: true, hasTapAction: true),
        reason: label,
      );
    }
    final layers = find.bySemanticsLabel('Layers of the map: 2 on');
    for (final open in [false, true, false]) {
      expect(
        tester.getSemantics(layers),
        isSemantics(hasExpandedState: true, isExpanded: open),
      );
      // As a screen reader does.
      tester.semantics.tap(find.semantics.byLabel('Layers of the map: 2 on'));
      await tester.pumpAndSettle();
    }
    expect(heard, isNot(contains('')), reason: '$heard');
    semantics.dispose();
  });

  group('the messages', () {
    testWidgets('below zoom 14 it says to zoom in and reads nothing; one tap '
        'gets there', (tester) async {
      await createTrip(siena: true);
      await openMap(tester);
      expect(map(tester).camera.zoom, lessThan(12));

      await toggleLayers(tester, [PoiLayer.hotels]);
      expect(find.text('Zoom in to see the places'), findsOneWidget);
      expect(places.readings, isEmpty);

      await tapKey(tester, 'mapLayersZoomIn');
      await standStill(tester);
      expect(map(tester).camera.zoom, 14);
      expect(places.readings, hasLength(1));
      // Halfway from Florence to Siena.
      expect(find.text('No places in this area'), findsOneWidget);
    });

    testWidgets('a map zoomed in for the places stays there when the trip gets '
        'a destination (F1.7)', (tester) async {
      await createTrip();
      await (await stops()).deleteStop(duomo);
      await openMap(tester);
      await toggleLayers(tester, [PoiLayer.hotels]);
      await tapKey(tester, 'mapLayersZoomIn');
      await standStill(tester);
      final left = map(tester).camera;
      expect(left.zoom, 14);

      final container = ProviderScope.containerOf(
        tester.element(find.byType(TripMap)),
      );
      await container.read(tripDestinationsProvider(trip).future);
      await container
          .read(tripDestinationsProvider(trip).notifier)
          .change(
            (_) => const [PlaceSnapshot(name: 'Siena', coordinates: _siena)],
          );
      await tester.pumpAndSettle();
      expect(map(tester).camera.center, left.center);
      expect(map(tester).camera.zoom, left.zoom);
    });

    testWidgets('on a huge screen too, until the area is small enough', (
      tester,
    ) async {
      await createTrip();
      await openMap(tester, size: const Size(3840, 2400));
      expect(map(tester).camera.zoom, 14);

      await toggleLayers(tester, [PoiLayer.hotels]);
      expect(places.readings, isEmpty);
      await tapKey(tester, 'mapLayersZoomIn');
      await standStill(tester);
      expect(map(tester).camera.zoom, 15);
      expect(marker(_hotel), findsOneWidget);
      expect(find.text('Zoom in to see the places'), findsNothing);
    });

    testWidgets('zooming out hides the places at once', (tester) async {
      await createTrip();
      await openMap(tester);
      await toggleLayers(tester, [PoiLayer.hotels]);
      expect(marker(_hotel), findsOneWidget);

      map(tester).move(map(tester).camera.center, 13.5);
      await tester.pump();
      expect(marker(_hotel), findsNothing);
      await standStill(tester);
      expect(find.text('Zoom in to see the places'), findsOneWidget);
    });

    testWidgets('a slow reading, then missing places with "Try again"', (
      tester,
    ) async {
      await createTrip();
      await openMap(tester);
      final pause = places.pause = Completer<void>();
      places.complete = false;

      await toggleLayers(tester, [PoiLayer.hotels]);
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('Looking for places…'), findsOneWidget);

      pause.complete();
      await tester.pumpAndSettle();
      expect(find.text('Some places were not loaded'), findsOneWidget);
      // Never on its own.
      await tester.pump(const Duration(minutes: 1));
      expect(places.readings, hasLength(1));

      places.complete = true;
      await tapKey(tester, 'mapLayersRetry');
      expect(places.readings, hasLength(2));
      expect(find.text('Some places were not loaded'), findsNothing);
      expect(marker(_hotel), findsOneWidget);
    });

    testWidgets('offline the label of the map says it all', (tester) async {
      await createTrip();
      await openMap(tester, baseMap: (_) async => plainBaseMap(offline: true));
      places.complete = false;

      await toggleLayers(tester, [PoiLayer.hotels]);
      expect(marker(_hotel), findsOneWidget);
      expect(find.byKey(const Key('mapOffline')), findsOneWidget);
      expect(find.text('Some places were not loaded'), findsNothing);
    });

    testWidgets('"Fit the day" frames the same with the message alone and with '
        '"Offline" above it', (tester) async {
      final offline = ValueNotifier(false);
      addTearDown(offline.dispose);
      await createTrip(siena: true);
      await openMap(
        tester,
        baseMap: (_) async => BaseMap(
          layer: const SizedBox.shrink(),
          offline: offline,
          attribution: '',
        ),
      );
      await toggleLayers(tester, [PoiLayer.hotels]);
      await tapKey(tester, 'mapFrame');
      final online = map(tester).camera;

      offline.value = true;
      await tester.pumpAndSettle();
      await tapKey(tester, 'mapFrame');

      expect(find.byKey(const Key('mapOffline')), findsOneWidget);
      expect(find.text('Zoom in to see the places'), findsOneWidget);
      expect(map(tester).camera.zoom, closeTo(online.zoom, 1e-6));
    });

    testWidgets('back online, the places are read again on their own', (
      tester,
    ) async {
      final network = FakeTransport.offline();
      await createTrip();
      await openMap(tester, baseMap: (_) => offlineBaseMap(network));
      places
        ..all = []
        ..complete = false;
      await toggleLayers(tester, [PoiLayer.hotels]);
      expect(places.readings, hasLength(1));
      expect(marker(_hotel), findsNothing);

      places
        ..all = [_hotel]
        ..complete = true;
      network.handler = (_) => jsonAnswer(const {});
      await tester.pump(const Duration(seconds: 15));
      await tester.pumpAndSettle();
      expect(places.readings, hasLength(2));
      expect(marker(_hotel), findsOneWidget);
    });

    testWidgets('the places are read when the base map comes', (tester) async {
      final base = Completer<BaseMap>();
      await createTrip();
      await openMap(tester, baseMap: (_) => base.future);
      places.complete = false;
      await toggleLayers(tester, [PoiLayer.hotels]);
      expect(places.readings, hasLength(1));
      // Without a base map there are no places: it says why on its own.
      expect(find.text('Some places were not loaded'), findsNothing);

      places.complete = true;
      base.complete(plainBaseMap());
      await tester.pumpAndSettle();
      expect(places.readings, hasLength(2));
      expect(marker(_hotel), findsOneWidget);
    });
  });

  group('with the list of the layers open, the messages are in it', () {
    double bottomOfLayers(WidgetTester tester) => tester
        .getRect(find.byKey(Key('mapLayer-${PoiLayer.values.last.name}')).first)
        .bottom;

    /// [text] is only in the open list, under the layers.
    void expectInList(WidgetTester tester, String text) {
      expect(find.byType(CheckboxMenuButton), findsNWidgets(6));
      expect(find.text(text), findsOneWidget);
      expect(
        tester.getRect(find.text(text)).top,
        greaterThanOrEqualTo(bottomOfLayers(tester)),
      );
      expect(
        tester.getRect(find.text(text)).bottom,
        lessThan(
          tester.getRect(find.textContaining('Places from OpenStreetMap.')).top,
        ),
      );
    }

    /// [text] is only on the map, right under the button.
    void expectOnMap(WidgetTester tester, String text) {
      expect(find.byType(CheckboxMenuButton), findsNothing);
      expect(find.text(text), findsOneWidget);
      expect(
        tester.getRect(find.text(text)).top -
            tester.getRect(find.byKey(const Key('mapLayers'))).bottom,
        inInclusiveRange(0, 40),
      );
    }

    Future<void> close(WidgetTester tester) async {
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
    }

    for (final (text, siena, complete, slow) in [
      ('Zoom in to see the places', true, true, false),
      ('No places in this area', false, true, false),
      ('Some places were not loaded', false, false, false),
      ('Looking for places…', false, true, true),
    ]) {
      testWidgets('"$text": once, and the layers do not move for it', (
        tester,
      ) async {
        places
          ..all = []
          ..complete = complete;
        final pause = slow ? places.pause = Completer<void>() : null;
        await createTrip(siena: siena);
        await openMap(tester);
        await tapKey(tester, 'mapLayers');
        final before = bottomOfLayers(tester);

        await tapLayers(tester, [PoiLayer.hotels]);
        await tester.pump(MapLayers.slowAfter);
        expectInList(tester, text);
        expect(bottomOfLayers(tester), before);

        await close(tester);
        expectOnMap(tester, text);
        await tapKey(tester, 'mapLayers');
        expectInList(tester, text);
        pause?.complete();
        await tester.pumpAndSettle();
      });
    }

    testWidgets('offline too it says that some places are missing; on the '
        'map, "Offline" says it all', (tester) async {
      await createTrip();
      places.complete = false;
      await openMap(tester, baseMap: (_) async => plainBaseMap(offline: true));
      await tapKey(tester, 'mapLayers');
      await tapLayers(tester, [PoiLayer.hotels]);
      expectInList(tester, 'Some places were not loaded');

      await close(tester);
      expect(find.text('Some places were not loaded'), findsNothing);
      expect(find.byKey(const Key('mapOffline')), findsOneWidget);
    });

    for (final keyboard in [false, true]) {
      /// Uses the button [key] of the message, and leaves the list open.
      Future<void> use(WidgetTester tester, String key) async {
        if (!keyboard) return tapKey(tester, key);
        final button = find.byKey(Key(key));
        bool reached() => Focus.of(
          tester.element(
            find.descendant(of: button, matching: find.byType(Text)),
          ),
        ).hasPrimaryFocus;
        for (var i = 0; i < 12 && !reached(); i++) {
          await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
          await tester.pumpAndSettle();
        }
        expect(reached(), isTrue);
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pumpAndSettle();
      }

      final how = keyboard ? 'with the keyboard' : 'with a tap';

      testWidgets('"Zoom in to see the places" works from there $how, and the '
          'list stays open', (tester) async {
        await createTrip(siena: true);
        await openMap(tester);
        await tapKey(tester, 'mapLayers');
        await tapLayers(tester, [PoiLayer.hotels]);

        await use(tester, 'mapLayersZoomIn');
        await standStill(tester);

        expect(map(tester).camera.zoom, 14);
        expectInList(tester, 'No places in this area');
        // The keyboard is still in the list.
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(find.byType(CheckboxMenuButton), findsNothing);
      });

      testWidgets('"Try again" works from there $how, and the list stays '
          'open', (tester) async {
        await createTrip();
        places.complete = false;
        await openMap(tester);
        await tapKey(tester, 'mapLayers');
        await tapLayers(tester, [PoiLayer.hotels]);
        expect(places.readings, hasLength(1));
        places.complete = true;

        await use(tester, 'mapLayersRetry');

        expect(places.readings, hasLength(2));
        expect(find.byType(CheckboxMenuButton), findsNWidgets(6));
        expect(find.text('Some places were not loaded'), findsNothing);
      });
    }

    testWidgets('the window changes size with the list open: no error, and '
        'the message is still there', (tester) async {
      places.all = [];
      await createTrip();
      await openMap(tester, size: _desktop);
      await tapKey(tester, 'mapLayers');
      await tapLayers(tester, [PoiLayer.hotels]);

      tester.view.physicalSize = const Size(1000, 800);
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('No places in this area'), findsOneWidget);
    });
  });

  group('the markers', () {
    testWidgets('screen readers hear what each place is: a famous church is '
        'a church, not an attraction', (tester) async {
      final semantics = tester.ensureSemantics();
      await createTrip();
      await openMap(tester);
      await toggleLayers(tester, [
        PoiLayer.toilets,
        PoiLayer.hotels,
        PoiLayer.attractions,
      ]);

      expect(find.bySemanticsLabel('Santa Croce, Church'), findsOneWidget);
      expect(find.bySemanticsLabel('Hotel Spagna, Hotel'), findsOneWidget);
      expect(
        find.bySemanticsLabel('Public toilet, Access not verified'),
        findsOneWidget,
      );

      await open(tester, _church);
      expect(onCard('Church'), findsOneWidget);
      expect(onCard('Attraction'), findsNothing);
      semantics.dispose();
    });

    testWidgets('each can be touched on 48 by 48', (tester) async {
      places.all = [_church, ..._hotels(12)];
      await createTrip();
      await openMap(tester);
      await toggleLayers(tester, [PoiLayer.hotels, PoiLayer.attractions]);

      for (final finder in [marker(_church), grouped(places.all[1])]) {
        final size = tester.getSize(finder);
        expect(size.width, greaterThanOrEqualTo(48));
        expect(size.height, greaterThanOrEqualTo(48));
      }
    });

    testWidgets('a place that is already a stop on the map shows once', (
      tester,
    ) async {
      await createTrip(osmId: _church.osmId);
      await openMap(tester);
      await toggleLayers(tester, [PoiLayer.attractions, PoiLayer.hotels]);

      expect(marker(_church), findsNothing);
      expect(marker(_hotel), findsOneWidget);
    });

    for (final (device, size) in [('phone', _phone), ('desktop', _desktop)]) {
      testWidgets('up to 8 places close to each other: a tap asks which one, '
          '$device', (tester) async {
        final semantics = tester.ensureSemantics();
        places.all = [..._hotels(7), _toiletAt(80, 60)];
        await createTrip();
        await openMap(tester, size: size);
        await toggleLayers(tester, [PoiLayer.hotels, PoiLayer.toilets]);
        expect(
          find.bySemanticsLabel('8 places here: Hotels and B&Bs, Toilets'),
          findsOneWidget,
        );

        await tester.tap(grouped(places.all.first));
        await tester.pumpAndSettle();
        expect(find.text('Which place?'), findsOneWidget);
        expect(find.text('Access not verified'), findsOneWidget);
        await tapKey(tester, 'mapChoose-N103');
        expect(onCard('Hotel D'), findsOneWidget);
        expect(map(tester).camera.zoom, 14);
        semantics.dispose();
      });

      testWidgets('more than 8 at the same point: zooming in would not part '
          'them, so the list shows and scrolls, $device', (tester) async {
        places.all = _hotels(26);
        await createTrip();
        await openMap(tester, size: size);
        await toggleLayers(tester, [PoiLayer.hotels]);

        await tester.tap(grouped(places.all.first));
        await tester.pumpAndSettle();
        expect(map(tester).camera.zoom, 14);
        await tester.dragUntilVisible(
          find.byKey(const Key('mapChoose-N125')),
          find.byType(Scrollable).last,
          const Offset(0, -200),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('mapChoose-N125')));
        await tester.pumpAndSettle();
        expect(onCard('Hotel Z'), findsOneWidget);
      });
    }

    testWidgets('more than 8 close to each other: a tap zooms in, and they '
        'part', (tester) async {
      places.all = _hotels(9, apart: 5);
      await createTrip();
      await openMap(tester);
      await toggleLayers(tester, [PoiLayer.hotels]);

      await tester.tap(grouped(places.all.first));
      await standStill(tester);
      expect(find.text('Which place?'), findsNothing);
      expect(map(tester).camera.zoom, greaterThan(14));
      expect(marker(places.all.last), findsOneWidget);
    });

    testWidgets('more than 8 as far apart as a marker holds: a tap zooms in '
        'also on a low map', (tester) async {
      places.all = [
        for (final (i, south) in [
          0,
          -48,
          -36,
          -24,
          -12,
          12,
          24,
          36,
          48,
        ].indexed)
          MapPlace(
            kind: PlaceKind.hotel,
            coordinates: _at(80, south.toDouble()),
            osmId: 'N${100 + i}',
          ),
      ];
      await createTrip();
      await openMap(tester, size: const Size(914, 340));
      await toggleLayers(tester, [PoiLayer.hotels]);

      await tester.tap(grouped(places.all.first));
      await standStill(tester);
      expect(find.text('Which place?'), findsNothing);
      expect(map(tester).camera.zoom, greaterThan(14));
    });

    testWidgets('more than 8 that not even the closest map parts: the list', (
      tester,
    ) async {
      // Half a metre from the first to the last.
      places.all = _hotels(9, apart: 0.01);
      await createTrip();
      await openMap(tester);
      await toggleLayers(tester, [PoiLayer.hotels]);
      map(tester).move(
        LatLng(
          places.all.first.coordinates.lat,
          places.all.first.coordinates.lon,
        ),
        19,
      );
      await standStill(tester);

      await tester.tap(grouped(places.all.first));
      await tester.pumpAndSettle();
      expect(find.text('Which place?'), findsOneWidget);
      expect(map(tester).camera.zoom, 19);
    });

    testWidgets('with the keyboard: Enter opens the card, which takes the '
        'focus and gives it back', (tester) async {
      await createTrip();
      await openMap(tester, size: _desktop);
      await toggleLayers(tester, [PoiLayer.hotels]);
      final focus = Focus.of(
        tester.element(
          find.descendant(of: marker(_hotel), matching: find.byType(Row)),
        ),
      );
      focus.requestFocus();
      await tester.pump();

      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(card, findsOneWidget);
      expect(focus.hasPrimaryFocus, isFalse);

      // The first stops of Tab are inside the card.
      for (final _ in ['the cross', 'its first button']) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
        expect(
          find.ancestor(
            of: find.byWidget(primaryFocus!.context!.widget),
            matching: card,
          ),
          findsOneWidget,
        );
      }

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(card, findsNothing);
      expect(focus.hasPrimaryFocus, isTrue);
    });
  });

  group('the card', () {
    testWidgets('asks for opening hours and contacts once, half a second '
        'after it opens; not again when it reopens', (tester) async {
      await createTrip();
      await openMap(tester);
      await toggleLayers(tester, [PoiLayer.hotels]);
      await open(tester, _hotel);
      expect(onCard('Hotel Spagna'), findsOneWidget);
      expect(onCard('Looking for hours and contacts…'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 399));
      expect(asked(), isEmpty);

      await waitForDetails(tester);
      expect(asked(), ['N2']);
      for (final text in [
        'Always open',
        '+39 055 1234',
        'https://hotel.example',
        'From OpenStreetMap, updated on',
        '© OpenStreetMap contributors',
      ]) {
        expect(onCard(text), findsOneWidget, reason: text);
      }
      expect(onCard('Looking for'), findsNothing);

      await tapKey(tester, 'placeCardClose');
      await open(tester, _hotel);
      expect(onCard('Always open'), findsOneWidget);
      await waitForDetails(tester);
      expect(asked(), ['N2']);
    });

    testWidgets('writes the hours in words, or as they are if it does not '
        'understand them', (tester) async {
      tags['N2'] = {'opening_hours': 'Mo-Su 09:00-19:00; PH off'};
      tags['W3'] = {'opening_hours': 'sunrise-sunset'};
      await createTrip();
      await openMap(tester);
      await toggleLayers(tester, [PoiLayer.hotels, PoiLayer.attractions]);

      await open(tester, _hotel);
      await waitForDetails(tester);
      expect(
        onCard('Mon–Sun: 9:00 AM–7:00 PM\npublic holidays: closed'),
        findsOneWidget,
      );

      await open(tester, _church);
      await waitForDetails(tester);
      // The requests go more than a second apart.
      await tester.pump(const Duration(seconds: 2));
      await tester.pumpAndSettle();
      expect(onCard('sunrise-sunset'), findsOneWidget);
    });

    testWidgets('kept with a date in the future says that their date is '
        'unknown (T4)', (tester) async {
      transport.goOffline();
      await createTrip();
      await openMap(tester);
      final wrong = DateTime.now().toUtc().add(const Duration(days: 400));
      await CacheStore(
        await ProviderScope.containerOf(tester.element(find.byType(TripMap)))
            .read(cacheDatabaseProvider.future),
      ).write(
        PlaceDetailsLookup.cacheKind,
        'N2',
        PlaceDetails(fetchedAt: wrong, openingHours: '24/7').toJson(),
        fetchedAt: wrong,
      );
      await toggleLayers(tester, [PoiLayer.hotels]);
      await open(tester, _hotel);
      await waitForDetails(tester);

      expect(onCard('Always open'), findsOneWidget);
      expect(
        onCard(
          'From OpenStreetMap, update date unknown: they may have changed',
        ),
        findsOneWidget,
      );
      expect(onCard('updated on'), findsNothing);
    });

    testWidgets('shows them also if this device cannot keep them', (
      tester,
    ) async {
      await createTrip();
      await openMap(tester);
      final container = ProviderScope.containerOf(
        tester.element(find.byType(FlutterMap)),
        listen: false,
      );
      final cache = await container.read(cacheDatabaseProvider.future);
      await cache.customStatement(
        'CREATE TRIGGER full BEFORE INSERT ON cache_rows '
        "BEGIN SELECT RAISE(ABORT, 'disk full'); END",
      );
      await toggleLayers(tester, [PoiLayer.hotels]);
      await open(tester, _hotel);
      await waitForDetails(tester);

      expect(onCard('Always open'), findsOneWidget);
      expect(onCard('From OpenStreetMap, updated on'), findsOneWidget);
    });

    testWidgets('its phone and its website open outside the app (F1.12)', (
      tester,
    ) async {
      await createTrip();
      await openMap(tester);
      await toggleLayers(tester, [PoiLayer.hotels]);
      await open(tester, _hotel);
      expect(find.byKey(const Key('openPhone')), findsNothing);
      await waitForDetails(tester);
      await tapKey(tester, 'openPhone');
      await tapKey(tester, 'openWeb-https://hotel.example');

      expect(links.opened, ['tel:+390551234', 'https://hotel.example']);
    });

    testWidgets('of places passed over quickly, asks nothing', (tester) async {
      await createTrip();
      await openMap(tester);
      await toggleLayers(tester, [PoiLayer.hotels, PoiLayer.attractions]);

      await open(tester, _hotel);
      await tester.tap(find.byKey(const Key('placeCardClose')));
      await tester.pump();
      await waitForDetails(tester);
      expect(asked(), isEmpty);

      await open(tester, _hotel);
      await open(tester, _church);
      await waitForDetails(tester);
      expect(asked(), ['W3']);
      expect(
        onCard('OpenStreetMap has no hours or contacts for this place'),
        findsOneWidget,
      );
    });

    testWidgets('of a toilet, says the access is not verified until '
        'OpenStreetMap tells who may enter and what it costs', (tester) async {
      final semantics = tester.ensureSemantics();
      await createTrip();
      await openMap(tester);
      await toggleLayers(tester, [PoiLayer.toilets]);
      await open(tester, _toilet);
      expect(onCard('Public toilet'), findsOneWidget);
      expect(onCard('Access not verified'), findsOneWidget);

      await waitForDetails(tester);
      expect(onCard('Access not verified'), findsNothing);
      expect(onCard('Customers only'), findsOneWidget);
      expect(onCard('Paid: 1 EUR'), findsOneWidget);
      // Its marker knows it too.
      expect(
        find.bySemanticsLabel('Public toilet, Customers only'),
        findsOneWidget,
      );
      semantics.dispose();
    });

    for (final (tag, text) in [
      ({'fee': 'no', 'access': 'yes'}, ['Free', 'Open to everyone']),
      ({'fee': 'yes'}, ['Paid', 'Access not verified']),
      (<String, String>{}, ['Access not verified']),
    ]) {
      testWidgets('of a toilet with $tag: $text', (tester) async {
        tags['N1'] = tag;
        await createTrip();
        await openMap(tester);
        await toggleLayers(tester, [PoiLayer.toilets]);
        await open(tester, _toilet);
        await waitForDetails(tester);

        for (final expected in text) {
          expect(onCard(expected), findsOneWidget);
        }
        expect(onCard('Paid'), findsNWidgets(tag['fee'] == 'yes' ? 1 : 0));
      });
    }

    testWidgets('offline or with a busy service says so, with "Try again"', (
      tester,
    ) async {
      final service = transport.handler;
      transport.goOffline();
      await createTrip();
      await openMap(tester);
      await toggleLayers(tester, [PoiLayer.hotels]);
      await open(tester, _hotel);
      await waitForDetails(tester);
      expect(
        onCard('No connection: hours and contacts cannot be downloaded.'),
        findsOneWidget,
      );
      expect(find.byKey(const Key('placeAdd')), findsOneWidget);
      // Never on its own.
      await tester.pump(const Duration(minutes: 1));
      expect(asked(), hasLength(1));

      transport.handler = (_) => jsonAnswer(null, status: 429);
      await askAgain(tester);
      expect(onCard('The service is busy.'), findsOneWidget);

      transport.handler = service;
      await askAgain(tester);
      expect(onCard('Always open'), findsOneWidget);
      expect(find.byKey(const Key('placeDetailsRetry')), findsNothing);
    });

    testWidgets('does not show the hours of a place more than 5 km away', (
      tester,
    ) async {
      transport.handler = (_) => jsonAnswer([
        {
          'lat': '${_siena.lat}',
          'lon': '${_siena.lon}',
          'extratags': {'opening_hours': '24/7'},
        },
      ]);
      await createTrip();
      await openMap(tester);
      await toggleLayers(tester, [PoiLayer.hotels]);
      await open(tester, _hotel);
      await waitForDetails(tester);

      expect(onCard('Always open'), findsNothing);
      expect(
        onCard('I could not download hours and contacts.'),
        findsOneWidget,
      );
    });

    testWidgets('moves the map just enough to show its marker, until the user '
        'moves it', (tester) async {
      places.all = [
        MapPlace(
          kind: PlaceKind.hotel,
          coordinates: _at(-40, 190),
          osmId: 'N2',
          name: 'Hotel Spagna',
        ),
      ];
      await createTrip();
      await openMap(tester);
      await toggleLayers(tester, [PoiLayer.hotels]);
      final before = map(tester).camera;
      await open(tester, places.all.single);
      await waitForDetails(tester);

      final cardRect = tester.getRect(card);
      final markerRect = tester.getRect(marker(places.all.single));
      expect(cardRect.overlaps(markerRect), isFalse);
      expect(cardRect.top - markerRect.bottom, lessThan(24));
      expect(map(tester).camera.zoom, before.zoom);
      expect(
        map(tester).camera.center.longitude,
        closeTo(before.center.longitude, 1e-9),
      );
    });

    testWidgets('that move is not of the user: the day is framed again when '
        'the map changes size', (tester) async {
      places.all = [
        MapPlace(
          kind: PlaceKind.hotel,
          coordinates: _at(-40, 190),
          osmId: 'N2',
          name: 'Hotel Spagna',
        ),
      ];
      await createTrip();
      await openMap(tester);
      await toggleLayers(tester, [PoiLayer.hotels]);
      final before = map(tester).camera.center;
      await open(tester, places.all.single);
      await waitForDetails(tester);
      expect(map(tester).camera.center, isNot(before));
      await tapKey(tester, 'placeCardClose');

      tester.view.physicalSize = Size(_phone.width, _phone.height + 200);
      await tester.pumpAndSettle();

      final framed = map(tester).camera;
      await tapKey(tester, 'mapFrame');
      expect(
        map(tester).camera.center.latitude,
        closeTo(framed.center.latitude, 1e-6),
      );
      expect(map(tester).camera.zoom, closeTo(framed.zoom, 1e-6));
    });

    testWidgets('on a desktop, where it covers nothing, the map stays', (
      tester,
    ) async {
      await createTrip();
      await openMap(tester, size: _desktop);
      await toggleLayers(tester, [PoiLayer.hotels]);
      final before = map(tester).camera.center;
      await open(tester, _hotel);
      await waitForDetails(tester);

      expect(map(tester).camera.center, before);
    });

    for (final (how, size, close)
        in <(String, Size, Future<void> Function(WidgetTester))>[
          ('the cross', _phone, (tester) => tapKey(tester, 'placeCardClose')),
          (
            'Esc',
            _desktop,
            (tester) => tester.sendKeyEvent(LogicalKeyboardKey.escape),
          ),
          (
            '"back" on Android',
            _phone,
            (tester) => tester.binding.handlePopRoute(),
          ),
          (
            '"back" on a tablet',
            const Size(900, 800),
            (tester) => tester.binding.handlePopRoute(),
          ),
          (
            'a tap on the empty map',
            _phone,
            (tester) async {
              await tester.tapAt(
                tester.getTopRight(find.byType(TripMap)) +
                    const Offset(-40, 140),
              );
              // Until it is not a double tap.
              await tester.pump(const Duration(milliseconds: 300));
            },
          ),
          ('another day', _phone, (tester) => tapKey(tester, 'day-2')),
          (
            'its layer',
            _phone,
            (tester) => toggleLayers(tester, [PoiLayer.hotels]),
          ),
          (
            'a stop on the map',
            _desktop,
            (tester) => tapKey(tester, 'mapStop-${duomo.value}'),
          ),
        ]) {
      testWidgets('$how closes it', (tester) async {
        await createTrip();
        await openMap(tester, size: size);
        await toggleLayers(tester, [PoiLayer.hotels]);
        await open(tester, _hotel);

        await close(tester);
        await tester.pumpAndSettle();
        expect(card, findsNothing);
        expect(find.byType(TripMap), findsOneWidget);
      });
    }

    testWidgets('takes the place of the details of a stop', (tester) async {
      await createTrip();
      await openMap(tester, size: _desktop);
      await toggleLayers(tester, [PoiLayer.hotels]);
      await tester.tap(find.text('Duomo'));
      await tester.pumpAndSettle();
      expect(find.byType(StopDetailPanel), findsOneWidget);

      await open(tester, _hotel);
      expect(find.byType(StopDetailPanel), findsNothing);
    });

    testWidgets('the arrow of the screen leaves the trip also with the card '
        'open', (tester) async {
      await createTrip();
      await openMap(tester);
      await toggleLayers(tester, [PoiLayer.hotels]);
      await open(tester, _hotel);

      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(find.byKey(Key('trip-${trip.value}')), findsOneWidget);
    });

    testWidgets('"back" leaves the trip from the days, where the card does '
        'not show', (tester) async {
      await createTrip();
      await openMap(tester);
      await toggleLayers(tester, [PoiLayer.hotels]);
      await open(tester, _hotel);
      await tapKey(tester, 'tripTabDays');

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byKey(Key('trip-${trip.value}')), findsOneWidget);
    });
  });

  testWidgets('with system text at 200% on a small phone the card shows its '
      'name, and the buttons scroll with the rest', (tester) async {
    await createTrip();
    await openMap(tester, size: const Size(320, 640), textScale: 2);
    await toggleLayers(tester, [PoiLayer.hotels]);
    await open(tester, _hotel);
    await waitForDetails(tester);

    final add = find.byKey(const Key('placeAdd'));
    expect(
      find.byKey(const Key('placeCardName')).hitTestable(),
      findsOneWidget,
    );
    expect(add.hitTestable(), findsNothing);
    // Clear of the button of the layers.
    expect(
      tester.getRect(card).top,
      greaterThan(tester.getRect(find.byKey(const Key('mapLayers'))).bottom),
    );
    await tapKey(tester, 'placeAdd');
    expect(await stopsOf(1), ['Duomo', 'Hotel Spagna']);
    expect(tester.takeException(), isNull);
  });

  group('adding a place', () {
    for (final (device, size) in [('phone', _phone), ('desktop', _desktop)]) {
      testWidgets('goes to the end of the day open, the map stays, and '
          '"Undo" takes it away, $device', (tester) async {
        await createTrip();
        await openMap(tester, size: size);
        await toggleLayers(tester, [PoiLayer.hotels, PoiLayer.attractions]);
        await open(tester, _hotel);
        await waitForDetails(tester);
        final before = map(tester).camera;

        await tapKey(tester, 'placeAdd');
        expect(await stopsOf(1), ['Duomo', 'Hotel Spagna']);
        expect(find.text('Hotel Spagna added to day 1'), findsOneWidget);
        expect(card, findsNothing);
        expect(map(tester).camera.center, before.center);
        expect(map(tester).camera.zoom, before.zoom);
        // It is a stop now, with the details already here.
        expect(marker(_hotel), findsNothing);
        final stop = (await (await stops()).stopsOfDay(dayIds.first)).last;
        expect(stop.place!.osmId, 'N2');
        expect(stop.place!.openingHours, '24/7');
        expect(asked(), ['N2']);

        await tester.tap(find.text('Undo'));
        await tester.pumpAndSettle();
        expect(await stopsOf(1), ['Duomo']);
        expect(marker(_hotel), findsOneWidget);
        expect(map(tester).camera.center, before.center);
      });
    }

    testWidgets('to another day, chosen as for "Move to…"', (tester) async {
      await createTrip(days: 3);
      await openMap(tester);
      await toggleLayers(tester, [PoiLayer.toilets]);
      await open(tester, _toilet);

      await tapKey(tester, 'placeAddToOtherDay');
      expect(find.text('Add to…'), findsOneWidget);
      expect(find.byKey(const Key('moveToDay-1')), findsNothing);
      await tapKey(tester, 'moveToDay-3');
      expect(await stopsOf(1), ['Duomo']);
      // A place without a name takes the one of its kind.
      expect(await stopsOf(3), ['Public toilet']);
      expect(find.text('Public toilet added to day 3'), findsOneWidget);
      expect(card, findsNothing);
    });

    testWidgets('leaving the list of the days adds nothing, and the card '
        'stays', (tester) async {
      await createTrip();
      await openMap(tester);
      await toggleLayers(tester, [PoiLayer.hotels]);
      await open(tester, _hotel);
      await tapKey(tester, 'placeAddToOtherDay');

      await tester.tapAt(const Offset(200, 20));
      await tester.pumpAndSettle();
      expect(card, findsOneWidget);
      expect(await stopsOf(2), isEmpty);
      await tapKey(tester, 'placeAdd');
      expect(await stopsOf(1), ['Duomo', 'Hotel Spagna']);
    });

    testWidgets('a trip of one day has no other day to offer', (tester) async {
      await createTrip(days: 1);
      await openMap(tester);
      await toggleLayers(tester, [PoiLayer.hotels]);
      await open(tester, _hotel);

      expect(find.byKey(const Key('placeAdd')), findsOneWidget);
      expect(find.byKey(const Key('placeAddToOtherDay')), findsNothing);
    });

    testWidgets('before its details came, asks for them once', (tester) async {
      await createTrip();
      await openMap(tester);
      await toggleLayers(tester, [PoiLayer.hotels]);
      await open(tester, _hotel);
      await tapKey(tester, 'placeAdd');
      await waitForDetails(tester);

      expect(asked(), ['N2']);
      final stop = (await (await stops()).stopsOfDay(dayIds.first)).last;
      expect(stop.place!.openingHours, '24/7');
    });

    testWidgets('its message goes away on its own, and leaves the credits of '
        'the map in view; opening another place hides it too', (tester) async {
      await createTrip();
      await openMap(tester);
      await toggleLayers(tester, [PoiLayer.hotels, PoiLayer.attractions]);
      await open(tester, _hotel);
      await tapKey(tester, 'placeAdd');
      expect(find.text('Undo'), findsOneWidget);
      await tester.pump(const Duration(seconds: 10));
      await tester.pumpAndSettle();
      expect(find.text('Undo'), findsNothing);

      await open(tester, _church);
      await tapKey(tester, 'placeAdd');
      expect(find.text('Undo'), findsOneWidget);
      await toggleLayers(tester, [PoiLayer.toilets]);
      await open(tester, _toilet);
      await tester.pumpAndSettle();
      expect(find.text('Undo'), findsNothing);
      // The requests still to come, more than a second apart.
      await tester.pump(const Duration(seconds: 5));
    });
  });
}

/// A toilet without a name, where [_at] says.
MapPlace _toiletAt(double east, double south) => MapPlace(
  kind: PlaceKind.toilets,
  coordinates: _at(east, south),
  osmId: 'N200',
);
