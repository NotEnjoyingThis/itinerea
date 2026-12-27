// SPDX-License-Identifier: GPL-3.0-or-later

// The main flows of PRD 7.5 that exist in M3, with their taps counted from
// the day screen (S03) on a phone. Each tap, long press or item chosen is
// one; typing is not counted. T1: the frequent actions take at most 3.
//
// FL1 is 2 taps in M3: the "+" menu with three choices comes with expenses
// and bookings (M5), and then FL1 is 3 taps as planned. FL7 is 3 taps and a
// drag from the details of the leg, 2 and a drag with "Route" on its row
// (M4). FL9 on a desktop is one drag of the stop onto a day, and no tap (M4);
// from the details of the stop it is 3. On a desktop the taps are clicks of a
// mouse.

import 'package:drift/native.dart';
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter_test/flutter_test.dart';
import 'package:itinerea/core/database/data_database.dart';
import 'package:itinerea/core/database/entity_store.dart';
import 'package:itinerea/core/models/ids.dart';
import 'package:itinerea/core/models/place.dart';
import 'package:itinerea/core/models/stop.dart';
import 'package:itinerea/core/models/trip.dart';
import 'package:itinerea/features/day/leg_repository.dart';
import 'package:itinerea/features/day/leg_row.dart';
import 'package:itinerea/features/day/stop_repository.dart';
import 'package:itinerea/features/trips/trip_plan.dart';
import 'package:itinerea/features/trips/trip_repository.dart';
import 'package:material_ui/material_ui.dart';

import '../support/fake_transport.dart';
import '../support/navigate_trip.dart';
import '../support/osm_samples.dart';
import '../support/test_app.dart';
import '../support/valhalla_samples.dart';

const _desktop = Size(1440, 900);
const _devices = [('phone', Size(390, 844)), ('desktop', _desktop)];

/// Counts the taps of a flow.
class _Taps {
  /// With the mouse, or with a finger.
  _Taps(this._tester, {this.mouse = false});

  final WidgetTester _tester;
  final bool mouse;
  int count = 0;

  /// Drags, which are not taps.
  int drags = 0;

  Future<void> key(String key) async {
    count++;
    if (!mouse) return tapKey(_tester, key);
    final target = find.byKey(Key(key));
    await _tester.ensureVisible(target);
    await _tester.pumpAndSettle();
    await _tester.tap(target, kind: PointerDeviceKind.mouse);
    await _tester.pumpAndSettle();
  }

  Future<void> longPress(String text) async {
    count++;
    await _tester.longPress(find.text(text));
    await _tester.pumpAndSettle();
  }

  /// Drags [text] with the mouse onto the widget with [key].
  Future<void> dragOnto(String text, String key) async {
    await _dragWithMouse(
      _tester.getCenter(find.text(text)),
      _tester.getCenter(find.byKey(Key(key))),
    );
  }

  Future<void> _dragWithMouse(Offset from, Offset to) async {
    drags++;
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

  /// Drags the widget with [key] by [offset].
  Future<void> dragBy(String key, Offset offset) async {
    if (mouse) {
      final from = _tester.getCenter(find.byKey(Key(key)));
      return _dragWithMouse(from, from + offset);
    }
    drags++;
    await _tester.timedDrag(
      find.byKey(Key(key)),
      offset,
      const Duration(milliseconds: 200),
    );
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
      transport: FakeTransport(
        (uri) => uri.path.endsWith('/route')
            ? valhallaAnswer(seconds: 3600, km: 60)
            : osmServices()(uri),
      ),
    );
    await tapKey(tester, 'trip-${tripId.value}');
    return _Taps(tester, mouse: size == _desktop);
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
    Future<DayLeg> storedLeg() async {
      final store = await EntityStore.open(database);
      final stops = await StopRepository(store).stopsOfDay(days.last);
      return (await LegRepository(store).legsOfDay(days.last, stops)).single;
    }

    /// Opens the second day, with a leg by car from Florence to Siena whose
    /// route is calculated. Returns the key of the leg.
    Future<(_Taps, String)> openDayWithRoute(
      WidgetTester tester,
      Size size,
    ) async {
      final store = await EntityStore.open(database);
      for (final (name, at) in const [
        ('Firenze', Coordinates(lat: 43.7696, lon: 11.2558)),
        ('Siena', Coordinates(lat: 43.3188, lon: 11.3308)),
      ]) {
        await StopRepository(store).addStop(
          tripId: tripId,
          dayId: days.last,
          name: name,
          place: PlaceSnapshot(name: name, coordinates: at),
        );
      }
      await LegRepository(store).setMode(
        tripId: tripId,
        dayId: days.last,
        leg: await storedLeg(),
        mode: LegMode.car,
      );
      final taps = await openDay(tester, size: size);
      await tapKey(tester, 'day-2');
      final leg = await storedLeg();
      expect(leg.route?.durationMin, 60);
      expect(leg.route?.editedByUser, isFalse);
      return (taps, '${leg.from.slotId.value}-${leg.to.slotId.value}');
    }

    for (final (device, size) in _devices) {
      testWidgets('FL7: change the route of a leg from its details, 3 taps and '
          'a drag, $device', (tester) async {
        final (taps, leg) = await openDayWithRoute(tester, size);

        await taps.key('leg-$leg');
        await taps.key('legEditRoute');
        await taps.dragBy('editRouteHandle-0', const Offset(60, 0));
        await taps.key('editRouteSave');

        expect((taps.count, taps.drags), (3, 1));
        final route = (await storedLeg()).route!;
        expect((route.editedByUser, route.waypoints.length), (true, 1));
      });

      testWidgets('FL7: with "Route" on the row, 2 taps and a drag, $device', (
        tester,
      ) async {
        final (taps, leg) = await openDayWithRoute(tester, size);

        await taps.key('legEditRoute-$leg');
        await taps.dragBy('editRouteHandle-0', const Offset(60, 0));
        await taps.key('editRouteSave');

        expect((taps.count, taps.drags), (2, 1));
        expect((await storedLeg()).route!.editedByUser, isTrue);
      });
    }

    testWidgets('FL9 on a desktop: from the details of the stop, 3 taps', (
      tester,
    ) async {
      final taps = await openDay(tester, size: _desktop);

      final stops = await StopRepository(await EntityStore.open(database))
          .stopsOfDay(days.first);
      await taps.key('stop-${stops.last.slotId.value}');
      await taps.key('stopMove');
      await taps.key('moveToDay-2');

      expect(taps.count, 3);
      expect(await namesOf(days.last), ['Pranzo']);
    });

    testWidgets('FL9 on a desktop: drag a stop onto a day, no tap', (
      tester,
    ) async {
      final taps = await openDay(tester, size: _desktop);

      await taps.dragOnto('Pranzo', 'day-2');

      expect((taps.count, taps.drags), (0, 1));
      expect(await namesOf(days.last), ['Pranzo']);
      expect(await namesOf(days.first), isNot(contains('Pranzo')));
    });
  });

  for (final (device, size) in _devices) {
    testWidgets('FL5: navigate to the next stop, 2 taps the first time, then '
        '1, also after a restart (F1.12), $device', (tester) async {
      final trip = await NavigateTrip.create(database, [
        planStop('Uffizi'),
        planStop('Pranzo', by: LegMode.walk),
      ]);
      final uffizi = 'navigate-${(await trip.slot('Uffizi')).value}';
      final mouse = size == _desktop;
      await trip.openApp(tester, size: size);
      var taps = _Taps(tester, mouse: mouse);
      await taps.key(uffizi);
      await taps.key('navigator-googleMaps');
      expect((taps.count, trip.links.opened.length), (2, 1));

      taps = _Taps(tester, mouse: mouse);
      await taps.key(uffizi);
      expect((taps.count, trip.links.opened.length), (1, 2));

      await tester.pumpWidget(const SizedBox.shrink());
      await trip.openApp(tester, size: size);
      taps = _Taps(tester, mouse: mouse);
      await taps.key(uffizi);
      expect((taps.count, trip.links.opened.length), (1, 3));
      expect(trip.links.opened.toSet(), hasLength(1));
    });
  }

  // Not one of the flows FL1-FL9: PRD 7.5 counts what the destinations add
  // to the creation of a trip, after the tap on their field.
  group('destinations of a new trip (F1.1)', () {
    Future<_Taps> openField(WidgetTester tester) async {
      await openDay(tester);
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tapKey(tester, 'newTrip');
      await tapKey(tester, 'newTripNext');
      await tester.enterText(find.byKey(const Key('tripName')), 'Giappone');
      await tester.ensureVisible(find.text('Number of days only'));
      await tester.tap(find.text('Number of days only'));
      await tester.pumpAndSettle();
      return _Taps(tester);
    }

    Future<void> expectSaved(WidgetTester tester, List<String> names) async {
      await tapKey(tester, 'newTripNext');
      await tapKey(tester, 'newTripCreate');
      final trips = await TripRepository(await EntityStore.open(database))
          .trips();
      final trip = trips.firstWhere((trip) => trip.name == 'Giappone');
      expect([for (final place in trip.destinations) place.name], names);
    }

    testWidgets('only a name: no tap, one for each more', (tester) async {
      final taps = await openField(tester);
      await taps.type('destinationName', 'Tokyo');
      await taps.key('destinationAddName');
      await taps.type('destinationName', 'Kyoto');

      expect(taps.count, 1);
      await expectSaved(tester, ['Tokyo', 'Kyoto']);
    });

    testWidgets('a place: 1 tap with the key of the keyboard', (tester) async {
      final taps = await openField(tester);
      await taps.type('destinationName', 'kyoto');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();
      await taps.key('placeSuggestion-0');

      expect(taps.count, 1);
      await expectSaved(tester, ['Kyoto']);
    });

    testWidgets('a place: 2 taps with "Search"', (tester) async {
      final taps = await openField(tester);
      await taps.type('destinationName', 'kyoto');
      await taps.key('destinationSearch');
      await taps.key('placeSuggestion-0');

      expect(taps.count, 2);
      await expectSaved(tester, ['Kyoto']);
    });

    testWidgets('the place of a name in the list: 2 taps', (tester) async {
      final taps = await openField(tester);
      await taps.type('destinationName', 'kyoto');
      await tapKey(tester, 'destinationAddName');
      await taps.key('destinationFind-0');
      await taps.key('placeSuggestion-0');

      expect(taps.count, 2);
      await expectSaved(tester, ['Kyoto']);
    });
  });

  group('flows of later milestones', () {
    for (final (flow, milestone) in [
      ('FL3: record an expense, 3 taps', 'M5 – F1.10'),
      ('FL4: open the ticket while travelling, 1 tap', 'M5 – F1.8'),
      ('FL6: import a booking, 3 taps', 'Fase 2 – F2.3'),
    ]) {
      test(flow, () {}, skip: milestone);
    }
  });
}
