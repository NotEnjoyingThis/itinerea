// SPDX-License-Identifier: GPL-3.0-or-later

// Acceptance tests for F1.7 (PRD 6): the whole app on a database in memory.
// The base map is a plain background: never the network.

import 'package:drift/native.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:itinerea/core/database/data_database.dart';
import 'package:itinerea/core/database/entity_store.dart';
import 'package:itinerea/core/models/ids.dart';
import 'package:itinerea/core/models/place.dart';
import 'package:itinerea/core/models/trip.dart';
import 'package:itinerea/core/providers/map_places.dart';
import 'package:itinerea/features/day/day_view.dart';
import 'package:itinerea/features/day/stop_repository.dart';
import 'package:itinerea/features/map/trip_map.dart';
import 'package:itinerea/features/trips/trip_plan.dart';
import 'package:itinerea/features/trips/trip_repository.dart';
import 'package:material_ui/material_ui.dart';

import '../support/fake_places.dart';
import '../support/test_app.dart';

void main() {
  late DataDatabase database;
  late EntityId trip;

  setUp(() async {
    database = DataDatabase(NativeDatabase.memory());
    final store = await EntityStore.open(database);
    final trips = TripRepository(store);
    trip = await trips.createTrip(
      const TripDraft(
        type: SegmentType.itinerary,
        name: 'Toscana',
        dayCount: 2,
        timezone: 'Europe/Rome',
        currency: 'EUR',
      ),
    );
    final day = (await trips.days(trip)).first.id;
    await StopRepository(store).addStop(
      tripId: trip,
      dayId: day,
      name: 'Duomo',
      place: const PlaceSnapshot(
        name: 'Duomo',
        coordinates: Coordinates(lat: 43.77311, lon: 11.25598),
      ),
    );
  });
  tearDown(() => database.close());

  Future<void> openTrip(
    WidgetTester tester,
    Size size, {
    FakePlaces? places,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await pumpItinerea(tester, database: database, places: places);
    await tapKey(tester, 'trip-${trip.value}');
  }

  group('F1.7 Map', () {
    testWidgets(
      'on desktop the map sits beside the day list, and on a phone one tap switches between them',
      (tester) async {
        await openTrip(tester, const Size(1440, 900));
        final list = find.byType(DayView).hitTestable();
        final map = find.byType(TripMap).hitTestable();
        expect(list, findsOneWidget);
        expect(map, findsOneWidget);
        expect(
          tester.getTopLeft(map).dx,
          greaterThanOrEqualTo(tester.getTopRight(list).dx),
        );

        tester.view.physicalSize = const Size(390, 844);
        await tester.pumpAndSettle();
        expect(list, findsOneWidget);
        expect(map, findsNothing);
        await tapKey(tester, 'tripTabMap');
        expect(map, findsOneWidget);
        expect(list, findsNothing);
        await tapKey(tester, 'tripTabDays');
        expect(list, findsOneWidget);
      },
    );

    // How long the frames take is measured apart, on a device (PRD F1.7).
    testWidgets(
      'an active layer shows only the places in the visible area without slowing down scrolling',
      (tester) async {
        MapPlace toilet(String osmId, double lon) => MapPlace(
          kind: PlaceKind.toilets,
          coordinates: Coordinates(lat: 43.7731, lon: lon),
          osmId: osmId,
        );
        final places = FakePlaces([
          toilet('N1', 11.2600),
          // Just out of view, on the same tiles, then in the next town.
          toilet('N2', 11.2800),
          toilet('N3', 11.0980),
        ]);
        await openTrip(tester, const Size(390, 844), places: places);
        await tapKey(tester, 'tripTabMap');
        await toggleLayers(tester, [PoiLayer.toilets]);

        Finder marker(String osmId) => find.byKey(Key('mapPlace-$osmId'));
        expect(marker('N1'), findsOneWidget);
        expect(marker('N2'), findsNothing);
        expect(marker('N3'), findsNothing);
        expect(places.readings, hasLength(1));

        // While the map scrolls nothing is read, and the markers are not
        // built again: the map only carries them along.
        MarkerLayer markers() => tester.widget(
          find.ancestor(of: marker('N1'), matching: find.byType(MarkerLayer)),
        );
        final before = markers();
        final gesture = await tester.startGesture(
          tester.getCenter(find.byType(TripMap)) + const Offset(0, 150),
        );
        for (var frame = 0; frame < 60; frame++) {
          await gesture.moveBy(const Offset(-2, 0));
          await tester.pump(const Duration(milliseconds: 16));
          expect(markers(), same(before));
        }
        expect(places.readings, hasLength(1));

        await gesture.up();
        await tester.pumpAndSettle();
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pumpAndSettle();
        expect(places.readings, hasLength(2));
        expect(marker('N2'), findsOneWidget);
        expect(marker('N3'), findsNothing);
      },
    );
  });
}
