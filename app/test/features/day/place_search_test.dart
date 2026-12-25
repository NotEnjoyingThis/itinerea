// SPDX-License-Identifier: GPL-3.0-or-later

// Adding a stop by searching its place (F1.2, flow FL1), and the opening
// hours and contacts of its place in the details of the stop. The whole app
// on a database in memory; Photon and Nominatim are answered by a fake.

import 'dart:async';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:itinerea/core/database/cache_database.dart';
import 'package:itinerea/core/database/cache_store.dart';
import 'package:itinerea/core/database/data_database.dart';
import 'package:itinerea/core/database/entity_store.dart';
import 'package:itinerea/core/models/ids.dart';
import 'package:itinerea/core/models/place.dart';
import 'package:itinerea/core/models/stop.dart';
import 'package:itinerea/core/models/trip.dart';
import 'package:itinerea/core/providers/place_details_lookup.dart';
import 'package:itinerea/features/day/stop_detail_panel.dart';
import 'package:itinerea/features/day/stop_repository.dart';
import 'package:itinerea/features/trips/trip_plan.dart';
import 'package:itinerea/features/trips/trip_providers.dart';
import 'package:itinerea/features/trips/trip_repository.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/failing_legs.dart';
import '../../support/fake_transport.dart';
import '../../support/osm_samples.dart';
import '../../support/test_app.dart';

const _hours = 'Tu-Su 08:15-18:30; Mo off; Jan 1 off; Dec 25 off';
const _duomo = PlaceSnapshot(
  name: 'Duomo di Firenze',
  coordinates: Coordinates(lat: 43.773145, lon: 11.255963),
);

void main() {
  late DataDatabase database;
  late FakeTransport transport;

  setUp(() {
    database = DataDatabase(NativeDatabase.memory());
    transport = FakeTransport(osmServices());
  });
  tearDown(() => database.close());

  Future<StopRepository> stops() async =>
      StopRepository(await EntityStore.open(database));

  /// A trip of two days; the first has a stop at each place given.
  Future<({EntityId trip, DaySummary day})> createTrip({
    List<PlaceSnapshot> at = const [],
  }) async {
    final trips = TripRepository(await EntityStore.open(database));
    final trip = await trips.createTrip(
      const TripDraft(
        type: SegmentType.itinerary,
        name: 'Toscana',
        dayCount: 2,
        timezone: 'Europe/Rome',
        currency: 'EUR',
      ),
    );
    final day = (await trips.days(trip)).first;
    for (final place in at) {
      await (await stops()).addStop(
        tripId: trip,
        dayId: day.id,
        name: place.name,
        place: place,
      );
    }
    return (trip: trip, day: day);
  }

  Future<void> openTrip(
    WidgetTester tester,
    EntityId trip, {
    Locale locale = const Locale('en'),
    CacheDatabase? cache,
    List<Override> overrides = const [],
  }) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await pumpItinerea(
      tester,
      database: database,
      cache: cache,
      transport: transport,
      systemLocale: locale,
      overrides: overrides,
    );
    await tapKey(tester, 'trip-${trip.value}');
  }

  /// Types [text] in the sheet and waits for the pause after the last key.
  Future<void> type(WidgetTester tester, String text) async {
    await tester.enterText(find.byKey(const Key('newStopName')), text);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
  }

  Future<DayStop> stored(DaySummary day) async =>
      (await (await stops()).stopsOfDay(day.id)).single;

  Future<void> openDetails(WidgetTester tester, String name) async {
    await tester.tap(find.text(name).first);
    await tester.pumpAndSettle();
    expect(find.byType(StopDetailPanel), findsOneWidget);
  }

  String field(WidgetTester tester, String key) => tester
      .widget<TextField>(
        find.descendant(
          of: find.byKey(Key(key)),
          matching: find.byType(TextField),
        ),
      )
      .controller!
      .text;

  group('searching a place (FL1)', () {
    testWidgets('a place found by name is added in two taps', (tester) async {
      final trip = await createTrip();
      await openTrip(tester, trip.trip);

      await tapKey(tester, 'addFirstStop'); // 1
      await type(tester, 'Uffizi');
      expect(find.text('Galleria degli Uffizi'), findsOneWidget);
      expect(find.text('Via dei Girolami, Firenze, Italia'), findsOneWidget);
      expect(find.text('© OpenStreetMap contributors'), findsOneWidget);
      await tapKey(tester, 'placeSuggestion-0'); // 2
      await tester.pumpAndSettle();

      final stop = await stored(trip.day);
      expect(stop.name, 'Galleria degli Uffizi');
      expect(stop.kind, StopKind.place);
      expect(stop.place!.osmId, 'W477279033');
      expect(stop.place!.coordinates!.lat, 43.7683129);
      expect(stop.place!.address, 'Via dei Girolami, Firenze, Italia');
      // Hours and contacts came with one lookup, after the choice.
      expect(stop.place!.openingHours, _hours);
      expect(stop.place!.phone, '+39 055 294883');
      expect(stop.place!.website, 'https://www.uffizi.it');
      expect(transport.requests.map((uri) => uri.path), ['/api/', '/lookup']);
    });

    testWidgets('waits for a pause in typing and for three letters', (
      tester,
    ) async {
      final trip = await createTrip();
      await openTrip(tester, trip.trip);
      await tapKey(tester, 'addFirstStop');

      await tester.enterText(find.byKey(const Key('newStopName')), 'Uf');
      await tester.pump(const Duration(seconds: 1));
      expect(transport.requests, isEmpty);

      for (final text in ['Uff', 'Uffi', 'Uffiz', 'Uffizi']) {
        await tester.enterText(find.byKey(const Key('newStopName')), text);
        await tester.pump(const Duration(milliseconds: 100));
      }
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();

      expect(transport.requests.map((uri) => uri.queryParameters['q']), [
        'Uffizi',
      ]);
    });

    testWidgets('prefers places near the stops of the day', (tester) async {
      final trip = await createTrip(at: const [_duomo]);
      await openTrip(tester, trip.trip);

      await tapKey(tester, 'addStop');
      await type(tester, 'Uffizi');

      final query = transport.requests.single.queryParameters;
      expect(query['lat'], '43.77');
      expect(query['lon'], '11.26');
    });

    testWidgets('looks everywhere if where to start cannot be read', (
      tester,
    ) async {
      final trip = await createTrip(at: const [_duomo]);
      await openTrip(
        tester,
        trip.trip,
        overrides: [
          stopSearchStartProvider.overrideWith(
            (ref, day) async => throw const FileSystemException('disk error'),
          ),
        ],
      );

      await tapKey(tester, 'addStop');
      await tester.enterText(find.byKey(const Key('newStopName')), 'Uffizi');
      await tester.pump(const Duration(milliseconds: 300));
      // It is read again for about 38 seconds: the search waits only for 2.
      await tester.pump(const Duration(milliseconds: 1900));
      expect(transport.requests, isEmpty);
      await tester.pump(const Duration(milliseconds: 200));
      expect(transport.requests.single.queryParameters, isNot(contains('lat')));

      await tester.pumpAndSettle();
      expect(find.text('Galleria degli Uffizi'), findsOneWidget);
    });

    testWidgets('prefers places near the day also for a plan', (tester) async {
      final trip = await createTrip(at: const [_duomo]);
      await openTrip(tester, trip.trip);
      await openDetails(tester, 'Duomo di Firenze');

      await tapKey(tester, 'stopPlans');
      await tapKey(tester, 'addPlan');
      await type(tester, 'Uffizi');

      final query = transport.requests.single.queryParameters;
      expect(query['lat'], '43.77');
      expect(query['lon'], '11.26');
    });

    testWidgets('offline, the sheet says so and the name alone is added', (
      tester,
    ) async {
      transport.goOffline();
      final trip = await createTrip();
      await openTrip(tester, trip.trip);

      await tapKey(tester, 'addFirstStop');
      await type(tester, 'Uffizi');
      expect(
        find.text('No connection: places cannot be searched.'),
        findsOneWidget,
      );
      // The help under the field says the name alone can be added.
      expect(
        find.text('Pick a place found, or add just the name.'),
        findsOneWidget,
      );
      await tapKey(tester, 'newStopAdd');

      final stop = await stored(trip.day);
      expect(stop.name, 'Uffizi');
      expect(stop.kind, StopKind.free);
      expect(stop.place, isNull);
    });

    testWidgets('a busy service can be tried again', (tester) async {
      transport.handler = (_) => jsonAnswer(null, status: 429);
      final trip = await createTrip();
      await openTrip(tester, trip.trip);

      await tapKey(tester, 'addFirstStop');
      await type(tester, 'Uffizi');
      expect(
        find.text('The search service is busy. Try again in a moment.'),
        findsOneWidget,
      );
      transport.handler = osmServices();
      await tapKey(tester, 'placeSearchRetry');

      expect(find.text('Galleria degli Uffizi'), findsOneWidget);
      expect(find.byKey(const Key('placeSearchMessage')), findsNothing);
    });

    testWidgets('nothing found is said plainly', (tester) async {
      transport.handler = osmServices(
        search: const {'type': 'FeatureCollection', 'features': <Object?>[]},
      );
      final trip = await createTrip();
      await openTrip(tester, trip.trip);

      await tapKey(tester, 'addFirstStop');
      await type(tester, 'Qwxyz');

      expect(find.text('No places found.'), findsOneWidget);
    });

    testWidgets('a search service that blocks the app leaves a free stop', (
      tester,
    ) async {
      transport.handler = (_) => jsonAnswer({'error': 'blocked'}, status: 403);
      final trip = await createTrip();
      await openTrip(tester, trip.trip);

      await tapKey(tester, 'addFirstStop');
      await type(tester, 'Uffizi');
      expect(
        find.text('I could not search places. Try again in a moment.'),
        findsOneWidget,
      );
      await tapKey(tester, 'newStopAdd');
      await openDetails(tester, 'Uffizi');
      await tester.enterText(
        find.byKey(const Key('stopName')),
        'Galleria degli Uffizi',
      );
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();

      final stop = await stored(trip.day);
      expect(stop.kind, StopKind.free);
      expect(stop.name, 'Galleria degli Uffizi');
      expect(tester.takeException(), isNull);
    });

    testWidgets('in Italian the sheet speaks Italian and asks local names', (
      tester,
    ) async {
      final trip = await createTrip();
      await openTrip(tester, trip.trip, locale: const Locale('it'));

      await tapKey(tester, 'addFirstStop');
      await type(tester, 'Uffizi');

      expect(transport.requests.single.queryParameters['lang'], 'default');
      expect(find.text('Aggiungi solo il nome'), findsOneWidget);
      expect(find.text('Luogo o nome'), findsOneWidget);
    });
  });

  group('opening hours and contacts in the details of a stop', () {
    testWidgets('come from OpenStreetMap, with the date of the download', (
      tester,
    ) async {
      final trip = await createTrip();
      await openTrip(tester, trip.trip);
      await tapKey(tester, 'addFirstStop');
      await type(tester, 'Uffizi');
      await tapKey(tester, 'placeSuggestion-0');
      await tester.pumpAndSettle();

      await openDetails(tester, 'Galleria degli Uffizi');

      expect(find.byKey(const Key('stopAddress')), findsOneWidget);
      expect(field(tester, 'stopOpeningHours'), _hours);
      expect(field(tester, 'stopPhone'), '+39 055 294883');
      expect(field(tester, 'stopWebsite'), 'https://www.uffizi.it');
      expect(
        find.textContaining('From OpenStreetMap, updated on'),
        findsOneWidget,
      );
      // Downloaded a moment ago: asking again today is not offered.
      expect(find.byKey(const Key('placeDetailsRefresh')), findsNothing);
      expect(transport.requests.map((uri) => uri.path), ['/api/', '/lookup']);
    });

    testWidgets('a place without them leaves the fields empty and editable', (
      tester,
    ) async {
      transport.handler = osmServices(lookup: nominatimNothing);
      final trip = await createTrip();
      await openTrip(tester, trip.trip);
      await tapKey(tester, 'addFirstStop');
      await type(tester, 'Uffizi');
      await tapKey(tester, 'placeSuggestion-2');
      await tester.pumpAndSettle();

      await openDetails(tester, 'Piazzale degli Uffizi');
      expect(field(tester, 'stopOpeningHours'), isEmpty);
      expect(field(tester, 'stopPhone'), isEmpty);
      expect(field(tester, 'stopWebsite'), isEmpty);
      expect(find.byKey(const Key('placeDetailsMessage')), findsNothing);

      await tester.enterText(find.byKey(const Key('stopPhone')), '055 1234');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();

      expect((await stored(trip.day)).place!.phone, '055 1234');
    });

    testWidgets('a details service that blocks leaves the place editable', (
      tester,
    ) async {
      final services = osmServices();
      transport.handler = (uri) => uri.path == '/lookup'
          ? jsonAnswer({'error': 'blocked'}, status: 403)
          : services(uri);
      final trip = await createTrip();
      await openTrip(tester, trip.trip);
      await tapKey(tester, 'addFirstStop');
      await type(tester, 'Uffizi');
      await tapKey(tester, 'placeSuggestion-0');
      await tester.pumpAndSettle();

      await openDetails(tester, 'Galleria degli Uffizi');
      expect(field(tester, 'stopOpeningHours'), isEmpty);
      expect(find.byKey(const Key('placeDetailsMessage')), findsNothing);
      await tester.enterText(
        find.byKey(const Key('stopPhone')),
        '+39 055 294883',
      );
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();

      final stop = await stored(trip.day);
      expect(stop.kind, StopKind.place);
      expect(stop.place!.osmId, 'W477279033');
      expect(stop.place!.phone, '+39 055 294883');
      expect(transport.requests.where((uri) => uri.path == '/lookup'), [
        isA<Uri>(),
      ]);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a saved place is never asked again on its own', (
      tester,
    ) async {
      final trip = await createTrip(
        at: [
          const PlaceSnapshot(
            name: 'Galleria degli Uffizi',
            coordinates: Coordinates(lat: 43.7683, lon: 11.2558),
            osmId: 'W477279033',
          ),
        ],
      );
      await openTrip(tester, trip.trip);

      await openDetails(tester, 'Galleria degli Uffizi');
      await tapKey(tester, 'closeStopDetail');
      await openDetails(tester, 'Galleria degli Uffizi');

      // Only "Update from OpenStreetMap" would ask (PRD 5.6, DECISIONS).
      expect(transport.requests, isEmpty);
      expect(find.byKey(const Key('placeDetailsRefresh')), findsOneWidget);
    });

    testWidgets('an update keeps what the user wrote', (tester) async {
      final trip = await createTrip(
        at: [
          const PlaceSnapshot(
            name: 'Galleria degli Uffizi',
            coordinates: Coordinates(lat: 43.7683, lon: 11.2558),
            osmId: 'W477279033',
            phone: '+39 333 1234567',
          ),
        ],
      );
      await openTrip(tester, trip.trip);
      await openDetails(tester, 'Galleria degli Uffizi');

      await tapKey(tester, 'placeDetailsRefresh');

      final place = (await stored(trip.day)).place!;
      expect(place.phone, '+39 333 1234567');
      expect(place.openingHours, _hours);
      expect(field(tester, 'stopOpeningHours'), _hours);
      expect(
        transport.requests.single.queryParameters['osm_ids'],
        'W477279033',
      );
    });

    testWidgets('offline, the update says so and changes nothing', (
      tester,
    ) async {
      transport.goOffline();
      final trip = await createTrip(
        at: [
          const PlaceSnapshot(
            name: 'Galleria degli Uffizi',
            osmId: 'W477279033',
            openingHours: 'Tu-Su 08:15-18:30',
          ),
        ],
      );
      await openTrip(tester, trip.trip);
      await openDetails(tester, 'Galleria degli Uffizi');

      await tapKey(tester, 'placeDetailsRefresh');

      expect(
        find.text('No connection: hours and contacts cannot be downloaded.'),
        findsOneWidget,
      );
      expect((await stored(trip.day)).place!.openingHours, 'Tu-Su 08:15-18:30');
    });

    testWidgets('a free stop has none of them', (tester) async {
      final trip = await createTrip();
      await (await stops()).addStop(
        tripId: trip.trip,
        dayId: trip.day.id,
        name: 'Pranzo',
      );
      await openTrip(tester, trip.trip);

      await openDetails(tester, 'Pranzo');

      expect(find.byKey(const Key('stopOpeningHours')), findsNothing);
      expect(find.byKey(const Key('placeDetailsRefresh')), findsNothing);
    });
  });

  group('opening hours and contacts downloaded but not saved', () {
    final error = find.text('The hours and contacts could not be saved.');
    final date = find.textContaining('From OpenStreetMap, updated on');
    late CacheDatabase cache;

    setUp(() => cache = CacheDatabase(NativeDatabase.memory()));
    tearDown(() => cache.close());

    // Only the hours of the Uffizi.
    const ofHours = "NEW.fields LIKE '%Tu-Su%'";

    /// How many times Nominatim was asked for the details of a place.
    int lookups() =>
        transport.requests.where((uri) => uri.path == '/lookup').length;

    void expectNotSaved(WidgetTester tester) {
      expect(error, findsOneWidget);
      expect(field(tester, 'stopOpeningHours'), isEmpty);
      // They are not the hours of this stop: no date, nothing to update.
      expect(date, findsNothing);
      expect(find.byKey(const Key('placeDetailsRefresh')), findsNothing);
      expect(tester.takeException(), isNull);
    }

    Future<void> tryAgain(WidgetTester tester) async {
      await tester.ensureVisible(find.text('Try again'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();
    }

    testWidgets('are written again without asking for them, also after the '
        'app was closed', (tester) async {
      final trip = await createTrip();
      await openTrip(tester, trip.trip, cache: cache);
      await tapKey(tester, 'addFirstStop');
      await type(tester, 'Uffizi');
      await breakDisk(database, when: ofHours);
      await tapKey(tester, 'placeSuggestion-0');
      await tester.pumpAndSettle();
      await openDetails(tester, 'Galleria degli Uffizi');
      expectNotSaved(tester);
      await tryAgain(tester);
      expectNotSaved(tester);

      await tester.pumpWidget(const SizedBox());
      await openTrip(tester, trip.trip, cache: cache);
      await openDetails(tester, 'Galleria degli Uffizi');
      expectNotSaved(tester);
      await repairDisk(database);
      await tryAgain(tester);

      expect(error, findsNothing);
      expect(field(tester, 'stopOpeningHours'), _hours);
      expect((await stored(trip.day)).place!.openingHours, _hours);
      expect(date, findsOneWidget);
      expect(lookups(), 1);
    });

    testWidgets('after an update still take the place of the old ones, not '
        'of what the user wrote', (tester) async {
      const old = PlaceSnapshot(
        name: 'Galleria degli Uffizi',
        coordinates: Coordinates(lat: 43.7683, lon: 11.2558),
        osmId: 'W477279033',
        openingHours: 'Mo-Fr 09:00-17:00',
        phone: '+39 333 1234567',
      );
      final before = DateTime.now().subtract(const Duration(days: 2));
      await CacheStore(cache).write(
        PlaceDetailsLookup.cacheKind,
        old.osmId!,
        PlaceDetails(
          fetchedAt: before,
          openingHours: old.openingHours,
        ).toJson(),
        fetchedAt: before,
      );
      final trip = await createTrip(at: [old]);
      await openTrip(tester, trip.trip, cache: cache);
      await openDetails(tester, old.name);
      await breakDisk(database, when: ofHours);

      // Without an answer to wait for, its progress would never end.
      await tapKey(tester, 'placeDetailsRefresh');
      expect(error, findsOneWidget);
      expect(date, findsNothing);
      expect(field(tester, 'stopOpeningHours'), old.openingHours);
      await repairDisk(database);
      await tryAgain(tester);

      final place = (await stored(trip.day)).place!;
      expect(place.openingHours, _hours);
      expect(place.phone, old.phone);
      expect(error, findsNothing);
      expect(lookups(), 1);
    });
  });

  group('long web addresses', () {
    const tooLong = 'Address too long: at most 8,000 characters';

    /// A web address of [length] characters.
    String address(int length) =>
        '${'https://www.duomo.it/a/'.padRight(length - 3, 'x')}end';

    Future<DaySummary> open(
      WidgetTester tester, {
      List<Uri> links = const [],
    }) async {
      final trip = await createTrip(at: [_duomo]);
      final repository = await stops();
      final stop = (await repository.stopsOfDay(trip.day.id)).single;
      await repository.setLinks(stop.stopId, links);
      await openTrip(tester, trip.trip);
      await openDetails(tester, _duomo.name);
      return trip.day;
    }

    Future<void> write(WidgetTester tester, String key, String text) async {
      await tester.ensureVisible(find.byKey(Key(key)));
      await tester.enterText(find.byKey(Key(key)), text);
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
    }

    testWidgets('a website can be changed without losing its end', (
      tester,
    ) async {
      final day = await open(tester);

      // 500 characters, 508 once saved with https://.
      await write(
        tester,
        'stopWebsite',
        address(508).replaceFirst('https://', ''),
      );
      expect(field(tester, 'stopWebsite'), address(508));
      final changed = address(508).replaceFirst('/a/', '/b/');
      await write(tester, 'stopWebsite', changed);

      expect(field(tester, 'stopWebsite'), changed);
      expect((await stored(day)).place!.website, changed);
    });

    testWidgets('of 8,000 characters are saved, of 8,001 are refused and '
        'stay in the field', (tester) async {
      final day = await open(tester);

      await write(tester, 'stopWebsite', address(8000));
      expect((await stored(day)).place!.website, address(8000));
      await write(tester, 'stopWebsite', address(8001));
      expect(find.text(tooLong), findsOneWidget);
      expect(field(tester, 'stopWebsite'), address(8001));
      expect((await stored(day)).place!.website, address(8000));
      await write(tester, 'stopWebsite', '');
      expect(find.text(tooLong), findsNothing);

      await write(tester, 'stopLinkAdd', address(8001));
      expect(find.text(tooLong), findsOneWidget);
      expect(field(tester, 'stopLinkAdd'), address(8001));
      expect((await stored(day)).links, isEmpty);
      await write(tester, 'stopLinkAdd', address(8000));
      expect(find.text(tooLong), findsNothing);
      expect('${(await stored(day)).links.single}', address(8000));
    });

    testWidgets('are measured as they are saved', (tester) async {
      final day = await open(tester);

      // "è" is saved as %C3%A8: 2,000 of them are 12,000 characters.
      for (final key in ['stopWebsite', 'stopLinkAdd']) {
        await write(tester, key, 'www.duomo.it/${'è' * 2000}');
        expect(find.text(tooLong), findsOneWidget, reason: key);
        await write(tester, key, '');
      }
      expect((await stored(day)).place!.website, isNull);
      expect((await stored(day)).links, isEmpty);
    });

    testWidgets('a longer link saved before stays when others are added and '
        'removed', (tester) async {
      final old = Uri.parse(address(9000));
      final day = await open(tester, links: [old]);

      await write(tester, 'stopLinkAdd', 'www.uffizi.it');
      expect((await stored(day)).links, [
        old,
        Uri.parse('https://www.uffizi.it'),
      ]);
      final remove = find.byTooltip('Remove link').last;
      await tester.ensureVisible(remove);
      await tester.pumpAndSettle();
      await tester.tap(remove);
      await tester.pumpAndSettle();

      expect((await stored(day)).links, [old]);
    });
  });

  group('finding the place of a free stop', () {
    Future<DaySummary> freeStop(
      WidgetTester tester,
      String name, {
      List<PlaceSnapshot> after = const [],
    }) async {
      final trip = await createTrip(at: after);
      await (await stops()).addStop(
        tripId: trip.trip,
        dayId: trip.day.id,
        name: name,
      );
      await openTrip(tester, trip.trip);
      await openDetails(tester, name);
      return trip.day;
    }

    testWidgets('the stop gets the place found by its name and keeps it', (
      tester,
    ) async {
      final day = await freeStop(tester, 'Uffizi');

      await tapKey(tester, 'stopFindPlace');
      // Cursor after the name, without a selection handle over the help.
      final text = tester.state<EditableTextState>(
        find.descendant(
          of: find.byKey(const Key('newStopName')),
          matching: find.byType(EditableText),
        ),
      );
      expect(
        text.textEditingValue.selection,
        const TextSelection.collapsed(offset: 6),
      );
      expect(text.selectionOverlay?.handlesAreVisible ?? false, isFalse);
      // Searched at once, with the name of the stop; places only.
      expect(transport.requests.single.queryParameters['q'], 'Uffizi');
      expect(find.text('The name of the stop stays as it is.'), findsOneWidget);
      expect(find.byKey(const Key('newStopAdd')), findsNothing);
      await tapKey(tester, 'placeSuggestion-0');
      await tester.pumpAndSettle();

      final stop = await stored(day);
      expect(stop.name, 'Uffizi');
      expect(stop.kind, StopKind.place);
      expect(stop.place!.osmId, 'W477279033');
      expect(stop.place!.openingHours, _hours);
      expect(field(tester, 'stopOpeningHours'), _hours);
      expect(find.byKey(const Key('stopFindPlace')), findsNothing);
      expect(transport.requests.map((uri) => uri.path), ['/api/', '/lookup']);
    });

    testWidgets('it is searched near the day', (tester) async {
      await freeStop(tester, 'Uffizi', after: const [_duomo]);

      await tapKey(tester, 'stopFindPlace');

      final query = transport.requests.single.queryParameters;
      expect(query['lat'], '43.77');
      expect(query['lon'], '11.26');
    });

    testWidgets('the day stays in view while its legs are read again', (
      tester,
    ) async {
      final trip = await createTrip(
        at: const [
          PlaceSnapshot(
            name: 'Duomo',
            coordinates: Coordinates(lat: 43.7731, lon: 11.256),
          ),
        ],
      );
      await (await stops()).addStop(
        tripId: trip.trip,
        dayId: trip.day.id,
        name: 'Uffizi',
      );
      Completer<void>? reading;
      await openTrip(
        tester,
        trip.trip,
        overrides: [lateLegs((_) => reading?.future)],
      );
      await openDetails(tester, 'Uffizi');
      await tapKey(tester, 'stopFindPlace');

      // The stop has its position before the leg to it is read again.
      reading = Completer();
      await tapKey(tester, 'placeSuggestion-0');
      await tester.pumpAndSettle();
      expect(field(tester, 'stopOpeningHours'), _hours);
      expect(tester.takeException(), isNull);
      expect(find.byType(ErrorWidget), findsNothing);

      reading.complete();
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });

    testWidgets('offline, the stop stays free', (tester) async {
      transport.goOffline();
      final day = await freeStop(tester, 'Uffizi');

      await tapKey(tester, 'stopFindPlace');
      expect(
        find.text('No connection: places cannot be searched.'),
        findsOneWidget,
      );
      // Closes the sheet without choosing.
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();

      final stop = await stored(day);
      expect(stop.kind, StopKind.free);
      expect(stop.place, isNull);
      expect(tester.takeException(), isNull);
    });
  });
}
