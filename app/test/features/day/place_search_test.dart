// SPDX-License-Identifier: GPL-3.0-or-later

// Adding a stop by searching its place (F1.2, flow FL1), and the opening
// hours and contacts of its place in the details of the stop. The whole app
// on a database in memory; Photon and Nominatim are answered by a fake.

import 'dart:async';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';
import 'package:itinerea/core/database/cache_database.dart';
import 'package:itinerea/core/database/cache_store.dart';
import 'package:itinerea/core/database/data_database.dart';
import 'package:itinerea/core/database/entity_store.dart';
import 'package:itinerea/core/models/ids.dart';
import 'package:itinerea/core/models/place.dart';
import 'package:itinerea/core/models/stop.dart';
import 'package:itinerea/core/models/trip.dart';
import 'package:itinerea/core/net/http_transport.dart';
import 'package:itinerea/core/net/throttle.dart';
import 'package:itinerea/core/providers/nominatim_details.dart';
import 'package:itinerea/core/providers/place_details_lookup.dart';
import 'package:itinerea/core/providers/service_providers.dart';
import 'package:itinerea/core/widgets/messages.dart';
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
    Size size = const Size(390, 844),
    double textScale = 1,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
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

    testWidgets('a town is before its province, which says what it is and can '
        'be chosen, also with the text at 200%', (tester) async {
      transport.handler = osmServices(
        search: {'features': photonAreas['Siena']},
        lookup: const <Object?>[],
      );
      final trip = await createTrip();
      await openTrip(
        tester,
        trip.trip,
        size: const Size(320, 640),
        textScale: 2,
      );
      await tapKey(tester, 'addStop');
      await type(tester, 'Siena');

      expect(
        [
          for (final index in [0, 1])
            (tester
                        .widget<ListTile>(
                          find.byKey(Key('placeSuggestion-$index')),
                        )
                        .subtitle!
                    as Text)
                .data,
        ],
        ['Toscana, Italia', 'Province or county\nToscana, Italia'],
      );
      expect(tester.takeException(), isNull);
      final province = find.byKey(const Key('placeSuggestion-1'));
      await tester.ensureVisible(province);
      await tester.pumpAndSettle();
      await tester.tap(province);
      await tester.pumpAndSettle();

      // As every other place: what it is stays in the list.
      expect((await stored(trip.day)).place!.toJson()..remove('details'), {
        'name': 'Siena',
        'coordinates': {'lat': 43.1672059, 'lon': 11.467561},
        'address': 'Toscana, Italia',
        'osmId': 'R42172',
      });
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

  group('the sheet that adds a stop, whatever the room', () {
    /// Opens or closes a keyboard [height] high, as Android does: a step at a
    /// time.
    Future<void> keyboard(WidgetTester tester, double height) async {
      final from = tester.view.viewInsets.bottom;
      for (final part in [0.3, 0.6, 1.0]) {
        tester.view.viewInsets = FakeViewPadding(
          bottom: from + (height - from) * part,
        );
        await tester.pump();
      }
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    }

    bool writing(WidgetTester tester) => tester
        .state<EditableTextState>(find.byType(EditableText))
        .widget
        .focusNode
        .hasFocus;

    /// Brings [key] in sight, above the keyboard.
    Future<void> reach(WidgetTester tester, String key) async {
      await tester.ensureVisible(find.byKey(Key(key)));
      await tester.pumpAndSettle();
      expect(find.byKey(Key(key)).hitTestable(), findsOneWidget, reason: key);
      expect(
        tester.getCenter(find.byKey(Key(key))).dy,
        lessThan(
          tester.view.physicalSize.height - tester.view.viewInsets.bottom,
        ),
        reason: key,
      );
    }

    // A bug: what did not fit was out of the screen or under the keyboard.
    for (final (where, size, height, scale) in [
      ('a phone on its side, text at 200%', const Size(740, 360), 0.0, 2.0),
      ('a phone on its side, keyboard', const Size(740, 360), 230.0, 1.0),
      (
        'a phone on its side, keyboard, text at 200%',
        const Size(740, 360),
        230.0,
        2.0,
      ),
      (
        'a small phone, keyboard, text at 200%',
        const Size(320, 640),
        260.0,
        2.0,
      ),
    ]) {
      testWidgets('$where: places found and "Add only the name" are reached, '
          'and the field keeps text and cursor', (tester) async {
        final trip = await createTrip();
        await openTrip(tester, trip.trip, size: size, textScale: scale);
        await tapKey(tester, 'addStop');
        expect(tester.takeException(), isNull);
        await keyboard(tester, height);
        expect(writing(tester), isTrue);

        await type(tester, 'Uffizi');
        expect(tester.takeException(), isNull);
        await reach(tester, 'placeSuggestion-0');
        await reach(tester, 'newStopAdd');
        // The same field: another one would close the keyboard and open it
        // again.
        final field = tester.state(find.byType(EditableText));
        for (final now in [0.0, height]) {
          await keyboard(tester, now);
          expect(tester.state(find.byType(EditableText)), same(field));
        }
        expect(writing(tester), isTrue);
        expect(find.widgetWithText(TextField, 'Uffizi'), findsOneWidget);

        await reach(tester, 'newStopAdd');
        await tester.tap(find.byKey(const Key('newStopAdd')));
        await tester.pumpAndSettle();
        expect((await stored(trip.day)).name, 'Uffizi');
      });
    }

    testWidgets('what was not saved is said at the top, also on a phone on '
        'its side with the keyboard', (tester) async {
      final trip = await createTrip();
      await openTrip(tester, trip.trip, size: const Size(740, 360));
      await tapKey(tester, 'addStop');
      await keyboard(tester, 230);
      await type(tester, 'Uffizi');
      await breakDisk(database);
      await reach(tester, 'newStopAdd');
      await tester.tap(find.byKey(const Key('newStopAdd')));
      await tester.pumpAndSettle();

      final retry = find.descendant(
        of: find.byType(NotSaved),
        matching: find.text('Try again'),
      );
      expect(retry.hitTestable(), findsOneWidget);
      expect(tester.getRect(retry).bottom, lessThanOrEqualTo(360 - 230));
      await repairDisk(database);
      await tester.tap(retry);
      await tester.pumpAndSettle();
      expect((await stored(trip.day)).name, 'Uffizi');
    });

    testWidgets('with room, "Add only the name" stays in sight under the '
        'places found, and so does the field', (tester) async {
      transport = FakeTransport(
        osmServices(
          search: {
            ...photonUffizi,
            'features': [
              for (var i = 0; i < 6; i++)
                for (final place in photonUffizi['features']! as List<Object?>)
                  {
                    ...place! as Map<String, Object?>,
                    'properties': {
                      ...(place as Map)['properties'] as Map<String, Object?>,
                      'osm_id': i + 1,
                      'name': 'Uffizi $i',
                    },
                  },
            ],
          },
        ),
      );
      final trip = await createTrip();
      await openTrip(tester, trip.trip);
      await tapKey(tester, 'addFirstStop');
      await keyboard(tester, 320);
      await type(tester, 'Uffizi');
      expect(find.byKey(const Key('placeSuggestion-5')), findsOneWidget);
      final add = find.byKey(const Key('newStopAdd'));
      expect(add.hitTestable(), findsOneWidget);
      final field = tester.getTopLeft(find.byType(EditableText));
      expect(field.dy, greaterThan(0));

      // Only the places move.
      await tester.drag(
        find.byKey(const Key('placeSuggestion-1')),
        const Offset(0, -400),
      );
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(find.byType(EditableText)), field);
      expect(add.hitTestable(), findsOneWidget);
      expect(
        find.byKey(const Key('placeSuggestion-5')).hitTestable(),
        findsOneWidget,
      );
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

    testWidgets('the hours are also in words, under the field that keeps the '
        'format of OpenStreetMap', (tester) async {
      const hours = 'Mo-Su 09:00-19:00; PH off';
      final trip = await createTrip(
        at: [const PlaceSnapshot(name: 'Uffizi', openingHours: hours)],
      );
      await openTrip(tester, trip.trip);
      await openDetails(tester, 'Uffizi');
      String? inWords() => tester
          .widgetList<Text>(find.byKey(const Key('openingHoursInWords')))
          .singleOrNull
          ?.data;

      expect(field(tester, 'stopOpeningHours'), hours);
      expect(inWords(), 'Mon–Sun: 9:00 AM–7:00 PM\npublic holidays: closed');

      // Not understood, they are in the field and nowhere else.
      for (final (text, words) in [
        ('24/7', 'Always open'),
        ('sunrise-sunset', null),
        ('', null),
      ]) {
        final box = find.byKey(const Key('stopOpeningHours'));
        await tester.ensureVisible(box);
        await tester.enterText(box, text);
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pumpAndSettle();
        expect(inWords(), words, reason: text);
      }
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
      // OpenStreetMap was asked, and has none.
      expect(find.byKey(const Key('placeDetailsSource')), findsOneWidget);

      await tester.enterText(find.byKey(const Key('stopPhone')), '055 1234');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();

      expect((await stored(trip.day)).place!.phone, '055 1234');
      // The only value there is, and it is not of OpenStreetMap.
      expect(find.byKey(const Key('phoneDiffers')), findsOneWidget);
      expect(find.byKey(const Key('placeDetailsSource')), findsNothing);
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

  group('the hours and contacts of a stop are those of their own date:', () {
    const uffizi = PlaceSnapshot(
      name: 'Uffizi',
      coordinates: Coordinates(lat: 43.7683, lon: 11.2558),
      osmId: 'W477279033',
    );
    final error = find.text('The hours and contacts could not be saved.');
    final toSave = find.text(
      'Hours and contacts are already downloaded, but not saved in this stop '
      'yet.',
    );
    final date = find.byKey(const Key('placeDetailsSource'));
    final differs = find.text('Different from OpenStreetMap');
    final elsewhere = find.text(
      'OpenStreetMap has this place somewhere else: the hours and contacts '
      'downloaded are not used.',
    );
    final now = DateTime.now().toUtc();
    final before = PlaceDetails(
      fetchedAt: now.subtract(const Duration(days: 3)),
      openingHours: 'Mo-Fr 09:00-17:00',
      phone: '+39 055 000000',
    );
    late CacheDatabase cache;

    setUp(() => cache = CacheDatabase(NativeDatabase.memory()));
    tearDown(() => cache.close());

    // Only the hours of the Uffizi.
    const ofHours = "NEW.fields LIKE '%Tu-Su%'";

    /// How many times Nominatim was asked for the details of a place.
    int lookups() =>
        transport.requests.where((uri) => uri.path == '/lookup').length;

    Future<void> download(PlaceDetails details) => CacheStore(cache).write(
      PlaceDetailsLookup.cacheKind,
      uffizi.osmId!,
      details.toJson(),
      fetchedAt: details.fetchedAt,
    );

    /// A trip with a stop at the Uffizi for each name, all with [details].
    Future<({EntityId trip, DaySummary day})> tripWith(
      PlaceDetails? details, {
      List<String> names = const ['Uffizi'],
    }) async {
      final trip = await createTrip(
        at: [for (final name in names) uffizi.copyWith(name: name)],
      );
      final repository = await stops();
      if (details != null) {
        for (final stop in await repository.stopsOfDay(trip.day.id)) {
          await repository.applyPlaceDetails(
            stop.stopId,
            osmId: uffizi.osmId!,
            details: details,
          );
        }
      }
      return trip;
    }

    Future<void> write(WidgetTester tester, String key, String text) async {
      await tester.ensureVisible(find.byKey(Key(key)));
      await tester.enterText(find.byKey(Key(key)), text);
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
    }

    void expectUpdatedOn(WidgetTester tester, DateTime at) => expect(
      tester.widget<Text>(date).data,
      isIn([
        // What is of now may be of tomorrow, if midnight comes meanwhile.
        for (final day in [at, if (at == now) DateTime.now()])
          'From OpenStreetMap, updated on ${DateFormat.yMMMd('en').format(day.toLocal())}',
      ]),
    );

    /// Which of the buttons under the contacts is there; null for none.
    /// Never two.
    String? button() {
      final shown = [
        for (final key in [
          'placeDetailsSave',
          'placeDetailsRefresh',
          'placeDetailsFill',
        ])
          if (find.byKey(Key(key)).evaluate().isNotEmpty) key,
      ];
      expect(shown.length, lessThan(2));
      return shown.firstOrNull;
    }

    Future<void> tryAgain(WidgetTester tester) async {
      await tester.ensureVisible(find.text('Try again'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();
    }

    testWidgets('the same place in two stops, the second is updated without '
        'asking again', (tester) async {
      await download(before);
      final trip = await tripWith(before, names: ['Uffizi', 'Uffizi again']);
      final repository = await stops();
      final second = (await repository.stopsOfDay(trip.day.id)).last;
      await repository.setPhone(second.stopId, '+39 333 1234567');
      await openTrip(
        tester,
        trip.trip,
        cache: cache,
        overrides: [
          // A slow disk: the cache is read again first.
          dayStopsProvider.overrideWith((ref, dayId) async {
            final read = await repository.stopsOfDay(dayId);
            await Future<void>.delayed(const Duration(milliseconds: 50));
            return read;
          }),
        ],
      );

      await openDetails(tester, 'Uffizi');
      expectUpdatedOn(tester, before.fetchedAt);
      await tapKey(tester, 'placeDetailsRefresh');
      expect(field(tester, 'stopOpeningHours'), _hours);
      expect(field(tester, 'stopPhone'), '+39 055 294883');
      expectUpdatedOn(tester, now);
      expect(button(), isNull);
      await tapKey(tester, 'closeStopDetail');

      await openDetails(tester, 'Uffizi again');
      expect(field(tester, 'stopOpeningHours'), before.openingHours);
      expectUpdatedOn(tester, before.fetchedAt);
      expect(toSave, findsOneWidget);
      expect(button(), 'placeDetailsSave');
      final save = find.byKey(const Key('placeDetailsSave'));
      await tester.ensureVisible(save);
      await tester.pumpAndSettle();
      await tester.tap(save);
      // It does not flash while the stop is saved and read again.
      for (var i = 0; i < 100; i++) {
        await tester.pump(const Duration(milliseconds: 1));
        expect(toSave, findsNothing);
      }
      await tester.pumpAndSettle();

      expect(field(tester, 'stopOpeningHours'), _hours);
      expect(field(tester, 'stopPhone'), '+39 333 1234567');
      expect(find.byKey(const Key('phoneDiffers')), findsOneWidget);
      expect(differs, findsOneWidget);
      expectUpdatedOn(tester, now);
      expect(toSave, findsNothing);
      expect(button(), isNull);
      expect(lookups(), 1);
    });

    testWidgets('one stop, when the map downloaded its place again', (
      tester,
    ) async {
      final trip = await tripWith(before);
      await download(
        PlaceDetails(fetchedAt: now, openingHours: 'Mo-Su 10:00-20:00'),
      );
      transport.goOffline();
      await openTrip(tester, trip.trip, cache: cache);
      await openDetails(tester, 'Uffizi');
      expectUpdatedOn(tester, before.fetchedAt);
      expect(button(), 'placeDetailsSave');

      await tapKey(tester, 'placeDetailsSave');

      expect(field(tester, 'stopOpeningHours'), 'Mo-Su 10:00-20:00');
      expect(
        field(tester, 'stopPhone'),
        isEmpty,
        reason: 'gone from OpenStreetMap',
      );
      expectUpdatedOn(tester, now);
      expect(transport.requests, isEmpty);
    });

    testWidgets('a download that would change nothing has nothing to save, '
        'only its date', (tester) async {
      final trip = await tripWith(before);
      final repository = await stops();
      final stop = await stored(trip.day);
      await repository.setPhone(stop.stopId, '+39 333 1234567');
      await download(
        PlaceDetails(
          fetchedAt: now,
          openingHours: before.openingHours,
          phone: '+39 055 294883',
        ),
      );
      await openTrip(tester, trip.trip, cache: cache);
      await openDetails(tester, 'Uffizi');
      expect(toSave, findsNothing);
      expect(button(), 'placeDetailsRefresh');

      await tapKey(tester, 'placeDetailsRefresh');

      expectUpdatedOn(tester, now);
      expect(field(tester, 'stopPhone'), '+39 333 1234567');
      expect(button(), isNull);
      expect(transport.requests, isEmpty);
    });

    testWidgets('a place added now that could not be saved says so by itself '
        'only after a try, and is saved without asking again, also after the '
        'app was closed', (tester) async {
      final trip = await createTrip();
      await openTrip(tester, trip.trip, cache: cache);
      await tapKey(tester, 'addFirstStop');
      await type(tester, 'Uffizi');
      await breakDisk(database, when: ofHours);
      await tapKey(tester, 'placeSuggestion-0');
      await tester.pumpAndSettle();
      await openDetails(tester, 'Galleria degli Uffizi');

      void expectNoDate() {
        expect(field(tester, 'stopOpeningHours'), isEmpty);
        expect(date, findsNothing);
        expect(differs, findsNothing);
        expect(tester.takeException(), isNull);
      }

      expect(toSave, findsOneWidget);
      expect(error, findsNothing);
      expectNoDate();
      await tapKey(tester, 'placeDetailsSave');
      expect(error, findsOneWidget);
      expect(toSave, findsNothing);
      expect(button(), isNull);
      expectNoDate();
      await tryAgain(tester);
      expect(error, findsOneWidget);

      await tester.pumpWidget(const SizedBox());
      await openTrip(tester, trip.trip, cache: cache);
      await openDetails(tester, 'Galleria degli Uffizi');
      expect(error, findsNothing);
      expect(toSave, findsOneWidget);
      expectNoDate();
      await repairDisk(database);
      await tapKey(tester, 'placeDetailsSave');

      expect(error, findsNothing);
      expect(toSave, findsNothing);
      expect(field(tester, 'stopOpeningHours'), _hours);
      expect((await stored(trip.day)).place!.openingHours, _hours);
      expectUpdatedOn(tester, now);
      expect(lookups(), 1);
    });

    testWidgets('an update not saved leaves the old values and their date, '
        'then takes their place, not that of what the user wrote', (
      tester,
    ) async {
      await download(before);
      final trip = await tripWith(before);
      final stop = await stored(trip.day);
      await (await stops()).setPhone(stop.stopId, '+39 333 1234567');
      await openTrip(tester, trip.trip, cache: cache);
      await openDetails(tester, 'Uffizi');
      await breakDisk(database, when: ofHours);

      // Without an answer to wait for, its progress would never end.
      await tapKey(tester, 'placeDetailsRefresh');
      expect(error, findsOneWidget);
      expect(field(tester, 'stopOpeningHours'), before.openingHours);
      expectUpdatedOn(tester, before.fetchedAt);
      await repairDisk(database);
      await tryAgain(tester);

      final place = (await stored(trip.day)).place!;
      expect(place.openingHours, _hours);
      expect(place.phone, '+39 333 1234567');
      expect(error, findsNothing);
      expectUpdatedOn(tester, now);
      expect(lookups(), 1);
    });

    testWidgets('"Try again" saves a download of days ago as it is', (
      tester,
    ) async {
      await download(
        PlaceDetails(fetchedAt: before.fetchedAt, openingHours: _hours),
      );
      final trip = await tripWith(null);
      await openTrip(tester, trip.trip, cache: cache);
      await openDetails(tester, 'Uffizi');
      await breakDisk(database, when: ofHours);
      await tapKey(tester, 'placeDetailsSave');
      expect(error, findsOneWidget);
      await repairDisk(database);

      await tryAgain(tester);

      expect(field(tester, 'stopOpeningHours'), _hours);
      expectUpdatedOn(tester, before.fetchedAt);
      expect(transport.requests, isEmpty);
    });

    testWidgets('what was not saved in a plan is not said of another', (
      tester,
    ) async {
      await download(PlaceDetails(fetchedAt: now, openingHours: _hours));
      final trip = await tripWith(null);
      final repository = await stops();
      final stop = await stored(trip.day);
      await openTrip(tester, trip.trip, cache: cache);
      await openDetails(tester, 'Uffizi');
      await breakDisk(database, when: ofHours);
      await tapKey(tester, 'placeDetailsSave');
      expect(error, findsOneWidget);

      final plan = await repository.addPlan(
        tripId: trip.trip,
        slotId: stop.slotId,
        name: 'Uffizi, by night',
        place: uffizi,
      );
      await repository.setActivePlan(stop.slotId, plan);
      ProviderScope.containerOf(tester.element(find.byType(StopDetailPanel)))
          .invalidate(dayStopsProvider);
      await tester.pumpAndSettle();

      expect(find.text('Uffizi, by night'), findsWidgets);
      expect(error, findsNothing);
      expect(toSave, findsOneWidget);
    });

    testWidgets('what is on this device is not offered when it is of another '
        'place, or older than 30 days', (tester) async {
      await download(
        PlaceDetails(
          fetchedAt: now,
          openingHours: _hours,
          coordinates: const Coordinates(lat: 45, lon: 9),
        ),
      );
      final trip = await tripWith(null);
      await openTrip(tester, trip.trip, cache: cache);
      await openDetails(tester, 'Uffizi');
      expect(toSave, findsNothing);
      expect(button(), isNull);
      // Nor is there a button without a word.
      expect(elsewhere, findsOneWidget);

      await tester.pumpWidget(const SizedBox());
      await download(
        PlaceDetails(
          fetchedAt: now.subtract(const Duration(days: 31)),
          openingHours: _hours,
        ),
      );
      await openTrip(tester, trip.trip, cache: cache);
      await openDetails(tester, 'Uffizi');
      expect(toSave, findsNothing);
      expect(button(), 'placeDetailsRefresh');
    });

    testWidgets('a stop updated today on another device is not asked again '
        'here', (tester) async {
      await download(before);
      final trip = await tripWith(
        PlaceDetails(fetchedAt: now, openingHours: _hours),
      );
      await openTrip(tester, trip.trip, cache: cache);
      await openDetails(tester, 'Uffizi');

      expectUpdatedOn(tester, now);
      expect(button(), isNull);
    });

    testWidgets('a download that only takes values away is not said to have '
        'some to save', (tester) async {
      final trip = await tripWith(before);
      await download(PlaceDetails(fetchedAt: now));
      await openTrip(tester, trip.trip, cache: cache);
      await openDetails(tester, 'Uffizi');
      expect(toSave, findsNothing);
      expect(button(), 'placeDetailsRefresh');

      await tapKey(tester, 'placeDetailsRefresh');

      expect(field(tester, 'stopOpeningHours'), isEmpty);
      expect(field(tester, 'stopPhone'), isEmpty);
      expectUpdatedOn(tester, now);
      expect(button(), isNull);
      expect(transport.requests, isEmpty);
    });

    testWidgets('of more than 30 days ago they may have changed, whatever '
        'this device has', (tester) async {
      final old = PlaceDetails(
        fetchedAt: now.subtract(const Duration(days: 31)),
        openingHours: _hours,
      );
      await download(PlaceDetails(fetchedAt: now, openingHours: 'Mo-Su'));
      final trip = await tripWith(old);
      await openTrip(tester, trip.trip, cache: cache);
      await openDetails(tester, 'Uffizi');

      expect(
        tester.widget<Text>(date).data,
        endsWith(': they may have changed'),
      );
    });

    testWidgets('an update that finds another place says so, also later', (
      tester,
    ) async {
      final trip = await createTrip(
        at: [
          const PlaceSnapshot(
            name: 'Uffizi',
            coordinates: Coordinates(lat: 45, lon: 9),
            osmId: 'W477279033',
          ),
        ],
      );
      await openTrip(tester, trip.trip, cache: cache);
      await openDetails(tester, 'Uffizi');

      await tapKey(tester, 'placeDetailsRefresh');

      expect(elsewhere, findsOneWidget);
      expect(field(tester, 'stopOpeningHours'), isEmpty);
      expect(date, findsNothing);

      await tester.pumpWidget(const SizedBox());
      await openTrip(tester, trip.trip, cache: cache);
      await openDetails(tester, 'Uffizi');
      expect(elsewhere, findsOneWidget);
      expect(lookups(), 1);
    });

    testWidgets('an update that finds another place says so also when the '
        'details of the stop are dated in the future', (tester) async {
      await download(
        PlaceDetails(
          fetchedAt: now,
          openingHours: _hours,
          coordinates: const Coordinates(lat: 45, lon: 9),
        ),
      );
      // The clock was wrong when they were saved.
      final trip = await tripWith(
        PlaceDetails(
          fetchedAt: now.add(const Duration(days: 400)),
          openingHours: 'Mo-Fr 09:00-17:00',
        ),
      );
      await openTrip(tester, trip.trip, cache: cache);
      await openDetails(tester, 'Uffizi');

      expect(elsewhere, findsOneWidget);
      expect(toSave, findsNothing);
    });

    testWidgets('the error of a download goes once another way has brought '
        'them', (tester) async {
      final trip = await tripWith(null);
      final stop = await stored(trip.day);
      await openTrip(tester, trip.trip, cache: cache);
      await openDetails(tester, 'Uffizi');
      transport.goOffline();
      await tapKey(tester, 'placeDetailsRefresh');
      final message = find.byKey(const Key('placeDetailsMessage'));
      expect(message, findsOneWidget);

      await (await stops()).applyPlaceDetails(
        stop.stopId,
        osmId: uffizi.osmId!,
        details: PlaceDetails(fetchedAt: now, openingHours: _hours),
      );
      ProviderScope.containerOf(tester.element(find.byType(StopDetailPanel)))
          .invalidate(dayStopsProvider);
      await tester.pumpAndSettle();

      expectUpdatedOn(tester, now);
      expect(message, findsNothing);
    });

    testWidgets('the error of a download goes once another stop has brought '
        'them to this device', (tester) async {
      final trip = await tripWith(null);
      await openTrip(tester, trip.trip, cache: cache);
      await openDetails(tester, 'Uffizi');
      transport.goOffline();
      await tapKey(tester, 'placeDetailsRefresh');
      final message = find.byKey(const Key('placeDetailsMessage'));
      expect(message, findsOneWidget);

      await download(PlaceDetails(fetchedAt: now, openingHours: _hours));
      ProviderScope.containerOf(tester.element(find.byType(StopDetailPanel)))
          .invalidate(cachedPlaceDetailsProvider(uffizi.osmId!));
      await tester.pumpAndSettle();

      expect(message, findsNothing);
      expect(toSave, findsOneWidget);
    });

    testWidgets('a place somewhere else is not said by a download older than '
        'the details of the stop, or than 30 days', (tester) async {
      PlaceDetails away(Duration age) => PlaceDetails(
        fetchedAt: now.subtract(age),
        openingHours: _hours,
        coordinates: const Coordinates(lat: 45, lon: 9),
      );
      await download(away(const Duration(days: 3)));
      final updated = await tripWith(
        PlaceDetails(fetchedAt: now, openingHours: _hours),
      );
      await openTrip(tester, updated.trip, cache: cache);
      await openDetails(tester, 'Uffizi');
      expectUpdatedOn(tester, now);
      expect(elsewhere, findsNothing);

      await tester.pumpWidget(const SizedBox());
      await download(away(const Duration(days: 31)));
      final never = await tripWith(null);
      await openTrip(tester, never.trip, cache: cache);
      await openDetails(tester, 'Uffizi');
      expect(elsewhere, findsNothing);
      expect(button(), 'placeDetailsRefresh');
    });

    testWidgets('an answer that comes after another plan is shown says '
        'nothing there', (tester) async {
      final trip = await tripWith(null);
      final repository = await stops();
      final stop = await stored(trip.day);
      await openTrip(tester, trip.trip, cache: cache);
      await openDetails(tester, 'Uffizi');
      final answer = Completer<TransportResponse>();
      transport.handler = (_) => answer.future;
      final refresh = find.byKey(const Key('placeDetailsRefresh'));
      await tester.ensureVisible(refresh);
      await tester.pumpAndSettle();
      await tester.tap(refresh);
      await tester.pump();
      expect(find.byType(CircularProgressIndicator), findsOneWidget);

      final plan = await repository.addPlan(
        tripId: trip.trip,
        slotId: stop.slotId,
        name: 'Bargello',
        place: _duomo.copyWith(name: 'Bargello'),
      );
      await repository.setActivePlan(stop.slotId, plan);
      ProviderScope.containerOf(tester.element(find.byType(StopDetailPanel)))
          .invalidate(dayStopsProvider);
      await tester.pumpAndSettle();
      expect(find.byType(CircularProgressIndicator), findsNothing);
      answer.complete(jsonAnswer(null, status: 429));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('placeDetailsMessage')), findsNothing);
      expect(error, findsNothing);
    });

    testWidgets('the error of a save goes once another way has saved them', (
      tester,
    ) async {
      final today = PlaceDetails(
        fetchedAt: now,
        openingHours: _hours,
        phone: '+39 055 294883',
      );
      await download(today);
      final trip = await tripWith(null);
      final stop = await stored(trip.day);
      await openTrip(tester, trip.trip, cache: cache);
      await openDetails(tester, 'Uffizi');
      await breakDisk(database, when: ofHours);
      await tapKey(tester, 'placeDetailsSave');
      expect(error, findsOneWidget);
      await repairDisk(database);

      await (await stops()).applyPlaceDetails(
        stop.stopId,
        osmId: uffizi.osmId!,
        details: today,
      );
      ProviderScope.containerOf(tester.element(find.byType(StopDetailPanel)))
          .invalidate(dayStopsProvider);
      await tester.pumpAndSettle();
      expect(error, findsNothing);
      await write(tester, 'stopPhone', '');

      expect(error, findsNothing);
      expect(button(), 'placeDetailsFill');
    });

    testWidgets('empty fields that cannot be filled say it, and still can be '
        'later', (tester) async {
      final today = PlaceDetails(fetchedAt: now, openingHours: _hours);
      await download(today);
      final trip = await tripWith(today);
      final repository = await stops();
      final stop = await stored(trip.day);
      await repository.setOpeningHours(stop.stopId, '');
      await openTrip(tester, trip.trip, cache: cache);
      await openDetails(tester, 'Uffizi');
      await breakDisk(database);

      await tapKey(tester, 'placeDetailsFill');

      expect(
        find.text('The change could not be saved. Try again.').hitTestable(),
        findsOneWidget,
      );
      expect(field(tester, 'stopOpeningHours'), isEmpty);
      expect(button(), 'placeDetailsFill');
    });

    /// Adds from the details open an alternative at the Uffizi, and closes
    /// the list of the plans.
    Future<void> addPlanAtUffizi(WidgetTester tester) async {
      await tapKey(tester, 'stopPlans');
      await tapKey(tester, 'addPlan');
      await type(tester, 'Uffizi');
      await tapKey(tester, 'placeSuggestion-0');
      await tester.pumpAndSettle();
      Navigator.of(tester.element(find.byKey(const Key('plan-b')))).pop();
      await tester.pumpAndSettle();
    }

    // A bug: the field was filled again without a word.
    testWidgets('a field cleared stays so when an alternative at the same '
        'place is added, and can still be filled', (tester) async {
      final today = PlaceDetails(
        fetchedAt: now,
        openingHours: _hours,
        phone: '+39 055 294883',
      );
      await download(today);
      final trip = await tripWith(today);
      await openTrip(tester, trip.trip, cache: cache);
      await openDetails(tester, 'Uffizi');
      await write(tester, 'stopPhone', '');

      await addPlanAtUffizi(tester);

      final slot = (await stored(trip.day)).slotId;
      final plans = await (await stops()).plansOf(slot);
      expect(plans.first.place!.phone, isNull);
      expect(plans.last.place!.phone, '+39 055 294883');
      expect(field(tester, 'stopPhone'), isEmpty);
      expect(button(), 'placeDetailsFill');

      await tapKey(tester, 'placeDetailsFill');
      expect(field(tester, 'stopPhone'), '+39 055 294883');
      expect((await stored(trip.day)).place!.phone, '+39 055 294883');
    });

    testWidgets('an alternative at the same place does not change the other, '
        'which offers what it brought', (tester) async {
      final trip = await tripWith(before);
      await openTrip(tester, trip.trip, cache: cache);
      await openDetails(tester, 'Uffizi');

      await addPlanAtUffizi(tester);

      final slot = (await stored(trip.day)).slotId;
      final plans = await (await stops()).plansOf(slot);
      expect(plans.last.place!.openingHours, _hours);
      expect(plans.first.place!.openingHours, before.openingHours);
      expect(field(tester, 'stopOpeningHours'), before.openingHours);
      expectUpdatedOn(tester, before.fetchedAt);
      expect(button(), 'placeDetailsSave');
    });

    testWidgets('of a clock a few minutes ahead, they are not replaced by '
        'what is on this device', (tester) async {
      await download(PlaceDetails(fetchedAt: now, openingHours: 'Mo-Su'));
      final trip = await tripWith(
        PlaceDetails(
          fetchedAt: now.add(const Duration(minutes: 3)),
          openingHours: _hours,
        ),
      );
      await openTrip(tester, trip.trip, cache: cache);
      await openDetails(tester, 'Uffizi');

      expect(toSave, findsNothing);
      expect(button(), isNull);
      expect(tester.widget<Text>(date).data, isNot(contains('unknown')));
    });

    // A bug: "updated on Jan 30, 2028".
    testWidgets('saved by a clock that was wrong, they have no known date and '
        'are updated with the right one', (tester) async {
      final wrong = PlaceDetails(
        fetchedAt: now.add(const Duration(days: 400)),
        openingHours: 'Mo-Fr 09:00-17:00',
      );
      await download(wrong);
      final trip = await tripWith(wrong);
      await openTrip(tester, trip.trip, cache: cache);
      await openDetails(tester, 'Uffizi');
      expect(
        tester.widget<Text>(date).data,
        'From OpenStreetMap, update date unknown: they may have changed',
      );
      expect(button(), 'placeDetailsRefresh');

      await tapKey(tester, 'placeDetailsRefresh');

      expect(field(tester, 'stopOpeningHours'), _hours);
      expectUpdatedOn(tester, now);
      expect(button(), isNull);
      expect(lookups(), 1);
    });

    testWidgets('a field cleared today is filled again offline, the others '
        'stay', (tester) async {
      final today = PlaceDetails(
        fetchedAt: now,
        openingHours: _hours,
        phone: '+39 055 294883',
      );
      await download(today);
      final trip = await tripWith(today);
      transport.goOffline();
      await openTrip(tester, trip.trip, cache: cache);
      await openDetails(tester, 'Uffizi');
      expect(button(), isNull);

      await write(tester, 'stopPhone', '+39 333 1234567');
      expect(button(), isNull);
      await write(tester, 'stopOpeningHours', '');
      expect(button(), 'placeDetailsFill');
      // Nothing on the screen is of OpenStreetMap any more.
      expect(date, findsNothing);
      await tapKey(tester, 'placeDetailsFill');

      expect(field(tester, 'stopOpeningHours'), _hours);
      expect(field(tester, 'stopPhone'), '+39 333 1234567');
      expectUpdatedOn(tester, now);
      expect(button(), isNull);
      expect(transport.requests, isEmpty);
    });

    testWidgets('each value that differs says it; the date goes when all do', (
      tester,
    ) async {
      final trip = await createTrip(at: [uffizi]);
      await openTrip(tester, trip.trip, cache: cache);
      await openDetails(tester, 'Uffizi');
      // From the service: its website has no scheme there.
      await tapKey(tester, 'placeDetailsRefresh');
      expect(field(tester, 'stopWebsite'), 'https://www.uffizi.it');
      expect(differs, findsNothing);
      expectUpdatedOn(tester, now);

      await write(tester, 'stopOpeningHours', 'Mo-Su 10:00-20:00');
      expect(find.byKey(const Key('hoursDiffer')), findsOneWidget);
      expect(differs, findsOneWidget);
      expect(date, findsOneWidget);

      // The same address written in another way is not another one.
      await write(tester, 'stopWebsite', 'www.uffizi.it');
      expect(differs, findsOneWidget);

      await write(tester, 'stopWebsite', 'www.example.org');
      await write(tester, 'stopPhone', '055 1234');
      expect(differs, findsNWidgets(3));
      expect(date, findsNothing);
    });

    testWidgets('a website that OpenStreetMap has without its scheme is not '
        'another one, and changes with the next download', (tester) async {
      transport.handler = osmServices(
        lookup: [
          {
            ...nominatimUffizi.single! as Map<String, Object?>,
            'extratags': {'website': ' www.uffizi.it ', 'phone': ' 055 1234 '},
          },
        ],
      );
      final first = await NominatimPlaceDetails(
        transport: transport,
        throttle: Throttle(Duration.zero),
        now: () => before.fetchedAt,
      ).details(uffizi.osmId!, language: 'en');
      await download(first);
      final trip = await tripWith(first);
      transport.handler = osmServices();
      await openTrip(tester, trip.trip, cache: cache);
      await openDetails(tester, 'Uffizi');
      expect(field(tester, 'stopWebsite'), 'https://www.uffizi.it');
      expect(field(tester, 'stopPhone'), '055 1234');
      expect(differs, findsNothing);

      transport.handler = osmServices(
        lookup: [
          {
            ...nominatimUffizi.single! as Map<String, Object?>,
            'extratags': {'website': 'uffizi.example.org'},
          },
        ],
      );
      await tapKey(tester, 'placeDetailsRefresh');

      expect(field(tester, 'stopWebsite'), 'https://uffizi.example.org');
      expect(field(tester, 'stopPhone'), isEmpty);
      expect(differs, findsNothing);
    });

    testWidgets('a stop from before, with values of nobody knows whom, has no '
        'date and no label until it is updated', (tester) async {
      await download(before);
      final trip = await createTrip(
        at: [uffizi.copyWith(openingHours: 'Mo-Fr 08:00-12:00')],
      );
      await openTrip(tester, trip.trip, cache: cache);
      await openDetails(tester, 'Uffizi');
      expect(date, findsNothing);
      expect(differs, findsNothing);
      expect(button(), 'placeDetailsSave');

      await tapKey(tester, 'placeDetailsSave');

      expect(field(tester, 'stopOpeningHours'), 'Mo-Fr 08:00-12:00');
      expect(find.byKey(const Key('hoursDiffer')), findsOneWidget);
      expect(field(tester, 'stopPhone'), before.phone);
      expectUpdatedOn(tester, before.fetchedAt);
    });

    testWidgets('a place that is not of OpenStreetMap has no date and no '
        'label', (tester) async {
      final trip = await createTrip(at: [_duomo.copyWith(phone: '055 1234')]);
      await openTrip(tester, trip.trip, cache: cache);
      await openDetails(tester, _duomo.name);

      expect(field(tester, 'stopPhone'), '055 1234');
      expect(date, findsNothing);
      expect(differs, findsNothing);
      expect(button(), isNull);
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
