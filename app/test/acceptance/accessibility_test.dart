// SPDX-License-Identifier: GPL-3.0-or-later

// Accessibility of the screens of M3 and M4 (PRD T7, S01-S07 and their
// sheets):
// targets to touch, labels and contrast in both themes, and no overflow
// with system text at 200%, on a small phone, on a phone on its side and on a
// desktop. The whole
// app on a database in memory.

import 'package:drift/native.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:itinerea/core/database/cache_store.dart';
import 'package:itinerea/core/database/data_database.dart';
import 'package:itinerea/core/database/database_providers.dart';
import 'package:itinerea/core/database/entity_store.dart';
import 'package:itinerea/core/models/ids.dart';
import 'package:itinerea/core/models/place.dart';
import 'package:itinerea/core/models/route.dart' hide Route;
import 'package:itinerea/core/models/stop.dart';
import 'package:itinerea/core/models/time.dart';
import 'package:itinerea/core/models/trip.dart';
import 'package:itinerea/core/providers/map_places.dart';
import 'package:itinerea/core/providers/place_details_lookup.dart';
import 'package:itinerea/core/widgets/messages.dart';
import 'package:itinerea/features/day/add_stop_sheet.dart';
import 'package:itinerea/features/day/leg_repository.dart';
import 'package:itinerea/features/day/plans_sheet.dart';
import 'package:itinerea/features/day/stop_detail_panel.dart';
import 'package:itinerea/features/day/stop_repository.dart';
import 'package:itinerea/features/map/trip_map.dart';
import 'package:itinerea/features/navigate/navigator_sheet.dart';
import 'package:itinerea/features/routes/edit_route_screen.dart';
import 'package:itinerea/features/routes/leg_panel.dart';
import 'package:itinerea/features/routes/leg_plans_sheet.dart';
import 'package:itinerea/features/routes/route_draft.dart';
import 'package:itinerea/features/routes/route_edit.dart';
import 'package:itinerea/features/routes/route_preferences.dart';
import 'package:itinerea/features/settings/settings_screen.dart';
import 'package:itinerea/features/trips/trip_destinations_screen.dart';
import 'package:itinerea/features/trips/trip_plan.dart';
import 'package:itinerea/features/trips/trip_providers.dart';
import 'package:itinerea/features/trips/trip_repository.dart';
import 'package:itinerea/features/trips/trip_screen.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import '../support/fake_places.dart';
import '../support/fake_transport.dart';
import '../support/osm_samples.dart';
import '../support/test_app.dart';

// The trip starts today (the date of the tests), so the home shows the
// card of today.
final LocalDate _today = LocalDate(2026, 3, 10);

// The scenes at 16:30, when a stop with a position is in progress and there is
// one after it: the card of today navigates to both (F1.12).
const _homeInTheAfternoon = 'home, "Navigate" to two stops';
const _appsInTheAfternoon = 'navigation apps for a stop';

LocalTime _nowIn(String scene) => switch (scene) {
  _homeInTheAfternoon || _appsInTheAfternoon => const LocalTime(16, 30),
  _ => const LocalTime(9, 30),
};

// Places of the layers of the map (F1.7): a toilet, a famous church, and at
// one point two hotels and a fuel station, which show as one marker.
const _toilet = Coordinates(lat: 43.77000, lon: 11.25900);
const _group = Coordinates(lat: 43.76800, lon: 11.25900);
// Far from the stops: the edge of the map cuts none of their markers.
const _alone = Coordinates(lat: 43.79000, lon: 11.23000);
const List<MapPlace> _places = [
  MapPlace(kind: PlaceKind.toilets, coordinates: _toilet, osmId: 'N1'),
  MapPlace(kind: PlaceKind.toilets, coordinates: _alone, osmId: 'N6'),
  MapPlace(
    kind: PlaceKind.church,
    coordinates: Coordinates(lat: 43.76900, lon: 11.26300),
    osmId: 'W2',
    name: 'Basilica di Santa Croce',
  ),
  MapPlace(
    kind: PlaceKind.hotel,
    coordinates: _group,
    osmId: 'N3',
    name: 'Hotel Spagna',
  ),
  MapPlace(
    kind: PlaceKind.guestHouse,
    coordinates: _group,
    osmId: 'N4',
    name: 'Soggiorno alla Torre dei Rossi',
  ),
  MapPlace(kind: PlaceKind.fuel, coordinates: _group, osmId: 'N5'),
];

void main() {
  late DataDatabase database;
  late EntityId tripId;
  late EntityId colazione;
  late EntityId uffizi;
  late EntityId sanMarco;
  late EntityId cena;
  late EntityId duomo;
  late EntityId michelangelo;

  /// A day with every kind of row: a fixed time, opening hours, a warning,
  /// free time, a stop with an alternative, a leg by train, a calculated
  /// route with its labels and warning, a route the busy service could not
  /// calculate, and a leg by car with its own route preferences and two
  /// alternatives.
  Future<void> createTrip() async {
    final trips = TripRepository(await EntityStore.open(database));
    tripId = await trips.createTrip(
      TripDraft(
        type: SegmentType.itinerary,
        name: 'Toscana',
        dayCount: 3,
        startDate: _today,
        timezone: 'Europe/Rome',
        currency: 'EUR',
      ),
    );
    final day = (await trips.days(tripId)).first.id;
    final stops = StopRepository(await EntityStore.open(database));
    Future<EntityId> add(
      String name, {
      int minutes = 60,
      LocalTime? fixedAt,
      String? hours,
      Coordinates? at,
    }) async {
      final slot = await stops.addStop(
        tripId: tripId,
        dayId: day,
        name: name,
        durationMin: minutes,
        place: hours == null && at == null
            ? null
            : PlaceSnapshot(name: name, openingHours: hours, coordinates: at),
      );
      if (fixedAt != null) {
        final stop = (await stops.stopsOfDay(day))
            .firstWhere((stop) => stop.slotId == slot);
        await stops.setStartTime(stop.stopId, fixedAt);
      }
      return slot;
    }

    colazione = await add(
      'Colazione',
      minutes: 45,
      fixedAt: const LocalTime(8, 30),
    );
    uffizi = await add(
      'Galleria degli Uffizi',
      minutes: 120,
      hours: 'Tu-Su 08:15-18:30; Mo off',
    );
    await stops.addPlan(tripId: tripId, slotId: uffizi, name: 'Bargello');
    sanMarco = await add(
      'Museo di San Marco',
      hours: 'Mo-Su 08:15-10:30',
      at: const Coordinates(lat: 43.77845, lon: 11.25880),
    );
    cena = await add(
      'Cena da Mario',
      fixedAt: const LocalTime(11, 0),
      at: const Coordinates(lat: 43.77660, lon: 11.25310),
    );
    duomo = await add(
      'Duomo',
      fixedAt: const LocalTime(16, 0),
      at: const Coordinates(lat: 43.77311, lon: 11.25598),
    );
    michelangelo = await add(
      'Piazzale Michelangelo',
      at: const Coordinates(lat: 43.76293, lon: 11.26502),
    );
    // A train with a duration and a departure entered by hand: a leg with
    // every mark (F1.4).
    final legs = LegRepository(await EntityStore.open(database));
    Future<DayLeg> train() async =>
        (await legs.legsOfDay(day, await stops.stopsOfDay(day))).first;
    await legs.setDuration(
      tripId: tripId,
      dayId: day,
      leg: await train(),
      mode: LegMode.train,
      minutes: 15,
    );
    await legs.setDepartureTime(await train(), const LocalTime(9, 20));
    // A route calculated long ago, with unpaved roads (F1.5).
    final walk = (await legs.legsOfDay(
      day,
      await stops.stopsOfDay(day),
    )).firstWhere((leg) => leg.from.slotId == sanMarco);
    await legs.saveRoute(
      tripId: tripId,
      dayId: day,
      leg: walk,
      route: walk.routeOf(
        const RouteCalculation(
          geometry: '',
          durationMin: 12,
          distanceM: 960,
          unpavedM: 1240,
        ),
        mode: LegMode.walk,
        provider: 'valhalla-fossgis',
        now: DateTime.utc(2026, 1, 2),
      ),
    );
    // By car, avoiding tolls for this leg only, on a route edited by hand
    // that still has some (F1.5).
    Future<DayLeg> byCar() async => (await legs.legsOfDay(
      day,
      await stops.stopsOfDay(day),
    )).firstWhere((leg) => leg.from.slotId == duomo);
    await legs.setMode(
      tripId: tripId,
      dayId: day,
      leg: await byCar(),
      mode: LegMode.car,
    );
    await legs.setRouteProfile(
      tripId: tripId,
      dayId: day,
      leg: await byCar(),
      profile: const RouteProfile(avoidTolls: true),
    );
    final car = await byCar();
    await legs.saveRoute(
      tripId: tripId,
      dayId: day,
      leg: car,
      route: car.routeOf(
        const RouteCalculation(
          geometry: 'kjunrAwi_nTz_GgtNjzJw~@',
          durationMin: 9,
          distanceM: 3200,
          tollM: 800,
        ),
        mode: LegMode.car,
        provider: 'valhalla-fossgis',
        now: DateTime.utc(2026, 3, 9),
        waypoints: const [Coordinates(lat: 43.76900, lon: 11.26400)],
      ),
    );
    // Two more plans (F1.6): another road, calculated long ago, and a bus.
    for (final (mode, route) in [
      (
        LegMode.car,
        car.routeOf(
          const RouteCalculation(
            geometry: 'kjunrAwi_nTz_GgtNjzJw~@',
            durationMin: 12,
            distanceM: 4100,
          ),
          mode: LegMode.car,
          provider: 'valhalla-fossgis',
          now: DateTime.utc(2026, 1, 2),
        ),
      ),
      (LegMode.bus, null),
    ]) {
      await legs.addPlan(
        tripId: tripId,
        dayId: day,
        leg: await byCar(),
        mode: mode,
        route: route,
      );
    }
  }

  setUp(() async {
    database = DataDatabase(NativeDatabase.memory());
    await createTrip();
  });
  tearDown(() => database.close());

  // From the title of the card of today, at the top: with large text the
  // row of the trip, and even the middle of the card, may be below the fold.
  Future<void> openTrip(WidgetTester tester) async {
    await tester.tap(
      find
          .descendant(
            of: find.byKey(Key('today-${tripId.value}')),
            matching: find.byType(Text),
          )
          .first,
    );
    await tester.pumpAndSettle();
    expect(find.byType(TripScreen), findsOneWidget);
  }

  /// Scrolls the day until [finder] is built and visible: with large text
  /// on a small phone the rows below the fold do not exist yet.
  Future<void> reach(WidgetTester tester, Finder finder) async {
    await tester.scrollUntilVisible(
      finder,
      200,
      scrollable: find
          .descendant(
            of: find.byType(CustomScrollView),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tester.pumpAndSettle();
  }

  /// The map of the trip: one tap away on a phone, beside the day on wider
  /// screens.
  Future<void> showMap(WidgetTester tester) async {
    await openTrip(tester);
    if (find.byKey(const Key('tripTabMap')).evaluate().isNotEmpty) {
      await tapKey(tester, 'tripTabMap');
    }
    expect(find.byType(TripMap), findsOneWidget);
  }

  /// The map with every layer on (F1.7), at [zoom] with [place] where the
  /// labels leave it free.
  Future<void> showLayers(
    WidgetTester tester,
    Coordinates place, {
    double zoom = 16,
  }) async {
    await showMap(tester);
    await toggleLayers(tester, PoiLayer.values);
    // On a phone on its side the controls leave only a strip free, between
    // the labels and "+" (docs/DECISIONS.md, open points).
    final low = tester.getSize(find.byType(TripMap)).height < 400;
    tester
        .widget<FlutterMap>(find.byType(FlutterMap))
        .mapController!
        .move(
          LatLng(place.lat, place.lon),
          zoom,
          offset: low ? const Offset(103, 76) : const Offset(120, -40),
        );
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
  }

  /// The alternatives of the leg by car (F1.6), from the chip on its row.
  Future<void> openLegPlans(WidgetTester tester) async {
    await openTrip(tester);
    final key = 'legPlans-${duomo.value}-${michelangelo.value}';
    await reach(tester, find.byKey(Key(key)));
    await tapKey(tester, key);
    expect(find.byType(LegPlansSheet), findsOneWidget);
  }

  Future<void> openDetails(WidgetTester tester) async {
    await openTrip(tester);
    await reach(tester, find.text('Galleria degli Uffizi'));
    await tester.tap(find.text('Galleria degli Uffizi').first);
    await tester.pumpAndSettle();
    expect(find.byType(StopDetailPanel), findsOneWidget);
  }

  /// The name of a stop that cannot be saved, still in its field, and the
  /// message that says so.
  Future<void> writeInVain(WidgetTester tester) async {
    await openDetails(tester);
    await breakDisk(database);
    await tester.enterText(find.byKey(const Key('stopName')), 'Uffizi');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(find.byType(NotSaved), findsOneWidget);
    expect(find.byTooltip('Chiudi il messaggio'), findsWidgets);
  }

  /// Two destinations of a trip, a place and only a name, and below them the
  /// places found by another search (F1.1).
  Future<void> addDestinations(WidgetTester tester) async {
    Future<void> write(String text) async {
      await tester.enterText(find.byKey(const Key('destinationName')), text);
      await tester.pumpAndSettle();
    }

    await write('kyoto');
    await tapKey(tester, 'destinationSearch');
    await tapKey(tester, 'placeSuggestion-0');
    await write('Casa di Aiko');
    await tapKey(tester, 'destinationAddName');
    await write('kyoto');
    await tapKey(tester, 'destinationSearch');
    expect(find.byKey(const Key('destinationDrag-1')), findsOneWidget);
    expect(find.byKey(const Key('placeSearchAttribution')), findsOneWidget);
  }

  Future<void> openDestinations(WidgetTester tester) async {
    await openTrip(tester);
    await tapKey(tester, 'tripMenu');
    await tapKey(tester, 'tripDestinations');
    expect(find.byType(TripDestinationsScreen), findsOneWidget);
    await addDestinations(tester);
  }

  /// The app closed while the route by car was being changed: the home says it
  /// (F1.5).
  Future<void> leaveRouteChanged(WidgetTester tester) async {
    final store = await EntityStore.open(database);
    final day = (await TripRepository(store).days(tripId)).first.id;
    final stops = await StopRepository(store).stopsOfDay(day);
    final leg = (await LegRepository(
      store,
    ).legsOfDay(day, stops)).firstWhere((leg) => leg.from.slotId == duomo);
    await RouteDrafts(database, store).write(
      RouteDraft(
        id: EntityId.generate(),
        tripId: tripId,
        dayId: day,
        leg: leg,
        mode: LegMode.car,
        savedRoute: leg.route,
        hadRoute: true,
        step: const RouteStep(
          waypoints: [Coordinates(lat: 43.76800, lon: 11.26500)],
          profile: RouteProfile(avoidHighways: true),
        ),
      ),
    );
    ProviderScope.containerOf(
      tester.element(find.byKey(const Key('newTrip'))),
      listen: false,
    ).invalidate(routeToResumeProvider);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('routeDraftResume')), findsOneWidget);
  }

  /// How to reach each screen and sheet of M3 from the home.
  final scenes = <String, Future<void> Function(WidgetTester tester)>{
    'home': (tester) async {},
    _homeInTheAfternoon: (tester) async {
      expect(find.byType(NavigateButton), findsNWidgets(2));
      expect(find.byKey(Key('navigate-${duomo.value}')), findsOneWidget);
    },
    _appsInTheAfternoon: (tester) async {
      await tapKey(tester, 'navigate-${michelangelo.value}');
      expect(find.byType(NavigatorSheet), findsOneWidget);
    },
    'home after changes to a route not saved': leaveRouteChanged,
    'editing a route with the changes of another time': (tester) async {
      await leaveRouteChanged(tester);
      await tapKey(tester, 'routeDraftResume');
      expect(find.byType(EditRouteScreen), findsOneWidget);
      expect(find.textContaining('Il viaggio non è cambiato'), findsOneWidget);
    },
    'settings': (tester) async {
      await tapKey(tester, 'openSettings');
      expect(find.byType(SettingsScreen), findsOneWidget);
    },
    'new trip, step 1': (tester) async {
      await tapKey(tester, 'newTrip');
      expect(find.byKey(const Key('kindItinerary')), findsOneWidget);
    },
    'new trip, step 2': (tester) async {
      await tapKey(tester, 'newTrip');
      await tapKey(tester, 'newTripNext');
      expect(find.byKey(const Key('tripName')), findsOneWidget);
    },
    'new trip, step 2 with destinations': (tester) async {
      await tapKey(tester, 'newTrip');
      await tapKey(tester, 'newTripNext');
      await addDestinations(tester);
      // From the top: no field is cut by the edge of the list.
      await tester.ensureVisible(find.text('Passo 2 di 3'));
      await tester.pumpAndSettle();
    },
    'dates of a trip': (tester) async {
      await openTrip(tester);
      await tapKey(tester, 'tripMenu');
      await tapKey(tester, 'tripEditDates');
      expect(find.byKey(const Key('datesSave')), findsOneWidget);
    },
    'choice of the time zone': (tester) async {
      await openTrip(tester);
      await tapKey(tester, 'tripMenu');
      await tapKey(tester, 'tripChangeTimezone');
      expect(find.byKey(const Key('timezoneSearch')), findsOneWidget);
    },
    'destinations of a trip': openDestinations,
    'place of a destination': (tester) async {
      await openDestinations(tester);
      await tapKey(tester, 'destinationFind-1');
      expect(find.byKey(const Key('placeSearchAttribution')), findsOneWidget);
    },
    'new trip, step 3': (tester) async {
      await tapKey(tester, 'newTrip');
      await tapKey(tester, 'newTripNext');
      await tester.enterText(find.byKey(const Key('tripName')), 'Sicilia');
      await tester.ensureVisible(find.text('Solo i giorni'));
      await tester.tap(find.text('Solo i giorni'));
      await tester.pumpAndSettle();
      await tapKey(tester, 'newTripNext');
      expect(find.byKey(const Key('newTripCreate')), findsOneWidget);
    },
    'day': (tester) async {
      await openTrip(tester);
      expect(find.byKey(const Key('dayRoutesStopped')), findsOneWidget);
    },
    'stop details': openDetails,
    'hours and contacts of a stop': (tester) async {
      await openDetails(tester);
      final container = ProviderScope.containerOf(
        tester.element(find.byType(StopDetailPanel)),
      );
      final now = DateTime.now().toUtc();
      final fresh = PlaceDetails(
        fetchedAt: now,
        openingHours: 'Mo-Su 08:15-18:30',
      );
      final cache = CacheStore(
        await container.read(cacheDatabaseProvider.future),
      );
      await cache.write(
        PlaceDetailsLookup.cacheKind,
        'W477279033',
        fresh.toJson(),
        fetchedAt: now,
      );
      final stops = await container.read(stopRepositoryProvider.future);
      final day = tester
          .widget<StopDetailPanel>(find.byType(StopDetailPanel))
          .dayId;
      final stop = (await stops.stopsOfDay(day))
          .firstWhere((stop) => stop.slotId == uffizi);
      await stops.setPlace(
        stop.stopId,
        PlaceSnapshot(
          name: stop.name,
          osmId: 'W477279033',
          phone: '+39 333 1234567',
          openingHours: 'Tu-Su 08:15-18:30; Mo off',
          details: PlaceDetails(
            fetchedAt: now.subtract(const Duration(days: 31)),
            openingHours: 'Tu-Su 08:15-18:30; Mo off',
          ),
        ),
      );
      container.invalidate(dayStopsProvider);
      await tester.pumpAndSettle();
      await reach(tester, find.byKey(const Key('placeDetailsSave')));
      expect(find.byKey(const Key('phoneDiffers')), findsOneWidget);
      expect(find.byKey(const Key('placeDetailsSource')), findsOneWidget);
    },
    'map of the day': showMap,
    'map of the trip': (tester) async {
      await showMap(tester);
      await tester.tap(
        find.descendant(
          of: find.byKey(const Key('mapView')),
          matching: find.text('Viaggio'),
        ),
      );
      await tester.pumpAndSettle();
    },
    'layers of the map': (tester) async {
      // With the message that says to zoom in, under the list.
      await showLayers(tester, _toilet, zoom: 12);
      expect(find.byKey(const Key('mapLayersZoomIn')), findsOneWidget);
      await tapKey(tester, 'mapLayers');
      expect(find.byType(CheckboxMenuButton), findsNWidgets(6));
    },
    'places of the layers': (tester) async {
      await showLayers(tester, _toilet);
      expect(find.byKey(const Key('mapPlace-N1')), findsOneWidget);
    },
    'places close to each other': (tester) async {
      await showLayers(tester, _group);
      await tester.tap(find.byKey(const Key('mapPlaces-N3')));
      await tester.pumpAndSettle();
      expect(find.text('Quale luogo?'), findsOneWidget);
    },
    'card of a place': (tester) async {
      await showLayers(tester, _alone);
      await tester.tap(find.byKey(const Key('mapPlace-N6')));
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pumpAndSettle();
      expect(find.text('Accesso non verificato'), findsOneWidget);
      expect(find.byKey(const Key('placeDetailsSource')), findsOneWidget);
    },
    'leg details, calculated route': (tester) async {
      await openTrip(tester);
      final leg = find.byKey(Key('leg-${sanMarco.value}-${cena.value}'));
      await reach(tester, leg);
      await tester.tap(leg);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('legRouteRecalculate')), findsOneWidget);
    },
    'leg details by car, route preferences': (tester) async {
      await openTrip(tester);
      final leg = find.byKey(Key('leg-${duomo.value}-${michelangelo.value}'));
      await reach(tester, leg);
      await tester.tap(leg);
      await tester.pumpAndSettle();
      // At the bottom: at the top it would cut the button above it.
      await Scrollable.ensureVisible(
        tester.element(find.byKey(const Key('legRoutePreferences'))),
        alignment: 1,
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('routePreferencesUseTrip')), findsOneWidget);
    },
    'navigation apps for a leg': (tester) async {
      await openTrip(tester);
      final leg = find.byKey(Key('leg-${duomo.value}-${michelangelo.value}'));
      await reach(tester, leg);
      await tester.tap(leg);
      await tester.pumpAndSettle();
      await tapKey(tester, 'legOpenInNavigator');
      expect(find.byType(NavigatorSheet), findsOneWidget);
    },
    'menu of the day': (tester) async {
      await openTrip(tester);
      await tapKey(tester, 'dayMenu');
      expect(find.byKey(const Key('dayOpenInNavigator')), findsOneWidget);
    },
    'parts of a day in a navigation app': (tester) async {
      await openTrip(tester);
      await tapKey(tester, 'dayMenu');
      await tapKey(tester, 'dayOpenInNavigator');
      await tapKey(tester, 'navigator-googleMaps');
      expect(find.byKey(const Key('navigatorStep-1')), findsOneWidget);
    },
    'editing a route': (tester) async {
      await openTrip(tester);
      final key = 'legEditRoute-${duomo.value}-${michelangelo.value}';
      await reach(tester, find.byKey(Key(key)));
      await tapKey(tester, key);
      expect(find.byType(EditRouteScreen), findsOneWidget);
      expect(find.byKey(const Key('editRouteWaypoint-0')), findsOneWidget);
      // With "Go through here" open too.
      final add = find.byKey(const Key('editRouteAddHere'));
      await tester.tapAt(tester.getTopLeft(add) + const Offset(30, -30));
      await tester.pumpAndSettle(const Duration(milliseconds: 300));
      expect(find.byKey(const Key('editRoutePassHere')), findsOneWidget);
    },
    'route preferences of the trip': (tester) async {
      await openTrip(tester);
      await tapKey(tester, 'tripMenu');
      await tapKey(tester, 'tripRoutePreferences');
      expect(find.byType(TripRoutePreferences), findsOneWidget);
    },
    'leg details': (tester) async {
      await openTrip(tester);
      final leg = find.byKey(Key('leg-${colazione.value}-${uffizi.value}'));
      await reach(tester, leg);
      await tester.tap(leg);
      await tester.pumpAndSettle();
      expect(find.byType(LegPanel), findsOneWidget);
    },
    'sheet to add a stop': (tester) async {
      await openTrip(tester);
      await tapKey(tester, 'addStop');
      await tester.enterText(find.byKey(const Key('newStopName')), 'Uffizi');
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();
      expect(find.byType(AddStopSheet), findsOneWidget);
    },
    'a text not saved': writeInVain,
    'the question before leaving it': (tester) async {
      await writeInVain(tester);
      await tapKey(tester, 'closeStopDetail');
      expect(find.byKey(const Key('editRouteLeave')), findsOneWidget);
    },
    'a stop not added': (tester) async {
      await openTrip(tester);
      await tapKey(tester, 'addStop');
      await tester.enterText(find.byKey(const Key('newStopName')), 'Uffizi');
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();
      await breakDisk(database);
      await tapKey(tester, 'placeSuggestion-0');
      expect(find.byType(NotSaved), findsOneWidget);
    },
    'sheet of the plans': (tester) async {
      await openTrip(tester);
      await reach(tester, find.byKey(Key('plans-${uffizi.value}')));
      await tapKey(tester, 'plans-${uffizi.value}');
      expect(find.byType(PlansSheet), findsOneWidget);
    },
    'sheet of the plans of a leg': openLegPlans,
    'sheet of the means of a new plan': (tester) async {
      await openLegPlans(tester);
      // Below the fold, with large text on a small phone.
      await tester.dragUntilVisible(
        find.byKey(const Key('addPlan')),
        find.byType(LegPlansSheet),
        const Offset(0, -100),
      );
      await tapKey(tester, 'addPlan');
      expect(find.byKey(const Key('newPlanMode-walk')), findsOneWidget);
    },
    'time picker': (tester) async {
      await openDetails(tester);
      await tapKey(tester, 'stopTime');
      expect(find.byType(TimePickerDialog), findsOneWidget);
    },
  };

  Future<void> show(
    WidgetTester tester,
    Future<void> Function(WidgetTester tester) scene, {
    required Size size,
    Brightness brightness = Brightness.light,
    double textScale = 1,
    Locale locale = const Locale('it'),
    LocalTime now = const LocalTime(9, 30),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.view.reset);
    await pumpItinerea(
      tester,
      database: database,
      // The routing service is busy: the day says so, with "Retry".
      transport: FakeTransport(
        (uri) => uri.path.endsWith('/route')
            ? jsonAnswer({'error': 'busy'}, status: 429)
            : osmServices()(uri),
      ),
      places: FakePlaces(_places),
      systemLocale: locale,
      systemBrightness: brightness,
      today: _today,
      now: now,
    );
    await scene(tester);
  }

  group('targets, labels and contrast (T7)', () {
    for (final MapEntry(key: name, value: scene) in scenes.entries) {
      // The time picker is Flutter's own: its sizes are not ours to choose.
      if (name == 'time picker') continue;
      for (final brightness in Brightness.values) {
        testWidgets('$name, ${brightness.name}', (tester) async {
          final semantics = tester.ensureSemantics();
          await show(
            tester,
            scene,
            size: const Size(390, 844),
            brightness: brightness,
            now: _nowIn(name),
          );

          await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
          await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
          await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
          await expectLater(tester, meetsGuideline(textContrastGuideline));
          semantics.dispose();
        });
      }
    }
  });

  group('system text at 200%: no overflow', () {
    for (final MapEntry(key: name, value: scene) in scenes.entries) {
      for (final (device, size) in [
        ('small phone', const Size(320, 640)),
        ('phone on its side', const Size(740, 360)),
        ('desktop', const Size(1440, 900)),
      ]) {
        testWidgets('$name, $device', (tester) async {
          await show(
            tester,
            scene,
            size: size,
            textScale: 2,
            now: _nowIn(name),
          );

          expect(tester.takeException(), isNull);
        });
      }
    }
  });
}
