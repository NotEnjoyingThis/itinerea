// SPDX-License-Identifier: GPL-3.0-or-later

// The destinations of a trip (F1.1), chosen with a search or only named: in
// the steps of a new trip and from the menu of a trip. The whole app on a
// database in memory; Nominatim and Photon are answered by a fake.

import 'dart:async';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:itinerea/core/database/data_database.dart';
import 'package:itinerea/core/database/entity_store.dart';
import 'package:itinerea/core/models/ids.dart';
import 'package:itinerea/core/models/place.dart';
import 'package:itinerea/core/models/trip.dart';
import 'package:itinerea/core/net/http_transport.dart';
import 'package:itinerea/core/providers/service_providers.dart';
import 'package:itinerea/features/day/stop_repository.dart';
import 'package:itinerea/features/trips/trip_destinations_screen.dart';
import 'package:itinerea/features/trips/trip_list.dart';
import 'package:itinerea/features/trips/trip_plan.dart';
import 'package:itinerea/features/trips/trip_repository.dart';
import 'package:itinerea/features/trips/trip_screen.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/fake_transport.dart';
import '../../support/osm_samples.dart';
import '../../support/test_app.dart';

const _tokyo = PlaceSnapshot(
  name: 'Tokyo',
  address: 'Giappone',
  coordinates: Coordinates(lat: 35.67, lon: 139.76),
  extentKm: 500,
);
const _aiko = PlaceSnapshot(name: 'Casa di Aiko');
const _osaka = PlaceSnapshot(
  name: 'Osaka',
  coordinates: Coordinates(lat: 34.69, lon: 135.5),
  extentKm: 14,
);

/// Each change to the destinations waits for the first of [disk] left.
class _SlowTrips extends TripRepository {
  _SlowTrips(super.store, this.disk);

  final List<Completer<void>> disk;

  @override
  Future<void> setDestinations(
    EntityId tripId,
    List<PlaceSnapshot> destinations,
  ) async {
    if (disk.isNotEmpty) await disk.removeAt(0).future;
    await super.setDestinations(tripId, destinations);
  }
}

void main() {
  late DataDatabase database;
  late FakeTransport transport;
  final notSaved = find.text('The change could not be saved. Try again.');

  setUp(() {
    database = DataDatabase(NativeDatabase.memory());
    transport = FakeTransport(osmServices());
  });
  tearDown(() => database.close());

  Future<TripRepository> repository() async =>
      TripRepository(await EntityStore.open(database));

  Future<List<PlaceSnapshot>> saved() async =>
      (await (await repository()).trips()).single.destinations;

  Future<List<String>> savedNames() async => [
    for (final place in await saved()) place.name,
  ];

  /// The names in the list on the screen, in order.
  List<String> shown(WidgetTester tester) => [
    for (
      var i = 0;
      find.byKey(Key('destination-$i')).evaluate().isNotEmpty;
      i++
    )
      (tester.widget<ListTile>(find.byKey(Key('destination-$i'))).title!
              as Text)
          .data!,
  ];

  Future<void> start(
    WidgetTester tester, {
    Locale locale = const Locale('en'),
    List<Override> overrides = const [],
  }) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await pumpItinerea(
      tester,
      database: database,
      transport: transport,
      systemLocale: locale,
      overrides: overrides,
    );
  }

  /// Step 2 of a new trip, ready to go on.
  Future<void> openNewTrip(WidgetTester tester) async {
    await start(tester);
    await tapKey(tester, 'createFirstTrip');
    await tapKey(tester, 'newTripNext');
    await tester.enterText(find.byKey(const Key('tripName')), 'Viaggio');
    await tester.tap(find.text('Number of days only'));
    await tester.pumpAndSettle();
  }

  /// "Next", then "Create". Never waits for a search: with one under way
  /// nothing would settle.
  Future<void> create(WidgetTester tester) async {
    await tester.ensureVisible(find.byKey(const Key('newTripNext')));
    await tester.tap(find.byKey(const Key('newTripNext')));
    await tester.pumpAndSettle();
    await tapKey(tester, 'newTripCreate');
    expect(find.byType(TripScreen), findsOneWidget);
  }

  /// The page of the destinations of a trip to [destinations], reached from
  /// the menu of the trip.
  Future<EntityId> openPage(
    WidgetTester tester,
    List<PlaceSnapshot> destinations, {
    Locale locale = const Locale('en'),
    List<Override> overrides = const [],
  }) async {
    final id = await (await repository()).createTrip(
      TripDraft(
        type: SegmentType.itinerary,
        name: 'Giappone',
        destinations: destinations,
        dayCount: 2,
        timezone: 'Asia/Tokyo',
        currency: 'JPY',
      ),
    );
    await start(tester, locale: locale, overrides: overrides);
    await tapKey(tester, 'trip-${id.value}');
    await tapKey(tester, 'tripMenu');
    await tapKey(tester, 'tripDestinations');
    expect(find.byType(TripDestinationsScreen), findsOneWidget);
    return id;
  }

  /// The same page, where the first changes stay under way until each of
  /// [disk] answers, in order.
  Future<void> openSlowPage(
    WidgetTester tester,
    List<PlaceSnapshot> destinations,
    List<Completer<void>> disk,
  ) => openPage(
    tester,
    destinations,
    overrides: [
      tripRepositoryProvider.overrideWith(
        (ref) async => _SlowTrips(await EntityStore.open(database), [...disk]),
      ),
    ],
  );

  Future<void> write(WidgetTester tester, String text) async {
    await tester.enterText(find.byKey(const Key('destinationName')), text);
    await tester.pump();
  }

  /// Searches [text] with the keyboard.
  Future<void> search(WidgetTester tester, String text) async {
    await write(tester, text);
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
  }

  /// Makes the next answer wait until the test gives it.
  Completer<TransportResponse> holdAnswer() {
    final answer = Completer<TransportResponse>();
    transport.handler = (_) => answer.future;
    return answer;
  }

  /// Lets the app go on during a search: with its progress on the screen
  /// nothing would settle.
  Future<void> pumpBusy(WidgetTester tester) async {
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> goBack(WidgetTester tester) async {
    await tester.pageBack();
    await tester.pumpAndSettle();
  }

  /// An error is on the screen: waits until it goes away by itself.
  Future<void> readError(WidgetTester tester) async {
    expect(notSaved, findsOneWidget);
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
    expect(notSaved, findsNothing);
  }

  void useScreenReader(WidgetTester tester) =>
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(accessibleNavigation: true);

  VoidCallback? onSearch(WidgetTester tester) => tester
      .widget<TextButton>(find.byKey(const Key('destinationSearch')))
      .onPressed;

  final noPlace = find.byKey(const Key('placeSuggestion-0'));

  group('in a new trip', () {
    testWidgets('a place is searched only when asked, then chosen', (
      tester,
    ) async {
      await openNewTrip(tester);
      expect(onSearch(tester), isNull, reason: 'nothing to search');

      for (final text in ['k', 'kyo', 'kyoto']) {
        await write(tester, text);
        await tester.pump(const Duration(seconds: 2));
      }
      expect(transport.requests, isEmpty, reason: 'never while typing');

      await tapKey(tester, 'destinationSearch');
      expect(transport.requests.single.path, '/search');
      expect(find.text('Prefettura di Kyoto, Giappone'), findsOneWidget);
      expect(find.text('© OpenStreetMap contributors'), findsOneWidget);
      await tapKey(tester, 'placeSuggestion-0');

      expect(shown(tester), ['Kyoto']);
      expect(noPlace, findsNothing);
      expect(find.text('kyoto'), findsNothing, reason: 'the field is empty');
      await create(tester);
      expect((await saved()).single.toJson(), {
        'name': 'Kyoto',
        'coordinates': {'lat': 35.0115754, 'lon': 135.7681441},
        'address': 'Prefettura di Kyoto, Giappone',
        'osmId': 'R357794',
        'extentKm': 34,
      });
    });

    testWidgets('during a search "Search" is off and Enter does nothing', (
      tester,
    ) async {
      await openNewTrip(tester);
      final answer = holdAnswer();
      await write(tester, 'kyoto');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pump();

      expect(onSearch(tester), isNull);
      expect(find.byKey(const Key('destinationSearching')), findsOneWidget);
      await tester.showKeyboard(find.byKey(const Key('destinationName')));
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pump(const Duration(seconds: 2));
      expect(transport.requests, hasLength(1));

      answer.complete(jsonAnswer([nominatimKyoto]));
      await tester.pumpAndSettle();
      expect(noPlace, findsOneWidget);
      expect(onSearch(tester), isNotNull);

      // The same search again comes from the cache.
      await tapKey(tester, 'destinationSearch');
      expect(noPlace, findsOneWidget);
      expect(transport.requests, hasLength(1));
    });

    for (final (what, message, handler) in [
      (
        'offline',
        'No connection: places cannot be searched.',
        FakeTransport.offline().handler,
      ),
      (
        'with a busy service',
        'The search service is busy. Try again in a moment.',
        (Uri _) => jsonAnswer(null, status: 429),
      ),
      (
        'with nothing found',
        'No places found.',
        osmServices(destinations: const <Object?>[]),
      ),
    ]) {
      testWidgets('$what the text is used as it is', (tester) async {
        await openNewTrip(tester);
        transport.handler = handler;
        await search(tester, 'Casa di Aiko');
        expect(find.text(message), findsOneWidget);

        await tapKey(tester, 'destinationAddName');
        expect(shown(tester), ['Casa di Aiko']);
        expect(find.text(message), findsNothing);
        // And what is left in the field too.
        await search(tester, 'Nara');
        await create(tester);

        expect(
          [for (final place in await saved()) place.toJson()],
          [
            {'name': 'Casa di Aiko'},
            {'name': 'Nara'},
          ],
        );
      });
    }

    testWidgets('"Next" does not wait for a search under way', (tester) async {
      await openNewTrip(tester);
      final answer = holdAnswer();
      await write(tester, 'kyoto');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pump();

      await create(tester);
      answer.complete(jsonAnswer([nominatimKyoto]));
      await tester.pumpAndSettle();

      expect((await saved()).single.toJson(), {'name': 'kyoto'});
      expect(tester.takeException(), isNull);
    });

    testWidgets('a text with a comma is one destination', (tester) async {
      transport.handler = osmServices(destinations: [nominatimParisTexas]);
      await openNewTrip(tester);
      expect(
        find.text('One at a time. Optional: just the name is fine too.'),
        findsOneWidget,
      );
      await search(tester, 'Paris, Texas');
      expect(transport.requests.single.queryParameters['q'], 'Paris, Texas');

      await tapKey(tester, 'destinationAddName');
      expect(shown(tester), ['Paris, Texas']);
      await write(tester, 'Rome, Georgia');
      await create(tester);

      expect(await savedNames(), ['Paris, Texas', 'Rome, Georgia']);
    });

    testWidgets('"Back" and "Next" keep the list and the text', (tester) async {
      await openNewTrip(tester);
      await write(tester, 'Nara');
      await tapKey(tester, 'destinationAddName');
      await write(tester, 'Osaka');

      await tapKey(tester, 'newTripBack');
      await tapKey(tester, 'newTripNext');
      expect(shown(tester), ['Nara']);
      expect(find.text('Osaka'), findsOneWidget);

      await tapKey(tester, 'newTripNext');
      await tapKey(tester, 'newTripBack');
      expect(shown(tester), ['Nara', 'Osaka']);
    });

    testWidgets('"Restore" leaves "Next" free', (tester) async {
      await openNewTrip(tester);
      await write(tester, 'Nara');
      await tapKey(tester, 'destinationAddName');
      await tapKey(tester, 'destinationRemove-0');
      expect(find.text('"Nara" removed'), findsOneWidget);

      expect(
        tester.getRect(find.byType(SnackBar)).bottom,
        lessThanOrEqualTo(
          tester.getRect(find.byKey(const Key('newTripNext'))).top,
        ),
      );
      await tester.tap(find.text('Restore'));
      await tester.pumpAndSettle();
      expect(shown(tester), ['Nara']);
    });

    testWidgets('"Restore" works also after "Next"', (tester) async {
      await openNewTrip(tester);
      await write(tester, 'Nara');
      await tapKey(tester, 'destinationAddName');
      await tapKey(tester, 'destinationRemove-0');
      await write(tester, 'Kyoto');
      await tapKey(tester, 'newTripNext');

      await tester.tap(find.text('Restore'));
      await tester.pumpAndSettle();
      await tapKey(tester, 'newTripCreate');

      expect(await savedNames(), ['Nara', 'Kyoto']);
    });

    testWidgets('closed, it takes "Restore" away, with a screen reader too', (
      tester,
    ) async {
      useScreenReader(tester);
      await openNewTrip(tester);
      await write(tester, 'Nara');
      await tapKey(tester, 'destinationAddName');
      await tapKey(tester, 'destinationRemove-0');
      expect(find.text('Restore'), findsOneWidget);

      await goBack(tester);

      expect(find.byKey(const Key('createFirstTrip')), findsOneWidget);
      expect(find.byType(SnackBar), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('spaces around a name go away, and alone are no name', (
      tester,
    ) async {
      await openNewTrip(tester);
      await write(tester, '  Siena ');
      await tapKey(tester, 'destinationAddName');
      await write(tester, '   ');
      expect(onSearch(tester), isNull);
      await create(tester);

      expect(await savedNames(), ['Siena']);
    });
  });

  group('from the menu of a trip', () {
    testWidgets('a place is added and saved at once', (tester) async {
      await openPage(tester, const [_tokyo]);

      await search(tester, 'kyoto');
      // The keyboard went away.
      expect(
        tester
            .state<EditableTextState>(find.byType(EditableText))
            .widget
            .focusNode
            .hasFocus,
        isFalse,
      );
      await tapKey(tester, 'placeSuggestion-0');

      expect(shown(tester), ['Tokyo', 'Kyoto']);
      expect(await savedNames(), ['Tokyo', 'Kyoto']);
      expect((await saved()).last.extentKm, 34);
      // The home shows it too.
      await goBack(tester);
      await goBack(tester);
      expect(find.textContaining('Tokyo, Kyoto'), findsOneWidget);
    });

    testWidgets('a place whose hours are on this device takes none of them', (
      tester,
    ) async {
      await openPage(tester, const [_tokyo]);
      final container = ProviderScope.containerOf(
        tester.element(find.byType(TripDestinationsScreen)),
      );
      final lookup = await container.read(placeDetailsLookupProvider.future);
      await lookup.load('R357794', language: 'en');
      expect((await lookup.cached('R357794'))!.phone, isNotNull);

      await search(tester, 'kyoto');
      await tapKey(tester, 'placeSuggestion-0');

      final kyoto = (await saved()).last;
      expect(kyoto.osmId, 'R357794');
      expect(kyoto.details, isNull);
      expect(kyoto.phone, isNull);
    });

    testWidgets('one removed comes back where it was', (tester) async {
      await openPage(tester, const [_tokyo, _aiko, _osaka]);

      await tapKey(tester, 'destinationRemove-1');
      expect(shown(tester), ['Tokyo', 'Osaka']);
      expect(await savedNames(), ['Tokyo', 'Osaka']);
      // What is done in the meantime stays.
      await write(tester, 'Nara');
      await tapKey(tester, 'destinationAddName');
      await tester.tap(find.text('Restore'));
      await tester.pumpAndSettle();

      expect(shown(tester), ['Tokyo', 'Casa di Aiko', 'Osaka', 'Nara']);
      expect(await savedNames(), ['Tokyo', 'Casa di Aiko', 'Osaka', 'Nara']);
    });

    testWidgets('"Restore" works also once the page is closed', (tester) async {
      await openPage(tester, const [_tokyo, _osaka]);
      await tapKey(tester, 'destinationRemove-0');

      await goBack(tester);
      expect(find.byType(TripDestinationsScreen), findsNothing);
      await tester.tap(find.text('Restore'));
      await tester.pumpAndSettle();

      expect(await savedNames(), ['Tokyo', 'Osaka']);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a trip may be left without any', (tester) async {
      await openPage(tester, const [_tokyo]);
      await tapKey(tester, 'destinationRemove-0');
      expect(await saved(), isEmpty);

      await goBack(tester);
      await tapKey(tester, 'addFirstStop');
      await tester.enterText(find.byKey(const Key('newStopName')), 'Museo');
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();

      final query = transport.requests.single.queryParameters;
      expect(query.keys, isNot(contains('lat')));
      expect(noPlace, findsOneWidget);
    });

    testWidgets('the order changes by dragging, or with a screen reader', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await openPage(tester, const [_tokyo, _aiko, _osaka]);

      await tester.timedDrag(
        find.byKey(const Key('destinationDrag-0')),
        const Offset(0, 400),
        const Duration(milliseconds: 300),
      );
      await tester.pumpAndSettle();
      expect(await savedNames(), ['Casa di Aiko', 'Osaka', 'Tokyo']);
      expect(shown(tester), ['Casa di Aiko', 'Osaka', 'Tokyo']);

      final node = tester.getSemantics(find.text('Tokyo'));
      final moves = [
        for (final id
            in node.getSemanticsData().customSemanticsActionIds ??
                const <int>[])
          CustomSemanticsAction.getAction(id)!.label,
      ];
      expect(moves, contains('Move up'));
      tester.semantics.customAction(
        find.semantics.byLabel(RegExp('^Tokyo')),
        const CustomSemanticsAction(label: 'Move up'),
      );
      await tester.pumpAndSettle();
      expect(await savedNames(), ['Casa di Aiko', 'Tokyo', 'Osaka']);
      semantics.dispose();
    });

    testWidgets('"Restore" goes away by itself, not with a screen reader', (
      tester,
    ) async {
      await openPage(tester, const [_tokyo, _osaka]);
      await tapKey(tester, 'destinationRemove-0');
      await tester.pump(const Duration(seconds: 9));
      expect(find.text('Restore'), findsOneWidget);
      await tester.pump(const Duration(seconds: 2));
      await tester.pumpAndSettle();
      expect(find.text('Restore'), findsNothing);

      useScreenReader(tester);
      await tester.pumpAndSettle();
      await tapKey(tester, 'destinationRemove-0');
      await tester.pump(const Duration(minutes: 1));
      await tester.pumpAndSettle();
      expect(find.text('Restore'), findsOneWidget);
    });

    testWidgets('a screen reader hears how many places were found', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await openPage(tester, const []);
      await search(tester, 'kyoto');

      expect(
        tester.getSemantics(find.byKey(const Key('placeSearchAttribution'))),
        isSemantics(
          label: '1 place found\n© OpenStreetMap contributors',
          isLiveRegion: true,
        ),
      );
      semantics.dispose();
    });

    testWidgets('a single one has no handle', (tester) async {
      await openPage(tester, const [_tokyo]);
      expect(find.byKey(const Key('destinationDrag-0')), findsNothing);
    });

    testWidgets('a change that cannot be saved is undone, and says so', (
      tester,
    ) async {
      await openPage(tester, const [_tokyo, _osaka]);
      await breakDisk(database);

      await tapKey(tester, 'destinationRemove-0');

      expect(shown(tester), ['Tokyo', 'Osaka']);
      expect(notSaved, findsOneWidget);
      expect(find.text('"Tokyo" removed'), findsNothing);
    });

    group('one that cannot be saved can be added again:', () {
      String written(WidgetTester tester) => tester
          .widget<TextField>(find.byKey(const Key('destinationName')))
          .controller!
          .text;

      testWidgets('a name stays in the field', (tester) async {
        await openPage(tester, const [_tokyo]);
        await write(tester, 'Nara');
        await breakDisk(database);

        await tapKey(tester, 'destinationAddName');

        expect(notSaved, findsOneWidget);
        expect(shown(tester), ['Tokyo']);
        expect(written(tester), 'Nara');
        await repairDisk(database);
        await tapKey(tester, 'destinationAddName');
        expect(written(tester), isEmpty);
        expect(await savedNames(), ['Tokyo', 'Nara']);
      });

      testWidgets('a place stays among those found', (tester) async {
        await openPage(tester, const [_tokyo]);
        await search(tester, 'Kyoto');
        await breakDisk(database);

        await tapKey(tester, 'placeSuggestion-0');

        expect(notSaved, findsOneWidget);
        expect(written(tester), 'Kyoto');
        await repairDisk(database);
        await tapKey(tester, 'placeSuggestion-0');
        expect(await savedNames(), ['Tokyo', 'Kyoto']);
        expect(noPlace, findsNothing);
        expect(transport.requests, hasLength(1));
      });

      testWidgets('the place of a name stays under it', (tester) async {
        await openPage(tester, const [_aiko, _tokyo]);
        await tapKey(tester, 'destinationFind-0');
        await breakDisk(database);

        await tapKey(tester, 'placeSuggestion-0');

        expect(notSaved, findsOneWidget);
        expect(shown(tester), ['Casa di Aiko', 'Tokyo']);
        await repairDisk(database);
        await tapKey(tester, 'placeSuggestion-0');
        expect(await savedNames(), ['Kyoto', 'Tokyo']);
        expect(transport.requests, hasLength(1));
      });

      testWidgets('but not over what is written meanwhile', (tester) async {
        final disk = Completer<void>();
        await openSlowPage(tester, const [_tokyo], [disk]);
        await write(tester, 'Nara');
        await tapKey(tester, 'destinationAddName');
        await write(tester, 'Osaka');

        disk.completeError(const FileSystemException('disk full'));
        await tester.pumpAndSettle();

        expect(notSaved, findsOneWidget);
        expect(written(tester), 'Osaka');
      });

      testWidgets('but not over the places found meanwhile for a name', (
        tester,
      ) async {
        final disk = Completer<void>();
        await openSlowPage(tester, const [_aiko], [disk]);
        await search(tester, 'Kyoto');
        await tapKey(tester, 'placeSuggestion-0');
        await tapKey(tester, 'destinationFind-0');

        disk.completeError(const FileSystemException('disk full'));
        await tester.pumpAndSettle();

        expect(notSaved, findsOneWidget);
        expect(written(tester), isEmpty);
        await tapKey(tester, 'placeSuggestion-0');
        expect(await savedNames(), ['Kyoto']);
      });

      testWidgets('nor the place of a name over those of another search', (
        tester,
      ) async {
        final disk = Completer<void>();
        await openSlowPage(tester, const [_aiko], [disk]);
        await tapKey(tester, 'destinationFind-0');
        await tapKey(tester, 'placeSuggestion-0');
        await search(tester, 'Kyoto');

        disk.completeError(const FileSystemException('disk full'));
        await tester.pumpAndSettle();

        expect(notSaved, findsOneWidget);
        await tapKey(tester, 'placeSuggestion-0');
        expect(await savedNames(), ['Casa di Aiko', 'Kyoto']);
      });
    });

    testWidgets('"removed" is said only once it is saved', (tester) async {
      final disk = Completer<void>();
      await openSlowPage(tester, const [_tokyo, _osaka], [disk]);
      await tapKey(tester, 'destinationRemove-0');
      expect(shown(tester), ['Osaka']);
      expect(find.byType(SnackBar), findsNothing);

      disk.complete();
      await tester.pumpAndSettle();
      expect(find.text('"Tokyo" removed'), findsOneWidget);
      expect(await savedNames(), ['Osaka']);
    });

    testWidgets('a change that cannot be saved takes "Restore" away from no '
        'other', (tester) async {
      final disk = [Completer<void>(), Completer<void>()];
      await openSlowPage(tester, const [_tokyo, _aiko, _osaka], disk);
      await tapKey(tester, 'destinationRemove-2');
      await tapKey(tester, 'destinationRemove-0');
      expect(shown(tester), ['Casa di Aiko']);

      disk.first.completeError(const FileSystemException('disk full'));
      await tester.pumpAndSettle();
      expect(shown(tester), ['Casa di Aiko', 'Osaka']);
      // The error stays its time, then comes what was saved after it.
      await tester.pump(const Duration(seconds: 3));
      disk.last.complete();
      await tester.pumpAndSettle();
      expect(notSaved, findsOneWidget);
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(notSaved, findsNothing);
      expect(find.text('"Tokyo" removed'), findsOneWidget);

      // One that fails while "Restore" is there.
      await breakDisk(database);
      await tapKey(tester, 'destinationRemove-0');
      await repairDisk(database);
      await readError(tester);
      await tester.tap(find.text('Restore'));
      await tester.pumpAndSettle();

      expect(shown(tester), ['Tokyo', 'Casa di Aiko', 'Osaka']);
      expect(await savedNames(), ['Tokyo', 'Casa di Aiko', 'Osaka']);
    });

    testWidgets('an error shows at once also if "Restore" waits for another', (
      tester,
    ) async {
      final disk = Completer<void>();
      await openSlowPage(tester, const [_tokyo, _aiko, _osaka], [disk]);
      await tapKey(tester, 'destinationRemove-2');
      await tapKey(tester, 'destinationRemove-0');
      disk.completeError(const FileSystemException('disk full'));
      await tester.pumpAndSettle();
      expect(notSaved, findsOneWidget);

      await breakDisk(database);
      await tapKey(tester, 'destinationRemove-1');
      expect(shown(tester), ['Casa di Aiko', 'Osaka']);
      await readError(tester);
      expect(find.text('"Tokyo" removed'), findsOneWidget);
    });

    for (final (who, screenReader) in [
      ('', false),
      (', with a screen reader', true),
    ]) {
      testWidgets('a second error shows at once$who', (tester) async {
        if (screenReader) useScreenReader(tester);
        await openPage(tester, const [_tokyo, _aiko, _osaka]);
        await tapKey(tester, 'destinationRemove-0');
        await breakDisk(database);
        await tapKey(tester, 'destinationRemove-1');
        expect(notSaved, findsOneWidget);

        await tester.pump(const Duration(seconds: 1));
        await tapKey(tester, 'destinationRemove-1');
        expect(shown(tester), ['Casa di Aiko', 'Osaka']);
        await readError(tester);
        expect(find.text('"Tokyo" removed'), findsOneWidget);
      });

      testWidgets('what is saved after an error is the first to undo$who', (
        tester,
      ) async {
        if (screenReader) useScreenReader(tester);
        await openPage(tester, const [_tokyo, _aiko, _osaka]);
        await tapKey(tester, 'destinationRemove-0');
        await breakDisk(database);
        await tapKey(tester, 'destinationRemove-1');
        expect(notSaved, findsOneWidget);

        // Tried again while the error is still there.
        await repairDisk(database);
        await tapKey(tester, 'destinationRemove-1');
        expect(notSaved, findsNothing);
        expect(find.text('"Osaka" removed'), findsOneWidget);
        await tester.tap(find.text('Restore'));
        await tester.pumpAndSettle();
        expect(await savedNames(), ['Casa di Aiko', 'Osaka']);
        expect(find.byType(SnackBar), findsNothing);
      });
    }

    for (final (how, screenReader, closed, wait) in [
      ('at once', false, false, Duration.zero),
      ('late', false, false, const Duration(seconds: 1)),
      ('with a screen reader', true, false, Duration.zero),
      ('once the page is closed', false, true, Duration.zero),
    ]) {
      testWidgets('"Restore" that fails $how is offered again', (tester) async {
        if (screenReader) useScreenReader(tester);
        final disk = Completer<void>();
        await openSlowPage(
          tester,
          const [_tokyo, _osaka],
          [Completer()..complete(), disk],
        );
        await tapKey(tester, 'destinationRemove-0');
        if (closed) await goBack(tester);

        await tester.tap(find.text('Restore'));
        await tester.pump();
        await tester.pump(wait);
        disk.completeError(const FileSystemException('disk full'));
        await tester.pumpAndSettle();
        await readError(tester);
        expect(await savedNames(), ['Osaka']);

        await tester.tap(find.text('Restore'));
        await tester.pumpAndSettle();
        expect(await savedNames(), ['Tokyo', 'Osaka']);
        expect(find.byType(SnackBar), findsNothing);
      });
    }

    testWidgets('"Restore" already used does not come back after an error', (
      tester,
    ) async {
      await openPage(tester, const [_tokyo, _osaka]);
      await tapKey(tester, 'destinationRemove-0');
      await tester.tap(find.text('Restore'));
      await tester.pump();
      expect(shown(tester), ['Tokyo', 'Osaka']);

      // Its message is still on its way out.
      await breakDisk(database);
      await tester.tap(find.byKey(const Key('destinationRemove-1')));
      await tester.pumpAndSettle();
      await readError(tester);
      expect(shown(tester), ['Tokyo', 'Osaka']);
      expect(find.byType(SnackBar), findsNothing);
    });

    for (final (what, then, names) in [
      (
        'moved',
        (WidgetTester tester) async {
          await tapKey(tester, 'destinationFind-0');
          await tapKey(tester, 'placeSuggestion-0');
          await tester.timedDrag(
            find.byKey(const Key('destinationDrag-0')),
            const Offset(0, 400),
            const Duration(milliseconds: 300),
          );
          await tester.pumpAndSettle();
          expect(shown(tester), ['Tokyo', 'Kyoto']);
        },
        ['Casa di Aiko', 'Tokyo'],
      ),
      (
        'given a place',
        (WidgetTester tester) async {
          await write(tester, 'Nara');
          await tapKey(tester, 'destinationAddName');
          await tapKey(tester, 'destinationFind-2');
          await tapKey(tester, 'placeSuggestion-0');
          expect(shown(tester), ['Casa di Aiko', 'Tokyo', 'Kyoto']);
        },
        ['Casa di Aiko', 'Tokyo'],
      ),
    ]) {
      testWidgets('one that could not be saved, then $what, does not come '
          'back', (tester) async {
        final disk = Completer<void>();
        await openSlowPage(tester, const [_aiko, _tokyo], [disk]);
        await then(tester);

        disk.completeError(const FileSystemException('disk full'));
        await tester.pumpAndSettle();
        await readError(tester);

        expect(shown(tester), names);
        expect(await savedNames(), names);
        expect(find.byType(SnackBar), findsNothing, reason: 'nothing made');
      });
    }
  });

  group('a town and its province with the same name', () {
    /// The lines under the names of the places found, in order.
    List<String?> under(WidgetTester tester) => [
      for (
        var i = 0;
        find.byKey(Key('placeSuggestion-$i')).evaluate().isNotEmpty;
        i++
      )
        (tester.widget<ListTile>(find.byKey(Key('placeSuggestion-$i'))).subtitle
                as Text?)
            ?.data,
    ];

    testWidgets('the town is first, the province says what it is', (
      tester,
    ) async {
      transport.handler = osmServices(destinations: nominatimAreas['Lucca']);
      await openNewTrip(tester);
      await search(tester, 'Lucca');

      expect(under(tester), [
        'Toscana, Italia',
        'Province or county\nToscana, Italia',
        startsWith('Indre-et-Loire, '),
      ]);
      await tapKey(tester, 'placeSuggestion-0');
      await create(tester);

      expect((await saved()).single.toJson(), {
        'name': 'Lucca',
        'coordinates': {'lat': 43.8428381, 'lon': 10.502876},
        'address': 'Toscana, Italia',
        'osmId': 'R42659',
        'extentKm': 13,
      });
    });

    testWidgets('each kind of wide area has its word, never saved', (
      tester,
    ) async {
      final [_, island] = nominatimAreas['Sardegna']!;
      transport.handler = osmServices(
        destinations: [
          nominatimAreas['Siena']!.first,
          nominatimAreas['Toscana']!.single,
          island,
          nominatimFrancia,
        ],
      );
      await openPage(tester, const [], locale: const Locale('it'));
      await search(tester, 'zone');

      expect(under(tester), [
        'Provincia o contea\nToscana, Italia',
        'Regione o stato\nItalia',
        'Isola\nItalia',
        'Nazione',
      ]);
      await tapKey(tester, 'placeSuggestion-3');
      expect((await saved()).single.toJson().keys, [
        'name',
        'coordinates',
        'extentKm',
        'osmId',
      ]);
    });
  });

  group('a region', () {
    testWidgets('is the area where stops are searched, never a stop', (
      tester,
    ) async {
      transport.handler = osmServices(destinations: [nominatimSardegna]);
      await openNewTrip(tester);
      await search(tester, 'Sardegna');
      await tapKey(tester, 'placeSuggestion-0');
      await create(tester);

      final trips = await repository();
      final trip = (await trips.trips()).single;
      final day = (await trips.days(trip.id)).first;
      final stops = StopRepository(await EntityStore.open(database));
      expect(await stops.stopsOfDay(day.id), isEmpty);

      transport.requests.clear();
      await tapKey(tester, 'addFirstStop');
      await tester.enterText(find.byKey(const Key('newStopName')), 'Museo');
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();
      final query = transport.requests.single.queryParameters;
      expect((query['lat'], query['lon']), ('40.09', '9.03'));
      expect(query['zoom'], '8');

      await tapKey(tester, 'placeSuggestion-0');
      // Its details wait for their turn after the search of the region.
      await tester.pump(const Duration(milliseconds: 1100));
      await tester.pumpAndSettle();
      final stop = (await stops.stopsOfDay(day.id)).single;
      expect(stop.place!.coordinates!.lat, 43.7683129);
      expect(stop.place!.toJson().keys, isNot(contains('extentKm')));
    });
  });

  group('a destination of only text', () {
    testWidgets('gets a place with "Find the place", where it is', (
      tester,
    ) async {
      await openPage(tester, const [
        _tokyo,
        PlaceSnapshot(name: 'kyoto'),
        _osaka,
      ]);
      expect(find.text('Just the name, without a position'), findsOneWidget);
      expect(find.byKey(const Key('destinationFind-0')), findsNothing);

      await tapKey(tester, 'destinationFind-1'); // 1
      expect(transport.requests.single.queryParameters['q'], 'kyoto');
      expect(find.text('© OpenStreetMap contributors'), findsOneWidget);
      await tapKey(tester, 'placeSuggestion-0'); // 2

      expect(shown(tester), ['Tokyo', 'Kyoto', 'Osaka']);
      expect((await saved())[1].osmId, 'R357794');
      expect(noPlace, findsNothing);

      expect(find.text('"kyoto" now has a position'), findsOneWidget);
      await tester.tap(find.text('Restore'));
      await tester.pumpAndSettle();
      expect(shown(tester), ['Tokyo', 'kyoto', 'Osaka']);
      expect((await saved())[1].toJson(), {'name': 'kyoto'});
      expect(transport.requests, hasLength(1));
    });

    testWidgets('comes back with "Restore" where its place is by then', (
      tester,
    ) async {
      await openPage(tester, const [
        PlaceSnapshot(name: 'kyoto'),
        _tokyo,
        _osaka,
      ]);
      await tapKey(tester, 'destinationFind-0');
      await tapKey(tester, 'placeSuggestion-0');
      await tester.timedDrag(
        find.byKey(const Key('destinationDrag-0')),
        const Offset(0, 400),
        const Duration(milliseconds: 300),
      );
      await tester.pumpAndSettle();
      expect(shown(tester), ['Tokyo', 'Osaka', 'Kyoto']);

      await tester.tap(find.text('Restore'));
      await tester.pumpAndSettle();
      expect(await savedNames(), ['Tokyo', 'Osaka', 'kyoto']);
    });

    testWidgets('of a trip made before this change stays as it was', (
      tester,
    ) async {
      // "Firenze, Siena" made two destinations.
      final id = await openPage(tester, const [
        PlaceSnapshot(name: 'Firenze'),
        PlaceSnapshot(name: 'Siena'),
      ]);
      expect(shown(tester), ['Firenze', 'Siena']);
      expect(transport.requests, isEmpty, reason: 'nothing starts by itself');

      transport.handler = osmServices(destinations: [nominatimFirenze('en')]);
      await tapKey(tester, 'destinationFind-0');
      await tapKey(tester, 'placeSuggestion-0');
      expect(shown(tester), ['Florence', 'Siena']);

      await goBack(tester);
      transport.requests.clear();
      await tapKey(tester, 'addFirstStop');
      await tester.enterText(find.byKey(const Key('newStopName')), 'Uffizi');
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();
      final query = transport.requests.single.queryParameters;
      expect((query['lat'], query['lon']), ('43.77', '11.26'));
      expect(query.keys, isNot(contains('zoom')), reason: 'a city');
      expect((await (await repository()).trip(id))!.name, 'Giappone');
    });
  });

  group('an answer that comes too late shows and changes nothing', () {
    // Starts a search, does something, and only then lets the answer come.
    Future<void> answeredLate(
      WidgetTester tester, {
      required Future<void> Function() begin,
      required Future<void> Function() meanwhile,
    }) async {
      final answer = holdAnswer();
      await begin();
      await tester.pump();
      expect(find.byKey(const Key('destinationSearching')), findsOneWidget);
      await meanwhile();
      final before = await savedNames();

      answer.complete(jsonAnswer([nominatimKyoto]));
      await tester.pumpAndSettle();

      expect(transport.requests, hasLength(1));
      expect(noPlace, findsNothing);
      expect(find.byKey(const Key('destinationSearching')), findsNothing);
      expect(await savedNames(), before);
      expect(tester.takeException(), isNull);
    }

    Future<void> enter(WidgetTester tester) async {
      await write(tester, 'kyoto');
      await tester.testTextInput.receiveAction(TextInputAction.search);
    }

    testWidgets('the text changed', (tester) async {
      await openPage(tester, const [_tokyo]);
      await answeredLate(
        tester,
        begin: () => enter(tester),
        meanwhile: () async {
          await write(tester, 'kyoto 2');
          expect(onSearch(tester), isNull, reason: 'one search at a time');
          await tester.testTextInput.receiveAction(TextInputAction.search);
          await tester.pump(const Duration(seconds: 2));
        },
      );
      expect(onSearch(tester), isNotNull);
    });

    testWidgets('it was added as only a name', (tester) async {
      await openPage(tester, const [_tokyo]);
      await answeredLate(
        tester,
        begin: () => enter(tester),
        meanwhile: () async {
          await tester.tap(find.byKey(const Key('destinationAddName')));
          await pumpBusy(tester);
          expect(shown(tester), ['Tokyo', 'kyoto']);
        },
      );
    });

    testWidgets('the page was closed', (tester) async {
      await openPage(tester, const [_tokyo]);
      await answeredLate(
        tester,
        begin: () => enter(tester),
        meanwhile: () => goBack(tester),
      );
      // The answer is in the cache: the same search needs no request.
      await tapKey(tester, 'tripMenu');
      await tapKey(tester, 'tripDestinations');
      await search(tester, 'kyoto');
      expect(noPlace, findsOneWidget);
      expect(transport.requests, hasLength(1));
    });

    testWidgets('its row was removed', (tester) async {
      await openPage(tester, const [_tokyo, _aiko]);
      await answeredLate(
        tester,
        begin: () => tester.tap(find.byKey(const Key('destinationFind-1'))),
        meanwhile: () async {
          await tester.tap(find.byKey(const Key('destinationRemove-1')));
          await pumpBusy(tester);
          expect(shown(tester), ['Tokyo']);
        },
      );
      // Nor under the row, once it is back.
      await tester.tap(find.text('Restore'));
      await tester.pumpAndSettle();
      expect(shown(tester), ['Tokyo', 'Casa di Aiko']);
      expect(noPlace, findsNothing);
    });

    testWidgets('its row was moved', (tester) async {
      await openPage(tester, const [_aiko, _tokyo]);
      await answeredLate(
        tester,
        begin: () => tester.tap(find.byKey(const Key('destinationFind-0'))),
        meanwhile: () async {
          await tester.timedDrag(
            find.byKey(const Key('destinationDrag-0')),
            const Offset(0, 300),
            const Duration(milliseconds: 300),
          );
          await pumpBusy(tester);
          expect(shown(tester), ['Tokyo', 'Casa di Aiko']);
        },
      );
    });
  });

  testWidgets('while a row is searched no other search starts', (tester) async {
    await openPage(tester, const [_aiko, PlaceSnapshot(name: 'Nara')]);
    await write(tester, 'kyoto');
    final answer = holdAnswer();
    await tester.ensureVisible(find.byKey(const Key('destinationFind-0')));
    await tester.tap(find.byKey(const Key('destinationFind-0')));
    await tester.pump();

    VoidCallback? onFind(int index) => tester
        .widget<TextButton>(find.byKey(Key('destinationFind-$index')))
        .onPressed;
    expect(onSearch(tester), isNull);
    expect([onFind(0), onFind(1)], [null, null]);
    await tester.showKeyboard(find.byKey(const Key('destinationName')));
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pump(const Duration(seconds: 2));

    answer.complete(jsonAnswer([nominatimKyoto]));
    await tester.pumpAndSettle();
    expect(onSearch(tester), isNotNull);
    expect([onFind(0), onFind(1)], [isNotNull, isNotNull]);
    // Nor was one waiting for its turn (PRD 5.6).
    await tester.pump(const Duration(seconds: 2));
    expect(transport.requests, hasLength(1));
  });

  group('the search of a row goes on', () {
    for (final (what, meanwhile, names) in [
      (
        'while another is added',
        (WidgetTester tester) async {
          await write(tester, 'Nara');
          await tester.tap(find.byKey(const Key('destinationAddName')));
        },
        ['Kyoto', 'Tokyo', 'Osaka', 'Nara'],
      ),
      (
        'while another is moved',
        (WidgetTester tester) => tester.timedDrag(
          find.byKey(const Key('destinationDrag-1')),
          const Offset(0, 300),
          const Duration(milliseconds: 300),
        ),
        ['Kyoto', 'Osaka', 'Tokyo'],
      ),
    ]) {
      testWidgets(what, (tester) async {
        await openPage(tester, const [_aiko, _tokyo, _osaka]);
        final answer = holdAnswer();
        await tester.tap(find.byKey(const Key('destinationFind-0')));
        await tester.pump();

        await meanwhile(tester);
        await pumpBusy(tester);
        answer.complete(jsonAnswer([nominatimKyoto]));
        await tester.pumpAndSettle();
        await tapKey(tester, 'placeSuggestion-0');

        expect(shown(tester), names);
        expect(await savedNames(), names);
      });
    }
  });

  testWidgets('in Italian the page speaks Italian and asks Italian names', (
    tester,
  ) async {
    await openPage(tester, const [_aiko], locale: const Locale('it'));
    expect(find.text('Destinazioni'), findsOneWidget);
    expect(find.text('Solo il nome, senza posizione'), findsOneWidget);
    expect(find.text('Cerca il luogo'), findsOneWidget);

    await search(tester, 'kyoto');

    expect(transport.requests.single.queryParameters['accept-language'], 'it');
  });

  testWidgets('after a search without a cursor the keys stay in the page', (
    tester,
  ) async {
    await openPage(tester, [_aiko]);
    final page = FocusScope.of(
      tester.element(find.byKey(const Key('destinationName'))),
    );
    // As after a click: no field has the cursor.
    page.focusedChild?.unfocus();
    await tester.pumpAndSettle();
    await tapKey(tester, 'destinationFind-0');
    expect(page.hasFocus, isTrue);

    for (final key in [
      LogicalKeyboardKey.arrowRight,
      LogicalKeyboardKey.arrowDown,
      LogicalKeyboardKey.arrowLeft,
      LogicalKeyboardKey.arrowUp,
    ]) {
      await tester.sendKeyEvent(key);
      await tester.pumpAndSettle();
      expect(page.hasFocus, isTrue, reason: '$key');
    }
  });
}
