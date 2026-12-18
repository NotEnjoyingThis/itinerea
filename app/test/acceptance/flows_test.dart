// SPDX-License-Identifier: GPL-3.0-or-later

// The main flows of PRD 7.5 that exist in M3, with their taps counted from
// the day screen (S03) on a phone. Each tap, long press or item chosen is
// one; typing is not counted. T1: the frequent actions take at most 3.
//
// FL1 is 2 taps in M3: the "+" menu with three choices comes with expenses
// and bookings (M5), and then FL1 is 3 taps as planned. FL9 on a desktop is
// one drag of the stop onto a day, and no tap (M4).

import 'package:drift/native.dart';
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter_test/flutter_test.dart';
import 'package:itinerea/core/database/data_database.dart';
import 'package:itinerea/core/database/entity_store.dart';
import 'package:itinerea/core/models/ids.dart';
import 'package:itinerea/core/models/trip.dart';
import 'package:itinerea/features/day/leg_row.dart';
import 'package:itinerea/features/day/stop_repository.dart';
import 'package:itinerea/features/trips/trip_plan.dart';
import 'package:itinerea/features/trips/trip_repository.dart';
import 'package:material_ui/material_ui.dart';

import '../support/fake_transport.dart';
import '../support/osm_samples.dart';
import '../support/test_app.dart';

/// Counts the taps of a flow.
class _Taps {
  _Taps(this._tester);

  final WidgetTester _tester;
  int count = 0;

  /// Drags with the mouse, which are not taps.
  int drags = 0;

  Future<void> key(String key) async {
    count++;
    await tapKey(_tester, key);
  }

  Future<void> longPress(String text) async {
    count++;
    await _tester.longPress(find.text(text));
    await _tester.pumpAndSettle();
  }

  /// Drags [text] with the mouse onto the widget with [key].
  Future<void> dragOnto(String text, String key) async {
    drags++;
    final from = _tester.getCenter(find.text(text));
    final to = _tester.getCenter(find.byKey(Key(key)));
    final gesture = await _tester.startGesture(
      from,
      kind: PointerDeviceKind.mouse,
    );
    for (var step = 1; step <= 10; step++) {
      await gesture.moveTo(Offset.lerp(from, to, step / 10)!);
      await _tester.pump(const Duration(milliseconds: 16));
    }
    await gesture.up();
    await _tester.pumpAndSettle();
  }

  /// Typing, which is not a tap; then the pause before the search.
  Future<void> type(String key, String text) async {
    await _tester.enterText(find.byKey(Key(key)), text);
    await _tester.pump(const Duration(milliseconds: 300));
    await _tester.pumpAndSettle();
  }
}

void main() {
  late DataDatabase database;
  late EntityId tripId;
  late List<EntityId> days;
  late EntityId cliffs;

  setUp(() async {
    database = DataDatabase(NativeDatabase.memory());
    final trips = TripRepository(await EntityStore.open(database));
    tripId = await trips.createTrip(
      const TripDraft(
        type: SegmentType.itinerary,
        name: 'Irlanda',
        dayCount: 2,
        timezone: 'Europe/Dublin',
        currency: 'EUR',
      ),
    );
    days = [for (final day in await trips.days(tripId)) day.id];
    final stops = StopRepository(await EntityStore.open(database));
    cliffs = await stops.addStop(
      tripId: tripId,
      dayId: days.first,
      name: 'Gita alle scogliere',
    );
    await stops.addPlan(tripId: tripId, slotId: cliffs, name: 'Museo');
    await stops.addStop(tripId: tripId, dayId: days.first, name: 'Pranzo');
  });
  tearDown(() => database.close());

  Future<List<String>> namesOf(EntityId day) async => [
    for (final stop in await StopRepository(
      await EntityStore.open(database),
    ).stopsOfDay(day))
      stop.name,
  ];

  /// Opens the day screen on a phone, or on a window of [size], and returns
  /// a fresh tap counter.
  Future<_Taps> openDay(
    WidgetTester tester, {
    Size size = const Size(390, 844),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await pumpItinerea(
      tester,
      database: database,
      transport: FakeTransport(osmServices()),
    );
    await tapKey(tester, 'trip-${tripId.value}');
    return _Taps(tester);
  }

  group('flows of M3 (PRD 7.5, T1)', () {
    testWidgets('FL1: add a stop found by the search, 2 taps', (tester) async {
      final taps = await openDay(tester);

      await taps.key('addStop');
      await taps.type('newStopName', 'Uffizi');
      await taps.key('placeSuggestion-0');

      expect(taps.count, 2);
      expect(await namesOf(days.first), contains('Galleria degli Uffizi'));
    });

    testWidgets('FL1: add a stop with just its name, 2 taps', (tester) async {
      final taps = await openDay(tester);

      await taps.key('addStop');
      await taps.type('newStopName', 'Cena');
      await taps.key('newStopAdd');

      expect(taps.count, 2);
      expect(await namesOf(days.first), contains('Cena'));
    });

    testWidgets('FL2: put plan B in use, 2 taps', (tester) async {
      final taps = await openDay(tester);

      await taps.key('plans-${cliffs.value}');
      await taps.key('plan-b');

      expect(taps.count, 2);
      expect((await namesOf(days.first)).first, 'Museo');
    });

    testWidgets('FL8: from this day on, roadtrip, 3 taps', (tester) async {
      final taps = await openDay(tester);

      await taps.key('dayMenu');
      await taps.key('dayChangeKind');
      await taps.key('roadtripByMotorbike');

      expect(taps.count, 3);
      final segments = await TripRepository(await EntityStore.open(database))
          .segments(tripId);
      expect(segments.single.type, SegmentType.roadtrip);
      expect(segments.single.vehicleKind, VehicleKind.motorbike);
      // A leg whose means nobody chose follows the day (F1.4).
      expect(
        find.descendant(
          of: find.byType(LegRow),
          matching: find.byIcon(Icons.two_wheeler_rounded),
        ),
        findsOneWidget,
      );
    });

    testWidgets('FL9: move a stop to another day, 3 taps', (tester) async {
      final taps = await openDay(tester);

      await taps.longPress('Pranzo');
      await taps.key('menuMoveStop');
      await taps.key('moveToDay-2');

      expect(taps.count, 3);
      expect(await namesOf(days.last), ['Pranzo']);
      expect(await namesOf(days.first), isNot(contains('Pranzo')));
    });
  });

  group('flows of M4 (PRD 7.5, T1)', () {
    testWidgets('FL9 on a desktop: drag a stop onto a day, no tap', (
      tester,
    ) async {
      final taps = await openDay(tester, size: const Size(1440, 900));

      await taps.dragOnto('Pranzo', 'day-2');

      expect((taps.count, taps.drags), (0, 1));
      expect(await namesOf(days.last), ['Pranzo']);
      expect(await namesOf(days.first), isNot(contains('Pranzo')));
    });
  });

  group('flows of later milestones', () {
    for (final (flow, milestone) in [
      ('FL3: record an expense, 3 taps', 'M5 – F1.10'),
      ('FL4: open the ticket while travelling, 1 tap', 'M5 – F1.8'),
      ('FL5: navigate to the next stop, 1 tap', 'M4 – F1.12'),
      ('FL6: import a booking, 3 taps', 'Fase 2 – F2.3'),
      ('FL7: change the route of a leg, 3 taps and a drag', 'M4 – F1.5'),
    ]) {
      test(flow, () {}, skip: milestone);
    }
  });
}
