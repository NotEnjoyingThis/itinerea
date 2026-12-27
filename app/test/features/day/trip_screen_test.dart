// SPDX-License-Identifier: GPL-3.0-or-later

// The trip screen with its days and stops (S03, S04): every flow on a real
// database in memory, as on a device.

import 'dart:async';

import 'package:drift/native.dart';
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_riverpod/flutter_riverpod.dart' show ProviderScope;
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:itinerea/core/database/data_database.dart';
import 'package:itinerea/core/database/database_providers.dart';
import 'package:itinerea/core/database/entity_store.dart';
import 'package:itinerea/core/models/ids.dart';
import 'package:itinerea/core/models/money.dart';
import 'package:itinerea/core/models/stop.dart';
import 'package:itinerea/core/models/time.dart';
import 'package:itinerea/core/models/trip.dart';
import 'package:itinerea/features/day/stop_detail_panel.dart';
import 'package:itinerea/features/day/stop_repository.dart';
import 'package:itinerea/features/routes/leg_panel.dart';
import 'package:itinerea/features/trips/trip_plan.dart';
import 'package:itinerea/features/trips/trip_providers.dart';
import 'package:itinerea/features/trips/trip_repository.dart';
import 'package:itinerea/features/trips/trip_screen.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/test_app.dart';

const _phone = Size(390, 844);
const _tablet = Size(800, 1100);
const _desktop = Size(1440, 900);

void main() {
  late DataDatabase database;

  setUp(() => database = DataDatabase(NativeDatabase.memory()));
  tearDown(() => database.close());

  Future<TripRepository> trips() async =>
      TripRepository(await EntityStore.open(database));

  Future<StopRepository> stops() async =>
      StopRepository(await EntityStore.open(database));

  /// Creates a trip of [days] days with the stops given per day, before the
  /// app starts.
  Future<({EntityId trip, List<DaySummary> days})> createTrip({
    int days = 3,
    LocalDate? start,
    List<List<String>> stopsPerDay = const [],
  }) async {
    final repository = await trips();
    final trip = await repository.createTrip(
      TripDraft(
        type: SegmentType.itinerary,
        name: 'Toscana',
        dayCount: days,
        startDate: start,
        timezone: 'Europe/Rome',
        currency: 'EUR',
      ),
    );
    final dayList = await repository.days(trip);
    final stopRepository = await stops();
    for (final (index, names) in stopsPerDay.indexed) {
      for (final name in names) {
        await stopRepository.addStop(
          tripId: trip,
          dayId: dayList[index].id,
          name: name,
        );
      }
    }
    return (trip: trip, days: dayList);
  }

  /// Starts the app on a window of [size] and opens [trip] from the home.
  Future<void> openTrip(
    WidgetTester tester,
    EntityId trip, {
    Size size = _phone,
    Locale locale = const Locale('en'),
    Brightness brightness = Brightness.light,
    double textScale = 1,
    List<Override> overrides = const [],
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.view.reset);
    await pumpItinerea(
      tester,
      database: database,
      systemLocale: locale,
      systemBrightness: brightness,
      overrides: overrides,
    );
    await tapKey(tester, 'trip-${trip.value}');
    expect(find.byType(TripScreen), findsOneWidget);
  }

  Future<List<String>> storedNames(DaySummary day) async => [
    for (final stop in await (await stops()).stopsOfDay(day.id)) stop.name,
  ];

  /// Names of the stops on screen, top to bottom.
  List<String> shownNames(WidgetTester tester) {
    final rows = find.byWidgetPredicate(
      (widget) =>
          widget is ListTile &&
          widget.key is ValueKey<String> &&
          (widget.key! as ValueKey<String>).value.startsWith('stop-'),
    );
    final tiles = tester.widgetList<ListTile>(rows).toList()
      ..sort(
        (a, b) => tester
            .getTopLeft(find.byWidget(a))
            .dy
            .compareTo(tester.getTopLeft(find.byWidget(b)).dy),
      );
    return [for (final tile in tiles) (tile.title! as Text).data!];
  }

  String dayTitle(WidgetTester tester) =>
      tester.widget<Text>(find.byKey(const Key('dayTitle'))).data!;

  group('days of a trip', () {
    testWidgets('a trip without dates shows "Day 1", "Day 2"', (tester) async {
      final trip = await createTrip(days: 3);
      await openTrip(tester, trip.trip);

      expect(dayTitle(tester), 'Day 1');
      await tapKey(tester, 'day-3');
      expect(dayTitle(tester), 'Day 3');
    });

    testWidgets('a trip with dates shows the date of each day', (tester) async {
      final trip = await createTrip(days: 2, start: LocalDate(2026, 3, 12));
      await openTrip(tester, trip.trip);

      expect(dayTitle(tester), 'Day 1 · Thu, Mar 12');
      await tapKey(tester, 'day-2');
      expect(dayTitle(tester), 'Day 2 · Fri, Mar 13');
    });
  });

  group('adding a stop (F1.2)', () {
    testWidgets('an empty day invites to add the first stop', (tester) async {
      final trip = await createTrip();
      await openTrip(tester, trip.trip);

      expect(find.text('No stops yet'), findsOneWidget);
      await tapKey(tester, 'addFirstStop');
      await tester.enterText(find.byKey(const Key('newStopName')), 'Uffizi');
      await tapKey(tester, 'newStopAdd');

      expect(shownNames(tester), ['Uffizi']);
      expect(find.text('No stops yet'), findsNothing);
      expect(await storedNames(trip.days[0]), ['Uffizi']);
    });

    testWidgets('"+" adds a stop at the end of the day in two taps', (
      tester,
    ) async {
      final trip = await createTrip(
        stopsPerDay: [
          ['Uffizi', 'Duomo'],
        ],
      );
      await openTrip(tester, trip.trip);

      await tapKey(tester, 'addStop'); // 1
      await tester.enterText(find.byKey(const Key('newStopName')), 'Pranzo');
      await tapKey(tester, 'newStopAdd'); // 2

      expect(shownNames(tester), ['Uffizi', 'Duomo', 'Pranzo']);
      // A free stop lasts one hour (F1.2).
      final added = (await (await stops()).stopsOfDay(trip.days[0].id)).last;
      expect(added.kind, StopKind.free);
      expect(added.durationMin, 60);
    });

    testWidgets('a stop without a name is not added, and says why', (
      tester,
    ) async {
      final trip = await createTrip();
      await openTrip(tester, trip.trip);

      await tapKey(tester, 'addStop');
      await tester.enterText(find.byKey(const Key('newStopName')), '   ');
      await tapKey(tester, 'newStopAdd');

      expect(find.text('Give the stop a name'), findsOneWidget);
      expect(await storedNames(trip.days[0]), isEmpty);
    });
  });

  group('details of a stop (S04)', () {
    Future<void> openDetails(WidgetTester tester, String name) async {
      await tester.tap(find.text(name).first);
      await tester.pumpAndSettle();
      expect(find.byType(StopDetailPanel), findsOneWidget);
    }

    Future<void> submit(WidgetTester tester, String field, String text) async {
      await tester.enterText(find.byKey(Key(field)), text);
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
    }

    Future<DayStop> stored(DaySummary day) async =>
        (await (await stops()).stopsOfDay(day.id)).single;

    testWidgets('duration and status are saved at once', (tester) async {
      final trip = await createTrip(
        stopsPerDay: [
          ['Uffizi'],
        ],
      );
      await openTrip(tester, trip.trip);
      await openDetails(tester, 'Uffizi');

      await tapKey(tester, 'stopLonger');
      await tapKey(tester, 'stopLonger');
      await tapKey(tester, 'stopStatus-visited');

      expect(
        tester.widget<Text>(find.byKey(const Key('stopDurationValue'))).data,
        '1 h 30 min',
      );
      final stop = await stored(trip.days[0]);
      expect(stop.durationMin, 90);
      expect(stop.status, StopStatus.visited);
    });

    testWidgets('name, estimated cost, note and links are saved', (
      tester,
    ) async {
      final trip = await createTrip(
        stopsPerDay: [
          ['Uffizi'],
        ],
      );
      await openTrip(tester, trip.trip);
      await openDetails(tester, 'Uffizi');

      await submit(tester, 'stopName', 'Galleria degli Uffizi');
      await submit(tester, 'stopCost', '12,50');
      await submit(tester, 'stopNote', 'Ingresso 2');
      await submit(tester, 'stopLinkAdd', 'www.uffizi.it');

      final stop = await stored(trip.days[0]);
      expect(stop.name, 'Galleria degli Uffizi');
      expect(stop.estimatedCost?.amountMinor, 1250);
      expect(stop.estimatedCost?.currency, 'EUR');
      expect(stop.note, 'Ingresso 2');
      expect(stop.links, [Uri.parse('https://www.uffizi.it')]);
      // The cost is labelled as an estimate that stays out of the budget.
      expect(find.text('An estimate: it does not enter the budget.'), findsOne);
      // Saved once, not once for "done" and once more for the lost focus.
      final operations = await (await EntityStore.open(database))
          .pendingOperations();
      expect(
        operations.where((op) => op.fields.containsKey('estimatedCost')),
        hasLength(2), // created empty, then set once
      );
    });

    testWidgets('a change that could not be saved can be saved again', (
      tester,
    ) async {
      final trip = await createTrip(
        stopsPerDay: [
          ['Uffizi'],
        ],
      );
      await openTrip(
        tester,
        trip.trip,
        overrides: [
          stopRepositoryProvider.overrideWith(
            (ref) async =>
                _RenameFailsOnce(await ref.watch(entityStoreProvider.future)),
          ),
        ],
      );
      await openDetails(tester, 'Uffizi');

      await submit(tester, 'stopName', 'Galleria degli Uffizi');
      expect(
        find.text('The change could not be saved. Try again.').hitTestable(),
        findsOneWidget,
      );
      expect((await stored(trip.days[0])).name, 'Uffizi');

      // The same name, still in the field.
      await tester.showKeyboard(find.byKey(const Key('stopName')));
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();

      expect((await stored(trip.days[0])).name, 'Galleria degli Uffizi');
    });

    testWidgets('a change is saved once while an earlier one is still being '
        'saved', (tester) async {
      final trip = await createTrip(
        stopsPerDay: [
          ['Uffizi'],
        ],
      );
      late _SlowRenames slow;
      await openTrip(
        tester,
        trip.trip,
        overrides: [
          stopRepositoryProvider.overrideWith(
            (ref) async => slow = _SlowRenames(
              await ref.watch(entityStoreProvider.future),
            ),
          ),
        ],
      );
      await openDetails(tester, 'Uffizi');

      await submit(tester, 'stopName', 'Galleria degli Uffizi');
      await submit(tester, 'stopName', 'Gli Uffizi');
      // The first save ends while the second is still running.
      slow.endSave();
      await tester.pumpAndSettle();
      await tester.showKeyboard(find.byKey(const Key('stopName')));
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();

      expect(slow.names, ['Galleria degli Uffizi', 'Gli Uffizi']);
      slow.endSave();
      await tester.pumpAndSettle();
    });

    testWidgets('a text is saved once also when a later save ends before an '
        'earlier one', (tester) async {
      final trip = await createTrip(
        stopsPerDay: [
          ['Uffizi'],
        ],
      );
      late _SlowRenames slow;
      await openTrip(
        tester,
        trip.trip,
        overrides: [
          stopRepositoryProvider.overrideWith(
            (ref) async => slow = _SlowRenames(
              await ref.watch(entityStoreProvider.future),
            ),
          ),
        ],
      );
      await openDetails(tester, 'Uffizi');

      await submit(tester, 'stopName', 'Galleria degli Uffizi');
      await submit(tester, 'stopName', 'Gli Uffizi');
      // The second save ends while the first is still running.
      slow.endLastSave();
      await tester.pumpAndSettle();
      await tester.showKeyboard(find.byKey(const Key('stopName')));
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();

      expect(slow.names, ['Galleria degli Uffizi', 'Gli Uffizi']);
      slow.endSave();
      await tester.pumpAndSettle();
    });

    testWidgets('the saved text entered again while another is being saved '
        'is saved too', (tester) async {
      final trip = await createTrip(
        stopsPerDay: [
          ['Uffizi'],
        ],
      );
      late _SlowRenames slow;
      await openTrip(
        tester,
        trip.trip,
        overrides: [
          stopRepositoryProvider.overrideWith(
            (ref) async => slow = _SlowRenames(
              await ref.watch(entityStoreProvider.future),
            ),
          ),
        ],
      );
      await openDetails(tester, 'Uffizi');

      await submit(tester, 'stopName', 'Galleria degli Uffizi');
      // Back to the saved name while the other is still being saved.
      await submit(tester, 'stopName', 'Uffizi');

      expect(slow.names, ['Galleria degli Uffizi', 'Uffizi']);
      slow
        ..endSave()
        ..endSave();
      await tester.pumpAndSettle();
    });

    testWidgets('wrong values are refused and say why', (tester) async {
      final trip = await createTrip(
        stopsPerDay: [
          ['Uffizi'],
        ],
      );
      await openTrip(tester, trip.trip);
      await openDetails(tester, 'Uffizi');

      await submit(tester, 'stopName', '  ');
      await submit(tester, 'stopCost', '12,5,0');
      await submit(tester, 'stopLinkAdd', 'javascript:alert(1)');

      expect(find.text('Give the stop a name'), findsOneWidget);
      expect(find.text('Not an amount'), findsOneWidget);
      expect(find.text('Not a web address'), findsOneWidget);
      final stop = await stored(trip.days[0]);
      expect(stop.name, 'Uffizi');
      expect(stop.estimatedCost, isNull);
      expect(stop.links, isEmpty);
    });

    testWidgets('an emptied cost is removed', (tester) async {
      final trip = await createTrip(
        stopsPerDay: [
          ['Uffizi'],
        ],
      );
      final stop = await stored(trip.days[0]);
      await (await stops()).setEstimatedCost(
        stop.stopId,
        const Money(amountMinor: 2500, currency: 'EUR'),
      );
      await openTrip(tester, trip.trip);
      await openDetails(tester, 'Uffizi');

      expect(find.text('25.00'), findsOneWidget);
      await submit(tester, 'stopCost', '');

      expect((await stored(trip.days[0])).estimatedCost, isNull);
    });
  });

  group('order of the stops (F1.2)', () {
    testWidgets('dragging a stop reorders the day, and the order is saved', (
      tester,
    ) async {
      final trip = await createTrip(
        stopsPerDay: [
          ['Uffizi', 'Pranzo', 'Duomo'],
        ],
      );
      await openTrip(tester, trip.trip);
      final duomo = (await (await stops()).stopsOfDay(trip.days[0].id)).last;

      final handle = find.byKey(Key('drag-${duomo.slotId.value}'));
      final gesture = await tester.startGesture(tester.getCenter(handle));
      await tester.pump();
      for (var step = 0; step < 20; step++) {
        await gesture.moveBy(const Offset(0, -12));
        await tester.pump(const Duration(milliseconds: 16));
      }
      await gesture.up();
      await tester.pumpAndSettle();

      expect(shownNames(tester), ['Duomo', 'Uffizi', 'Pranzo']);
      // Saved at once, on the device: no network involved.
      expect(await storedNames(trip.days[0]), ['Duomo', 'Uffizi', 'Pranzo']);
    });

    testWidgets('a long press moves a stop to another day (FL9)', (
      tester,
    ) async {
      final trip = await createTrip(
        stopsPerDay: [
          ['Uffizi', 'Pranzo'],
          ['Siena'],
        ],
      );
      await openTrip(tester, trip.trip);

      await tester.longPress(find.text('Pranzo')); // 1
      await tester.pumpAndSettle();
      await tapKey(tester, 'menuMoveStop'); // 2
      await tapKey(tester, 'moveToDay-2'); // 3

      expect(shownNames(tester), ['Uffizi']);
      await tapKey(tester, 'day-2');
      expect(shownNames(tester), ['Siena', 'Pranzo']);
      expect(await storedNames(trip.days[1]), ['Siena', 'Pranzo']);
    });

    testWidgets('a stop deleted by mistake comes back with "Restore"', (
      tester,
    ) async {
      final trip = await createTrip(
        stopsPerDay: [
          ['Uffizi', 'Pranzo', 'Duomo'],
        ],
      );
      await openTrip(tester, trip.trip);

      await tester.longPress(find.text('Pranzo'));
      await tester.pumpAndSettle();
      await tapKey(tester, 'menuDeleteStop');

      expect(shownNames(tester), ['Uffizi', 'Duomo']);
      expect(find.text('"Pranzo" deleted'), findsOneWidget);

      await tester.tap(find.text('Restore'));
      await tester.pumpAndSettle();

      expect(shownNames(tester), ['Uffizi', 'Pranzo', 'Duomo']);
      expect(await storedNames(trip.days[0]), ['Uffizi', 'Pranzo', 'Duomo']);
    });

    testWidgets('the details offer to delete the stop too', (tester) async {
      final trip = await createTrip(
        stopsPerDay: [
          ['Uffizi', 'Pranzo'],
        ],
      );
      await openTrip(tester, trip.trip);

      await tester.tap(find.text('Pranzo'));
      await tester.pumpAndSettle();
      await tapKey(tester, 'stopDelete');

      expect(find.byType(StopDetailPanel), findsNothing);
      expect(shownNames(tester), ['Uffizi']);
      expect(find.text('"Pranzo" deleted'), findsOneWidget);
    });
  });

  group('dragging a stop onto a day (FL9 on a desktop)', () {
    Future<Finder> rowOf(DaySummary day, String name) async {
      final stop = (await (await stops()).stopsOfDay(day.id))
          .singleWhere((stop) => stop.name == name);
      return find.byKey(Key('stop-${stop.slotId.value}'));
    }

    /// Drags [row] onto [target] a step at a time, with the mouse unless
    /// told otherwise, and leaves the button down over the target.
    Future<TestGesture> dragOnto(
      WidgetTester tester,
      Finder row,
      Finder target, {
      PointerDeviceKind kind = PointerDeviceKind.mouse,
    }) async {
      final (from, to) = (tester.getCenter(row), tester.getCenter(target));
      final gesture = await tester.startGesture(from, kind: kind);
      await tester.pump();
      for (var step = 1; step <= 10; step++) {
        await gesture.moveTo(Offset.lerp(from, to, step / 10)!);
        await tester.pump(const Duration(milliseconds: 16));
      }
      return gesture;
    }

    ListTile railDay(WidgetTester tester, int index) =>
        tester.widget<ListTile>(find.byKey(Key('day-$index')));

    testWidgets('the row goes to the end of the day it is dropped on', (
      tester,
    ) async {
      final trip = await createTrip(
        stopsPerDay: [
          ['Uffizi', 'Pranzo'],
          ['Siena'],
        ],
      );
      await openTrip(tester, trip.trip, size: _desktop);

      final gesture = await dragOnto(
        tester,
        await rowOf(trip.days[0], 'Pranzo'),
        find.byKey(const Key('day-2')),
      );
      // The name follows the mouse, and the day under it lights up.
      expect(find.byKey(const Key('draggedStop')), findsOneWidget);
      expect(railDay(tester, 2).tileColor, isNotNull);
      expect(railDay(tester, 3).tileColor, isNull);
      await gesture.up();
      await tester.pumpAndSettle();

      expect(dayTitle(tester), 'Day 1');
      expect(shownNames(tester), ['Uffizi']);
      expect(await storedNames(trip.days[1]), ['Siena', 'Pranzo']);
      expect(railDay(tester, 2).tileColor, isNull);
    });

    testWidgets('the day shown does not take its own stop', (tester) async {
      final trip = await createTrip(
        stopsPerDay: [
          ['Uffizi', 'Pranzo'],
        ],
      );
      await openTrip(tester, trip.trip, size: _desktop);

      final gesture = await dragOnto(
        tester,
        await rowOf(trip.days[0], 'Pranzo'),
        find.byKey(const Key('day-1')),
      );
      expect(railDay(tester, 1).tileColor, isNull);
      await gesture.up();
      await tester.pumpAndSettle();

      expect(shownNames(tester), ['Uffizi', 'Pranzo']);
      expect(await storedNames(trip.days[0]), ['Uffizi', 'Pranzo']);
    });

    testWidgets('the handle still reorders the day', (tester) async {
      final trip = await createTrip(
        stopsPerDay: [
          ['Uffizi', 'Pranzo', 'Duomo'],
        ],
      );
      await openTrip(tester, trip.trip, size: _desktop);
      final duomo = (await (await stops()).stopsOfDay(trip.days[0].id)).last;

      final gesture = await tester.startGesture(
        tester.getCenter(find.byKey(Key('drag-${duomo.slotId.value}'))),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pump();
      for (var step = 0; step < 20; step++) {
        await gesture.moveBy(const Offset(0, -12));
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(find.byKey(const Key('draggedStop')), findsNothing);
      await gesture.up();
      await tester.pumpAndSettle();

      expect(shownNames(tester), ['Duomo', 'Uffizi', 'Pranzo']);
      expect(await storedNames(trip.days[0]), ['Duomo', 'Uffizi', 'Pranzo']);
    });

    testWidgets('a finger does not drag the row', (tester) async {
      final trip = await createTrip(
        stopsPerDay: [
          ['Uffizi', 'Pranzo'],
        ],
      );
      await openTrip(tester, trip.trip, size: _desktop);

      final gesture = await dragOnto(
        tester,
        await rowOf(trip.days[0], 'Pranzo'),
        find.byKey(const Key('day-2')),
        kind: PointerDeviceKind.touch,
      );
      expect(find.byKey(const Key('draggedStop')), findsNothing);
      await gesture.up();
      await tester.pumpAndSettle();

      expect(await storedNames(trip.days[0]), ['Uffizi', 'Pranzo']);
    });

    testWidgets('without the column of days the row is not dragged', (
      tester,
    ) async {
      final trip = await createTrip(
        stopsPerDay: [
          ['Uffizi', 'Pranzo'],
        ],
      );
      await openTrip(tester, trip.trip, size: const Size(800, 1100));

      final gesture = await dragOnto(
        tester,
        await rowOf(trip.days[0], 'Pranzo'),
        find.byKey(const Key('day-2')),
      );
      expect(find.byKey(const Key('draggedStop')), findsNothing);
      await gesture.up();
      await tester.pumpAndSettle();

      expect(await storedNames(trip.days[0]), ['Uffizi', 'Pranzo']);
    });

    testWidgets('the details of the stop dragged away close', (tester) async {
      final trip = await createTrip(
        stopsPerDay: [
          ['Uffizi', 'Pranzo'],
        ],
      );
      await openTrip(tester, trip.trip, size: _desktop);
      final pranzo = await rowOf(trip.days[0], 'Pranzo');
      await tester.tap(pranzo);
      await tester.pumpAndSettle();
      expect(find.byType(StopDetailPanel), findsOneWidget);

      final gesture = await dragOnto(
        tester,
        pranzo,
        find.byKey(const Key('day-2')),
      );
      await gesture.up();
      await tester.pumpAndSettle();

      expect(find.byType(StopDetailPanel), findsNothing);
      expect(await storedNames(trip.days[1]), ['Pranzo']);
    });

    testWidgets('the details of a leg to the stop dragged away close', (
      tester,
    ) async {
      final trip = await createTrip(
        stopsPerDay: [
          ['Uffizi', 'Pranzo', 'Duomo'],
        ],
      );
      await openTrip(tester, trip.trip, size: _desktop);
      final [_, pranzo, duomo] = [
        for (final stop in await (await stops()).stopsOfDay(trip.days[0].id))
          stop.slotId,
      ];
      Future<void> openLeg(EntityId from, EntityId to) async {
        await tester.tap(find.byKey(Key('leg-${from.value}-${to.value}')));
        await tester.pumpAndSettle();
        expect(find.byType(LegPanel), findsOneWidget);
      }

      Future<void> dragAway(String name) async {
        final gesture = await dragOnto(
          tester,
          await rowOf(trip.days[0], name),
          find.byKey(const Key('day-2')),
        );
        await gesture.up();
        await tester.pumpAndSettle();
      }

      // A leg that does not reach the stop stays open.
      await openLeg(pranzo, duomo);
      await dragAway('Uffizi');
      expect(find.byType(LegPanel), findsOneWidget);

      await dragAway('Pranzo');
      expect(find.byType(LegPanel), findsNothing);
      expect(await storedNames(trip.days[1]), ['Uffizi', 'Pranzo']);
    });
  });

  group('kind of trip from a day on (FL8)', () {
    testWidgets('"From here: Roadtrip" in three taps, undone the same way', (
      tester,
    ) async {
      final trip = await createTrip(days: 4);
      await openTrip(tester, trip.trip);
      await tapKey(tester, 'day-2');

      await tapKey(tester, 'dayMenu'); // 1
      await tapKey(tester, 'dayChangeKind'); // 2
      await tapKey(tester, 'roadtripByMotorbike'); // 3

      // Only the days of the roadtrip say so.
      final shown = <int, bool>{};
      for (final day in [1, 2, 3, 4]) {
        await tapKey(tester, 'day-$day');
        shown[day] = find.byKey(const Key('dayRoadtrip')).evaluate().isNotEmpty;
      }
      expect(shown, {1: false, 2: true, 3: true, 4: true});
      expect(find.text('Roadtrip by motorbike'), findsOneWidget);

      await tapKey(tester, 'day-2');
      await tapKey(tester, 'dayMenu');
      expect(find.text('From here: Itinerary'), findsOneWidget);
      await tapKey(tester, 'dayChangeKind');

      expect(find.byKey(const Key('dayRoadtrip')), findsNothing);
      final segments = await (await trips()).segments(trip.trip);
      expect(segments.map((s) => s.type), [SegmentType.itinerary]);
    });
  });

  group('time zone (PRD 8.3)', () {
    testWidgets('a day in another time zone says so in its heading', (
      tester,
    ) async {
      final trip = await createTrip(days: 2);
      await openTrip(tester, trip.trip);
      // Same zone as the device: nothing to say.
      expect(find.byKey(const Key('dayTimezoneNote')), findsNothing);

      await tapKey(tester, 'dayMenu');
      await tapKey(tester, 'dayChangeTimezone');
      await tester.enterText(find.byKey(const Key('timezoneSearch')), 'dublin');
      await tester.pumpAndSettle();
      await tapKey(tester, 'timezone-Europe/Dublin');

      expect(find.text('Times in Europe/Dublin'), findsOneWidget);
      await tapKey(tester, 'day-2');
      expect(find.byKey(const Key('dayTimezoneNote')), findsNothing);
      final days = await (await trips()).days(trip.trip);
      expect(days.map((day) => (day.timezone, day.timezoneSource)), [
        ('Europe/Dublin', TimezoneSource.user),
        ('Europe/Rome', TimezoneSource.device),
      ]);
    });

    testWidgets('the zone of the trip reaches the days not set by hand', (
      tester,
    ) async {
      final trip = await createTrip(days: 2);
      await (await trips()).setDayTimezone(trip.days[1].id, 'Asia/Tokyo');
      await openTrip(tester, trip.trip);

      await tapKey(tester, 'tripMenu');
      await tapKey(tester, 'tripChangeTimezone');
      await tester.enterText(find.byKey(const Key('timezoneSearch')), 'dublin');
      await tester.pumpAndSettle();
      await tapKey(tester, 'timezone-Europe/Dublin');

      expect(find.text('Times in Europe/Dublin'), findsOneWidget);
      await tapKey(tester, 'day-2');
      expect(find.text('Times in Asia/Tokyo'), findsOneWidget);
    });
  });

  group('changing the dates (F1.1)', () {
    Future<void> openEditDates(WidgetTester tester) async {
      await tapKey(tester, 'tripMenu');
      await tapKey(tester, 'tripEditDates');
    }

    testWidgets('a shorter trip with stops asks first: "move" keeps them', (
      tester,
    ) async {
      final trip = await createTrip(
        days: 4,
        stopsPerDay: [
          ['Uffizi'],
          ['Siena'],
          ['Volterra'],
          ['San Gimignano'],
        ],
      );
      await openTrip(tester, trip.trip);
      await openEditDates(tester);

      await tester.tap(find.text('Number of days only'));
      await tester.pumpAndSettle();
      await tapKey(tester, 'fewerDays');
      await tapKey(tester, 'fewerDays');
      await tapKey(tester, 'datesSave');

      expect(find.text('Stops in the days you are removing'), findsOneWidget);
      expect(
        find.text(
          '2 stops are in the days that will be removed. '
          'What should happen to them?',
        ),
        findsOneWidget,
      );
      await tapKey(tester, 'datesMoveStops');

      expect(find.byType(TripScreen), findsOneWidget);
      expect(find.byKey(const Key('day-3')), findsNothing);
      await tapKey(tester, 'day-2');
      expect(shownNames(tester), ['Siena', 'Volterra', 'San Gimignano']);
    });

    testWidgets('"delete" removes the stops with their days', (tester) async {
      final trip = await createTrip(
        days: 3,
        stopsPerDay: [
          ['Uffizi'],
          [],
          ['Siena'],
        ],
      );
      await openTrip(tester, trip.trip);
      await openEditDates(tester);

      await tester.tap(find.text('Number of days only'));
      await tester.pumpAndSettle();
      await tapKey(tester, 'fewerDays');
      await tapKey(tester, 'datesSave');
      await tapKey(tester, 'datesDeleteStops');

      expect(find.byKey(const Key('day-3')), findsNothing);
      final days = await (await trips()).days(trip.trip);
      expect(days, hasLength(2));
      expect(await storedNames(days[0]), ['Uffizi']);
      expect(await storedNames(days[1]), isEmpty);
    });

    testWidgets('closing the question changes nothing', (tester) async {
      final trip = await createTrip(
        days: 2,
        stopsPerDay: [
          [],
          ['Siena'],
        ],
      );
      await openTrip(tester, trip.trip);
      await openEditDates(tester);

      await tester.tap(find.text('Number of days only'));
      await tester.pumpAndSettle();
      await tapKey(tester, 'fewerDays');
      await tapKey(tester, 'datesSave');
      await tapKey(tester, 'datesCancel');

      expect(find.byKey(const Key('datesSave')), findsOneWidget);
      expect(await (await trips()).days(trip.trip), hasLength(2));
    });

    // A bug: the calendar went from a year ago to ten years ahead ("today" is
    // 10 March 2026 in these tests), wherever the trip was.
    for (final (which, start, month, kept, changed) in [
      (
        'over a year ago',
        LocalDate(2024, 6, 1),
        'June 2024',
        'Sat, Jun 1, 2024',
        'Day 1 · Sat, Jun 8',
      ),
      (
        'over ten years ahead',
        LocalDate(2037, 6, 15),
        'June 2037',
        'Mon, Jun 15, 2037',
        'Day 1 · Mon, Jun 8',
      ),
    ]) {
      testWidgets('the calendar opens on the start of a trip $which, which can '
          'be kept or changed', (tester) async {
        final trip = await createTrip(days: 2, start: start);
        await openTrip(tester, trip.trip);
        await openEditDates(tester);

        await tapKey(tester, 'tripStartDate');
        expect(find.text(month), findsOneWidget);
        await tester.tap(find.text('OK'));
        await tester.pumpAndSettle();
        expect(find.text(kept), findsOneWidget);
        expect(find.text('2 days'), findsOneWidget);

        await tapKey(tester, 'tripStartDate');
        await tester.tap(find.text('8'));
        await tester.tap(find.text('OK'));
        await tester.pumpAndSettle();
        await tapKey(tester, 'datesSave');
        expect(dayTitle(tester), changed);
      });
    }

    testWidgets('the calendar reaches today from a trip of long ago, and a '
        'year ago and ten years ahead from any', (tester) async {
      final trip = await createTrip(start: LocalDate(2024, 6, 1));
      await openTrip(tester, trip.trip);
      await openEditDates(tester);
      Future<(DateTime, DateTime)> limits() async {
        await tapKey(tester, 'tripStartDate');
        final dialog = tester.widget<DatePickerDialog>(
          find.byType(DatePickerDialog),
        );
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
        return (dialog.firstDate, dialog.lastDate);
      }

      expect(await limits(), (DateTime(2024, 6), DateTime(2036, 3, 7)));
      await tapKey(tester, 'tripStartDate');
      await tester.tap(find.byIcon(Icons.edit_outlined));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), '03/12/2026');
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect(await limits(), (DateTime(2025, 3, 10), DateTime(2036, 3, 7)));
    });

    for (final (days, month, last) in [
      (1, 'June 2024', 'Sat, Jun 1, 2024'),
      (365, 'May 2025', 'Sat, May 31, 2025'),
    ]) {
      testWidgets('the calendar opens on the end of a trip of $days days, '
          'which can be kept, and goes up to 365', (tester) async {
        final trip = await createTrip(days: days, start: LocalDate(2024, 6, 1));
        await openTrip(tester, trip.trip);
        await openEditDates(tester);

        await tapKey(tester, 'tripEndDate');
        expect(find.text(month), findsOneWidget);
        final dialog = tester.widget<DatePickerDialog>(
          find.byType(DatePickerDialog),
        );
        expect(dialog.firstDate, DateTime(2024, 6));
        expect(dialog.lastDate, DateTime(2025, 5, 31));
        await tester.tap(find.text('OK'));
        await tester.pumpAndSettle();
        expect(
          find.descendant(
            of: find.byKey(const Key('tripEndDate')),
            matching: find.text(last),
          ),
          findsOneWidget,
        );
      });
    }

    testWidgets('dates given later reach every day and keep the stops', (
      tester,
    ) async {
      final trip = await createTrip(
        days: 3,
        stopsPerDay: [
          ['Uffizi'],
          [],
          ['Siena'],
        ],
      );
      await openTrip(tester, trip.trip);
      await openEditDates(tester);

      // "Today" is 10 March 2026 in these tests.
      await tester.tap(find.text('With dates'));
      await tester.pumpAndSettle();
      await tapKey(tester, 'tripStartDate');
      await tester.tap(find.text('20'));
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      await tapKey(tester, 'tripEndDate');
      await tester.tap(find.text('22'));
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      await tapKey(tester, 'datesSave');

      expect(dayTitle(tester), 'Day 1 · Fri, Mar 20');
      expect(shownNames(tester), ['Uffizi']);
      await tapKey(tester, 'day-3');
      expect(dayTitle(tester), 'Day 3 · Sun, Mar 22');
      expect(shownNames(tester), ['Siena']);
    });
  });

  group('wide screens', () {
    testWidgets('days, day and details sit side by side', (tester) async {
      final trip = await createTrip(
        days: 2,
        start: LocalDate(2026, 3, 12),
        stopsPerDay: [
          ['Uffizi', 'Duomo'],
        ],
      );
      await openTrip(tester, trip.trip, size: _desktop);

      // The list of days is always visible, with the dates.
      expect(find.text('Day 2 · Fri, Mar 13'), findsOneWidget);
      await tester.tap(find.text('Duomo'));
      await tester.pumpAndSettle();

      // The details open beside the day, not over it.
      expect(find.byType(StopDetailPanel), findsOneWidget);
      expect(find.byType(BottomSheet), findsNothing);
      expect(
        tester.getTopLeft(find.byType(StopDetailPanel)).dx,
        greaterThan(tester.getTopRight(find.text('Duomo').first).dx),
      );
      await tapKey(tester, 'closeStopDetail');
      expect(find.byType(StopDetailPanel), findsNothing);
    });

    testWidgets('moving a stop from its details closes them', (tester) async {
      final trip = await createTrip(
        days: 2,
        stopsPerDay: [
          ['Uffizi', 'Duomo'],
        ],
      );
      await openTrip(tester, trip.trip, size: _desktop);
      await tester.tap(find.text('Duomo'));
      await tester.pumpAndSettle();

      await tapKey(tester, 'stopMove');
      await tapKey(tester, 'moveToDay-2');

      // The stop is no longer on this day: nothing stays open for it.
      expect(find.text('Duomo'), findsNothing);
      expect(find.byType(StopDetailPanel), findsNothing);
    });

    group('details close with what they show', () {
      // Before, a stop that left the day from the menu, or a leg whose
      // stops a reorder parted, left the details open and empty.
      late ({EntityId trip, List<DaySummary> days}) trip;
      late List<EntityId> slots;

      Future<void> open(WidgetTester tester) async {
        trip = await createTrip(
          days: 2,
          stopsPerDay: [
            ['Uffizi', 'Pranzo', 'Duomo'],
          ],
        );
        slots = [
          for (final stop in await (await stops()).stopsOfDay(trip.days[0].id))
            stop.slotId,
        ];
        await openTrip(tester, trip.trip, size: _desktop);
      }

      Finder row(int index) => find.byKey(Key('stop-${slots[index].value}'));

      Future<void> openLeg(WidgetTester tester, int from) async {
        final (a, b) = (slots[from].value, slots[from + 1].value);
        await tapKey(tester, 'leg-$a-$b');
        expect(find.byType(LegPanel), findsOneWidget);
      }

      Future<void> fromMenu(WidgetTester tester, int index, String key) async {
        await tester.longPress(row(index));
        await tester.pumpAndSettle();
        await tapKey(tester, key);
      }

      testWidgets('a stop moved from the menu', (tester) async {
        await open(tester);
        await tester.tap(row(1));
        await tester.pumpAndSettle();
        expect(find.byType(StopDetailPanel), findsOneWidget);

        await fromMenu(tester, 1, 'menuMoveStop');
        await tapKey(tester, 'moveToDay-2');

        expect(find.byType(StopDetailPanel), findsNothing);
        expect(await storedNames(trip.days[1]), ['Pranzo']);
      });

      testWidgets('a leg to a stop moved from the menu', (tester) async {
        await open(tester);
        await openLeg(tester, 1);

        await fromMenu(tester, 1, 'menuMoveStop');
        await tapKey(tester, 'moveToDay-2');

        expect(find.byType(LegPanel), findsNothing);
      });

      testWidgets('a stop deleted from the menu', (tester) async {
        await open(tester);
        await tester.tap(row(1));
        await tester.pumpAndSettle();

        await fromMenu(tester, 1, 'menuDeleteStop');

        expect(find.byType(StopDetailPanel), findsNothing);
        expect(await storedNames(trip.days[0]), ['Uffizi', 'Duomo']);
      });

      testWidgets('a leg whose stops a reorder parts', (tester) async {
        await open(tester);
        await openLeg(tester, 1);

        // Duomo goes first: Pranzo and Duomo are no longer neighbours.
        final gesture = await tester.startGesture(
          tester.getCenter(find.byKey(Key('drag-${slots[2].value}'))),
          kind: PointerDeviceKind.mouse,
        );
        await tester.pump();
        for (var step = 0; step < 20; step++) {
          await gesture.moveBy(const Offset(0, -12));
          await tester.pump(const Duration(milliseconds: 16));
        }
        await gesture.up();
        await tester.pumpAndSettle();

        expect(shownNames(tester), ['Duomo', 'Uffizi', 'Pranzo']);
        expect(find.byType(LegPanel), findsNothing);
      });

      testWidgets('they stay if "Move to…" is cancelled, and come back with '
          '"Restore"', (tester) async {
        await open(tester);
        await tester.tap(row(1));
        await tester.pumpAndSettle();

        await tapKey(tester, 'stopMove');
        // Away from the list of days: the sheet closes, nothing moves.
        await tester.tapAt(const Offset(720, 20));
        await tester.pumpAndSettle();
        expect(find.byType(StopDetailPanel), findsOneWidget);

        await tapKey(tester, 'stopDelete');
        expect(find.byType(StopDetailPanel), findsNothing);
        await tester.tap(find.text('Restore'));
        await tester.pumpAndSettle();
        expect(find.byType(StopDetailPanel), findsOneWidget);
        expect(await storedNames(trip.days[0]), ['Uffizi', 'Pranzo', 'Duomo']);
      });

      testWidgets('but not a leg whose stops stay neighbours', (tester) async {
        await open(tester);
        await openLeg(tester, 0);

        await fromMenu(tester, 2, 'menuDeleteStop');

        expect(find.byType(LegPanel), findsOneWidget);
      });

      // TODO(M6 F1.13): with two simulated devices, check that a change
      // from the other device that moves or deletes the stop, or parts the
      // two stops of the leg, closes the details as above. The rule reads
      // the stops of the day, so it should hold, but nothing syncs yet.
      test(
        'a stop or a leg that a change from another device takes away',
        () {},
        skip: 'M6 – F1.13',
      );
    });

    group('Esc', () {
      Future<void> esc(WidgetTester tester) async {
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
      }

      for (final (device, size) in [
        ('a tablet', _tablet),
        ('a desktop', _desktop),
      ]) {
        testWidgets('closes the details of a stop and of a leg on $device', (
          tester,
        ) async {
          final trip = await createTrip(
            days: 1,
            stopsPerDay: [
              ['Uffizi', 'Duomo'],
            ],
          );
          final [uffizi, duomo] = await (await stops()).stopsOfDay(
            trip.days[0].id,
          );
          await openTrip(tester, trip.trip, size: size);

          await tester.tap(find.text('Duomo'));
          await tester.pumpAndSettle();
          expect(find.byType(StopDetailPanel), findsOneWidget);
          await esc(tester);
          expect(find.byType(StopDetailPanel), findsNothing);

          await tapKey(
            tester,
            'leg-${uffizi.slotId.value}-${duomo.slotId.value}',
          );
          expect(find.byType(LegPanel), findsOneWidget);
          await esc(tester);
          expect(find.byType(LegPanel), findsNothing);
          // With nothing left to close it stays on the trip.
          await esc(tester);
          expect(find.byType(TripScreen), findsOneWidget);
        });
      }

      testWidgets('in a menu or a dialog closes only that', (tester) async {
        final trip = await createTrip(
          days: 2,
          stopsPerDay: [
            ['Uffizi', 'Duomo'],
          ],
        );
        await openTrip(tester, trip.trip, size: _desktop);
        await tester.tap(find.text('Duomo'));
        await tester.pumpAndSettle();

        await tapKey(tester, 'tripMenu');
        expect(find.byKey(const Key('tripEditDates')), findsOneWidget);
        await esc(tester);
        expect(find.byKey(const Key('tripEditDates')), findsNothing);
        expect(find.byType(StopDetailPanel), findsOneWidget);

        await tapKey(tester, 'stopTime');
        expect(find.byType(TimePickerDialog), findsOneWidget);
        await esc(tester);
        expect(find.byType(TimePickerDialog), findsNothing);
        expect(find.byType(StopDetailPanel), findsOneWidget);

        await esc(tester);
        expect(find.byType(StopDetailPanel), findsNothing);
      });
    });

    group('what is being written in the details is saved', () {
      // A finger, as in these tests, leaves the focus in the field: on a
      // wide screen the details went at once, and the text with them.
      late ({EntityId trip, List<DaySummary> days}) trip;

      Future<void> write(
        WidgetTester tester,
        String text, {
        String field = 'stopNote',
        Size size = _tablet,
      }) async {
        trip = await createTrip(
          days: 2,
          stopsPerDay: [
            ['Uffizi', 'Duomo'],
          ],
        );
        await openTrip(tester, trip.trip, size: size);
        await tester.tap(find.text('Duomo'));
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.byKey(Key(field)));
        await tester.enterText(find.byKey(Key(field)), text);
        await tester.pumpAndSettle();
      }

      Future<DayStop> duomo() async =>
          (await (await stops()).stopsOfDay(trip.days[0].id)).last;

      for (final (how, close)
          in <(String, Future<void> Function(WidgetTester))>[
            ('the cross', (tester) => tapKey(tester, 'closeStopDetail')),
            ('Esc', (tester) => tester.sendKeyEvent(LogicalKeyboardKey.escape)),
            ('another stop', (tester) => tester.tap(find.text('Uffizi'))),
            ('another day', (tester) => tapKey(tester, 'day-2')),
          ]) {
        testWidgets('when $how closes them', (tester) async {
          await write(tester, 'Tickets at 10');
          expect((await duomo()).note, isEmpty);

          await close(tester);
          await tester.pumpAndSettle();

          expect(find.text('Tickets at 10'), findsNothing);
          expect((await duomo()).note, 'Tickets at 10');
        });
      }

      testWidgets('but not a text that is not valid: the app asks', (
        tester,
      ) async {
        await write(tester, '  ', field: 'stopName');

        await tapKey(tester, 'closeStopDetail');
        await tapKey(tester, 'editRouteLeave');

        expect(find.byType(StopDetailPanel), findsNothing);
        expect((await duomo()).name, 'Duomo');
      });

      for (final (device, size) in [
        ('a phone', _phone),
        ('a tablet', _tablet),
      ]) {
        testWidgets('before "Delete" on $device: "Restore" brings it back', (
          tester,
        ) async {
          await write(tester, 'Tickets at 10', size: size);

          await tapKey(tester, 'stopDelete');
          expect(await storedNames(trip.days[0]), ['Uffizi']);
          await tester.tap(find.text('Restore'));
          await tester.pumpAndSettle();

          expect((await duomo()).note, 'Tickets at 10');
        });
      }
    });

    testWidgets('details of a day the trip no longer has close', (
      tester,
    ) async {
      final trip = await createTrip(
        days: 2,
        stopsPerDay: [
          ['Uffizi'],
          ['Duomo'],
        ],
      );
      await openTrip(tester, trip.trip, size: _desktop);
      await tapKey(tester, 'day-2');
      await tester.tap(find.text('Duomo'));
      await tester.pumpAndSettle();
      expect(find.byType(StopDetailPanel), findsOneWidget);

      // The trip gets one day shorter, and its days are read again.
      await (await trips()).changeDates(
        trip.trip,
        startDate: null,
        dayCount: 1,
        removedStops: RemovedStopsChoice.delete,
      );
      ProviderScope.containerOf(tester.element(find.byType(TripScreen)))
          .invalidate(tripDaysProvider(trip.trip));
      await tester.pumpAndSettle();

      expect(dayTitle(tester), 'Day 1');
      expect(find.byType(StopDetailPanel), findsNothing);
    });

    testWidgets(
      'a tablet shows the day with its chips and the details beside',
      (tester) async {
        final trip = await createTrip(
          days: 2,
          stopsPerDay: [
            ['Uffizi'],
          ],
        );
        await openTrip(tester, trip.trip, size: const Size(800, 1100));

        // No column of days: the chips choose the day, as on a phone.
        expect(find.byKey(const Key('day-2')), findsOneWidget);
        expect(find.text('Days'), findsNothing);
        await tester.tap(find.text('Uffizi'));
        await tester.pumpAndSettle();

        expect(find.byType(BottomSheet), findsNothing);
        final panel = tester.getRect(find.byType(StopDetailPanel));
        expect(panel.left, greaterThanOrEqualTo(400));
        expect(panel.width, greaterThanOrEqualTo(380));
        final button = tester.getRect(find.byKey(const Key('addStop')));
        expect(button.right, lessThanOrEqualTo(400));
      },
    );

    testWidgets('"+" sits at the bottom of the day column', (tester) async {
      final trip = await createTrip(days: 1);
      await openTrip(tester, trip.trip, size: _desktop);

      final button = tester.getRect(find.byKey(const Key('addStop')));
      expect(button.right, lessThanOrEqualTo(221 + 400));
      expect(button.left, greaterThan(221));

      await tapKey(tester, 'addStop');
      await tester.enterText(find.byKey(const Key('newStopName')), 'Uffizi');
      await tapKey(tester, 'newStopAdd');
      expect(shownNames(tester), ['Uffizi']);
    });
  });

  // A bug: what did not fit was out of the screen, "Delete" too.
  group('the sheets of a phone on its side, with text at 200%, scroll:', () {
    const lying = Size(740, 360);

    /// Scrolls the open sheet to [key].
    Future<void> reach(WidgetTester tester, String key) async {
      expect(tester.takeException(), isNull);
      await tester.scrollUntilVisible(
        find.byKey(Key(key)),
        60,
        scrollable: find
            .descendant(
              of: find.byType(BottomSheet),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.pumpAndSettle();
      expect(find.byKey(Key(key)).hitTestable(), findsOneWidget);
    }

    testWidgets('the menu of a stop with a long name', (tester) async {
      const name = 'Basilica di San Francesco e Sacro Convento, con il museo';
      final trip = await createTrip(
        days: 2,
        stopsPerDay: [
          [name],
        ],
      );
      await openTrip(tester, trip.trip, size: lying, textScale: 2);
      await tester.scrollUntilVisible(
        find.text(name),
        60,
        scrollable: find
            .descendant(
              of: find.byType(CustomScrollView),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.ensureVisible(find.text(name));
      await tester.pumpAndSettle();
      await tester.longPress(find.text(name));
      await tester.pumpAndSettle();

      await reach(tester, 'menuMoveStop');
      await reach(tester, 'menuDeleteStop');
      await tapKey(tester, 'menuDeleteStop');
      expect(await storedNames(trip.days[0]), isEmpty);
    });

    testWidgets('the vehicle of a roadtrip', (tester) async {
      final trip = await createTrip();
      await openTrip(tester, trip.trip, size: lying, textScale: 2);
      await tapKey(tester, 'dayMenu');
      await tapKey(tester, 'dayChangeKind');

      await reach(tester, 'roadtripByCar');
      await reach(tester, 'roadtripByMotorbike');
      await tapKey(tester, 'roadtripByMotorbike');
      final segments = await (await trips()).segments(trip.trip);
      expect(segments.single.vehicleKind, VehicleKind.motorbike);
    });
  });

  group('every size, both themes, large text', () {
    for (final (name, size) in [
      ('small phone', const Size(320, 640)),
      ('tablet', const Size(800, 1100)),
      ('desktop', _desktop),
    ]) {
      for (final brightness in Brightness.values) {
        testWidgets('$name, ${brightness.name}: a day with stops and details', (
          tester,
        ) async {
          final trip = await createTrip(
            days: 3,
            start: LocalDate(2026, 3, 12),
            stopsPerDay: [
              ['Galleria degli Uffizi', 'Pranzo al Mercato Centrale'],
            ],
          );
          await (await trips()).setDayTimezone(
            trip.days[0].id,
            'Europe/Dublin',
          );
          await (await trips()).changeTypeFromDay(
            trip.trip,
            dayIndex: 1,
            type: SegmentType.roadtrip,
            vehicleKind: VehicleKind.motorbike,
          );
          await openTrip(
            tester,
            trip.trip,
            size: size,
            locale: const Locale('it'),
            brightness: brightness,
            textScale: 2,
          );
          expect(tester.takeException(), isNull);

          // The day scrolls as a whole: on a small phone with large text
          // the second stop is below the fold, not even built yet.
          await tester.scrollUntilVisible(
            find.text('Pranzo al Mercato Centrale'),
            200,
            scrollable: find
                .descendant(
                  of: find.byType(CustomScrollView),
                  matching: find.byType(Scrollable),
                )
                .first,
          );
          await tester.pumpAndSettle();
          await tester.tap(find.text('Pranzo al Mercato Centrale'));
          await tester.pumpAndSettle();
          expect(find.byType(StopDetailPanel), findsOneWidget);
          expect(tester.takeException(), isNull);
        });
      }
    }
  });
}

/// The stops on the database of the app, as a full disk leaves them: the
/// first rename is not saved.
class _RenameFailsOnce extends StopRepository {
  _RenameFailsOnce(super.store);

  var _failed = false;

  @override
  Future<void> rename(EntityId stopId, String name) async {
    if (!_failed) {
      _failed = true;
      throw Exception('The disk is full');
    }
    await super.rename(stopId, name);
  }
}

/// The stops on the database of the app, on a slow disk: each rename is
/// saved when the test says so, and nothing is written.
class _SlowRenames extends StopRepository {
  _SlowRenames(super.store);

  /// The names whose save has started, in order.
  final names = <String>[];
  final _running = <Completer<void>>[];

  /// Ends the first save still running.
  void endSave() => _running.removeAt(0).complete();

  /// Ends the last save still running, before the earlier ones.
  void endLastSave() => _running.removeLast().complete();

  @override
  Future<void> rename(EntityId stopId, String name) {
    names.add(name);
    final save = Completer<void>();
    _running.add(save);
    return save.future;
  }
}
