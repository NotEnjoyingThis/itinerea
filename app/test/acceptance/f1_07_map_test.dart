// SPDX-License-Identifier: GPL-3.0-or-later

// Acceptance tests for F1.7 (PRD 6): the whole app on a database in memory.
// The base map is a plain background: never the network.
// TODO(M4 F1.7): the layers of the map (M4, step 6).

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:itinerea/core/database/data_database.dart';
import 'package:itinerea/core/database/entity_store.dart';
import 'package:itinerea/core/models/ids.dart';
import 'package:itinerea/core/models/place.dart';
import 'package:itinerea/core/models/trip.dart';
import 'package:itinerea/features/day/day_view.dart';
import 'package:itinerea/features/day/stop_repository.dart';
import 'package:itinerea/features/map/trip_map.dart';
import 'package:itinerea/features/trips/trip_plan.dart';
import 'package:itinerea/features/trips/trip_repository.dart';
import 'package:material_ui/material_ui.dart';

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

  Future<void> openTrip(WidgetTester tester, Size size) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await pumpItinerea(tester, database: database);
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

    test(
      'an active layer shows only the places in the visible area without slowing down scrolling',
      () {},
      skip: 'M4 – F1.7',
    );
  });
}
