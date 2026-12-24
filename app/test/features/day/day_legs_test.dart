// SPDX-License-Identifier: GPL-3.0-or-later

// Legs of a day (F1.4): the row between two stops, its details (S05) and the
// times they move. The whole app on a database in memory.

import 'dart:async';

import 'package:drift/native.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:itinerea/core/database/data_database.dart';
import 'package:itinerea/core/database/database_providers.dart';
import 'package:itinerea/core/database/entity_store.dart';
import 'package:itinerea/core/models/ids.dart';
import 'package:itinerea/core/models/place.dart';
import 'package:itinerea/core/models/stop.dart';
import 'package:itinerea/core/models/time.dart';
import 'package:itinerea/core/models/trip.dart';
import 'package:itinerea/features/day/leg_repository.dart';
import 'package:itinerea/features/day/stop_detail_panel.dart';
import 'package:itinerea/features/day/stop_repository.dart';
import 'package:itinerea/features/routes/leg_panel.dart';
import 'package:itinerea/features/trips/trip_plan.dart';
import 'package:itinerea/features/trips/trip_providers.dart';
import 'package:itinerea/features/trips/trip_repository.dart';
import 'package:itinerea/features/trips/trip_screen.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/failing_legs.dart';
import '../../support/test_app.dart';

void main() {
  late DataDatabase database;
  late EntityId trip;
  late EntityId day;

  setUp(() => database = DataDatabase(NativeDatabase.memory()));
  tearDown(() => database.close());

  Future<StopRepository> stops() async =>
      StopRepository(await EntityStore.open(database));

  Future<LegRepository> legs() async =>
      LegRepository(await EntityStore.open(database));

  /// An itinerary of one day, without dates, with the stops [names] of an
  /// hour each; [places] gives a position to some of them. Returns their
  /// positions in the day.
  Future<List<EntityId>> createDay(
    List<String> names, {
    Map<String, Coordinates> places = const {},
  }) async {
    final trips = TripRepository(await EntityStore.open(database));
    trip = await trips.createTrip(
      const TripDraft(
        type: SegmentType.itinerary,
        name: 'Toscana',
        dayCount: 1,
        timezone: 'Europe/Rome',
        currency: 'EUR',
      ),
    );
    day = (await trips.days(trip)).first.id;
    final repository = await stops();
    return [
      for (final name in names)
        await repository.addStop(
          tripId: trip,
          dayId: day,
          name: name,
          durationMin: 60,
          place: switch (places[name]) {
            final coordinates? => PlaceSnapshot(
              name: name,
              coordinates: coordinates,
            ),
            null => null,
          },
        ),
    ];
  }

  /// The legs of the day, with what is saved of them.
  Future<List<DayLeg>> storedLegs() async =>
      (await legs()).legsOfDay(day, await (await stops()).stopsOfDay(day));

  /// Enters [minutes] by hand for the first leg of the day, for [mode].
  Future<void> enterFirstDuration(LegMode mode, int minutes) async =>
      (await legs()).setDuration(
        tripId: trip,
        dayId: day,
        leg: (await storedLegs()).first,
        mode: mode,
        minutes: minutes,
      );

  Future<void> openDay(
    WidgetTester tester, {
    Size size = const Size(390, 844),
    List<Override> overrides = const [],
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await pumpItinerea(tester, database: database, overrides: overrides);
    await tapKey(tester, 'trip-${trip.value}');
    expect(find.byType(TripScreen), findsOneWidget);
  }

  String legKey(EntityId from, EntityId to) => 'leg-${from.value}-${to.value}';

  /// The start shown in the row of the stop at [slot].
  String startOf(WidgetTester tester, EntityId slot) =>
      tester.widget<Text>(find.byKey(Key('stopStart-${slot.value}'))).data!;

  testWidgets('a leg between each two stops; the day counts those without '
      'a duration', (tester) async {
    final [uffizi, pranzo, duomo] = await createDay([
      'Uffizi',
      'Pranzo',
      'Duomo',
    ]);
    await openDay(tester);

    expect(find.byKey(Key(legKey(uffizi, pranzo))), findsOneWidget);
    expect(find.byKey(Key(legKey(pranzo, duomo))), findsOneWidget);
    // In an itinerary the legs are on foot until someone chooses.
    expect(find.byIcon(Icons.directions_walk_rounded), findsNWidgets(2));
    expect(find.text('Duration to enter'), findsNWidgets(2));
    expect(
      find.text('2 legs have no duration: the times leave them out'),
      findsOneWidget,
    );
    // Nothing is saved for a leg nobody touched.
    expect((await storedLegs()).map((leg) => leg.legId), [null, null]);
  });

  testWidgets('a duration entered by hand moves the times and says so', (
    tester,
  ) async {
    final [uffizi, pranzo, duomo] = await createDay([
      'Uffizi',
      'Pranzo',
      'Duomo',
    ]);
    await openDay(tester);

    await tapKey(tester, legKey(uffizi, pranzo));
    expect(find.byType(LegPanel), findsOneWidget);
    expect(find.text('Default for this day: On foot'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('legMinutes')), '20');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    await tapKey(tester, 'closeLegDetail');

    expect(startOf(tester, pranzo), '10:20 AM');
    expect(startOf(tester, duomo), '11:20 AM');
    expect(find.text('20 min'), findsOneWidget);
    expect(find.text('Entered by hand'), findsOneWidget);
    expect(
      find.text('1 leg has no duration: the times leave it out'),
      findsOneWidget,
    );
    final saved = (await storedLegs()).first;
    expect(saved.chosenMode, LegMode.walk);
    expect(saved.durationMin, 20);
    expect(saved.manualDuration, ManualDuration.valid);
  });

  for (final (how, close) in <(String, Future<void> Function(WidgetTester))>[
    ('the cross', (tester) => tapKey(tester, 'closeLegDetail')),
    ('Esc', (tester) => tester.sendKeyEvent(LogicalKeyboardKey.escape)),
  ]) {
    // A finger, as in these tests, leaves the focus in the field: on a wide
    // screen the details went at once, and the minutes with them.
    testWidgets('minutes being written are saved when $how closes the '
        'details', (tester) async {
      final [uffizi, pranzo] = await createDay(['Uffizi', 'Pranzo']);
      await openDay(tester, size: const Size(800, 1100));
      await tapKey(tester, legKey(uffizi, pranzo));
      await tester.enterText(find.byKey(const Key('legMinutes')), '20');
      await tester.pumpAndSettle();
      expect((await storedLegs()).first.legId, isNull);

      await close(tester);
      await tester.pumpAndSettle();

      expect(find.byType(LegPanel), findsNothing);
      expect((await storedLegs()).first.durationMin, 20);
      expect(startOf(tester, pranzo), '10:20 AM');
    });
  }

  testWidgets('wrong minutes stay in the field with the reason', (
    tester,
  ) async {
    final [uffizi, pranzo] = await createDay(['Uffizi', 'Pranzo']);
    await openDay(tester);

    await tapKey(tester, legKey(uffizi, pranzo));
    await tester.enterText(find.byKey(const Key('legMinutes')), '75');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();

    expect(find.text('From 0 to 59'), findsOneWidget);
    expect((await storedLegs()).first.legId, isNull);
  });

  testWidgets('a duration that could not be saved can be saved again', (
    tester,
  ) async {
    final [uffizi, pranzo] = await createDay(['Uffizi', 'Pranzo']);
    await openDay(tester, overrides: [failingLegs(saves: 1)]);

    await tapKey(tester, legKey(uffizi, pranzo));
    await tester.enterText(find.byKey(const Key('legMinutes')), '20');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(
      find.text('The change could not be saved. Try again.').hitTestable(),
      findsOneWidget,
    );
    expect((await storedLegs()).first.durationMin, isNull);

    // The message may cover the field, until it goes away on its own.
    await tester.pump(const Duration(seconds: 10));
    await tester.pumpAndSettle();
    expect(find.byType(SnackBar), findsNothing);
    // The same minutes, still in the field.
    await tester.tap(find.byKey(const Key('legMinutes')));
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();

    expect((await storedLegs()).first.durationMin, 20);
  });

  testWidgets('a duration is saved once while an earlier one is still being '
      'saved', (tester) async {
    final [uffizi, pranzo] = await createDay(['Uffizi', 'Pranzo']);
    late _SlowLegs slow;
    await openDay(
      tester,
      overrides: [
        legRepositoryProvider.overrideWith(
          (ref) async =>
              slow = _SlowLegs(await ref.watch(entityStoreProvider.future)),
        ),
      ],
    );
    await tapKey(tester, legKey(uffizi, pranzo));
    Future<void> done() async {
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
    }

    await tester.enterText(find.byKey(const Key('legMinutes')), '30');
    await done();
    await tester.enterText(find.byKey(const Key('legMinutes')), '45');
    await done();
    // The save of 30 ends while the one of 45 is still running.
    slow.endSave();
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('legMinutes')));
    await done();

    expect(slow.saves, [30, 45]);
    slow.endSave();
    await tester.pumpAndSettle();
  });

  testWidgets('a duration is saved once also when a later save ends before '
      'an earlier one', (tester) async {
    final [uffizi, pranzo] = await createDay(['Uffizi', 'Pranzo']);
    late _SlowLegs slow;
    await openDay(
      tester,
      overrides: [
        legRepositoryProvider.overrideWith(
          (ref) async =>
              slow = _SlowLegs(await ref.watch(entityStoreProvider.future)),
        ),
      ],
    );
    await tapKey(tester, legKey(uffizi, pranzo));
    Future<void> done() async {
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
    }

    await tester.enterText(find.byKey(const Key('legMinutes')), '30');
    await done();
    await tester.enterText(find.byKey(const Key('legMinutes')), '45');
    await done();
    // The save of 45 ends while the one of 30 is still running.
    slow.endLastSave();
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('legMinutes')));
    await done();

    expect(slow.saves, [30, 45]);
    slow.endSave();
    await tester.pumpAndSettle();
  });

  testWidgets('the saved duration entered again while another is being saved '
      'is saved too', (tester) async {
    final [uffizi, pranzo] = await createDay(['Uffizi', 'Pranzo']);
    await enterFirstDuration(LegMode.walk, 20);
    late _SlowLegs slow;
    await openDay(
      tester,
      overrides: [
        legRepositoryProvider.overrideWith(
          (ref) async =>
              slow = _SlowLegs(await ref.watch(entityStoreProvider.future)),
        ),
      ],
    );
    await tapKey(tester, legKey(uffizi, pranzo));
    Future<void> enter(String minutes) async {
      await tester.enterText(find.byKey(const Key('legMinutes')), minutes);
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
    }

    await enter('30');
    // Back to the saved 20 while 30 is still being saved: 20 wins.
    await enter('20');

    expect(slow.saves, [30, 20]);
    slow
      ..endSave()
      ..endSave();
    await tester.pumpAndSettle();
  });

  testWidgets('a day whose legs cannot be read shows its stops, and says the '
      'times leave the legs out', (tester) async {
    final [uffizi, pranzo] = await createDay(['Uffizi', 'Pranzo']);
    await openDay(tester, overrides: [failingLegs(reads: true)]);

    expect(
      find.text('The legs cannot be read: the times leave them out'),
      findsOneWidget,
    );
    expect(startOf(tester, uffizi), '9:00 AM');
    expect(startOf(tester, pranzo), '10:00 AM');
    // What a leg holds is not known: no row shows it.
    expect(find.byKey(Key(legKey(uffizi, pranzo))), findsNothing);
    expect(find.textContaining('no duration'), findsNothing);
  });

  testWidgets('the details of a stop say the legs cannot be read', (
    tester,
  ) async {
    await createDay(['Uffizi', 'Pranzo']);
    await openDay(tester, overrides: [failingLegs(reads: true)]);

    await tester.tap(find.text('Pranzo'));
    await tester.pumpAndSettle();

    expect(
      find.descendant(
        of: find.byType(StopDetailPanel),
        matching: find.text(
          'The legs cannot be read: the times leave them out',
        ),
      ),
      findsOneWidget,
    );
  });

  testWidgets('a new means removes the duration; Restore brings it back', (
    tester,
  ) async {
    final [uffizi, pranzo] = await createDay(['Uffizi', 'Pranzo']);
    await enterFirstDuration(LegMode.walk, 20);
    await openDay(tester);
    expect(startOf(tester, pranzo), '10:20 AM');

    // Two taps: the leg, then the means.
    await tapKey(tester, legKey(uffizi, pranzo));
    await tapKey(tester, 'legMode-car');

    var saved = (await storedLegs()).first;
    expect(saved.chosenMode, LegMode.car);
    expect(saved.durationMin, isNull);
    expect(startOf(tester, pranzo), '10:00 AM');
    // Shown in the sheet, not behind it.
    expect(
      find.descendant(
        of: find.byType(BottomSheet),
        matching: find.text('Duration entered by hand removed'),
      ),
      findsOneWidget,
    );

    await tester.tap(find.text('Restore').hitTestable());
    await tester.pumpAndSettle();

    saved = (await storedLegs()).first;
    expect(saved.chosenMode, LegMode.walk);
    expect(saved.durationMin, 20);
    expect(saved.manualDuration, ManualDuration.valid);
    expect(startOf(tester, pranzo), '10:20 AM');
  });

  testWidgets('a train leaves at its time: free time before it', (
    tester,
  ) async {
    final [uffizi, pranzo] = await createDay(['Uffizi', 'Pranzo']);
    await enterFirstDuration(LegMode.train, 30);
    await openDay(tester);

    await tapKey(tester, legKey(uffizi, pranzo));
    await tapKey(tester, 'legDeparture');
    await tester.tap(find.byIcon(Icons.keyboard_outlined));
    await tester.pumpAndSettle();
    final fields = find.byType(TextFormField);
    await tester.enterText(fields.at(0), '11');
    await tester.enterText(fields.at(1), '00');
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    await tapKey(tester, 'closeLegDetail');

    expect((await storedLegs()).first.departureTime, const LocalTime(11, 0));
    expect(find.text('Leaves at 11:00 AM'), findsOneWidget);
    expect(find.text('Free time: 1 h'), findsOneWidget);
    expect(startOf(tester, pranzo), '11:30 AM');
  });

  testWidgets('after midnight the times show (+1), read as the next day', (
    tester,
  ) async {
    final [uffizi, pranzo] = await createDay(['Uffizi', 'Pranzo']);
    // Uffizi ends at 11:50 PM; the train leaves at 0:30, Pranzo is at 0:45.
    await TripRepository(await EntityStore.open(database))
        .setDayStart(day, const LocalTime(22, 50));
    await enterFirstDuration(LegMode.train, 30);
    await (await legs()).setDepartureTime(
      (await storedLegs()).first,
      const LocalTime(0, 30),
    );
    final repository = await stops();
    await repository.setStartTime(
      (await repository.stopsOfDay(day)).last.stopId,
      const LocalTime(0, 45),
    );
    await openDay(tester);

    Text shown(String text) => tester.widget<Text>(find.text(text));
    expect(
      shown('Leaves at 12:30 AM (+1)').semanticsLabel,
      'Leaves at 12:30 AM, the next day',
    );
    expect(find.textContaining('You may miss'), findsNothing);
    expect(startOf(tester, pranzo), '12:45 AM (+1)');
    expect(
      tester
          .widget<Text>(find.byKey(Key('stopStart-${pranzo.value}')))
          .semanticsLabel,
      '12:45 AM, the next day',
    );
    // The train arrives at 1:00 AM, after the time of Pranzo.
    expect(
      shown('You may not make it by 12:45 AM (+1)').semanticsLabel,
      'You may not make it by 12:45 AM, the next day',
    );
    expect(find.byKey(Key(legKey(uffizi, pranzo))), findsOneWidget);
  });

  testWidgets('stops far apart: the means is to be chosen', (tester) async {
    final [duomo, torre] = await createDay(
      ['Duomo', 'Torre'],
      places: {
        'Duomo': const Coordinates(lat: 43.7731, lon: 11.2560),
        'Torre': const Coordinates(lat: 43.7230, lon: 10.3966),
      },
    );
    await openDay(tester);

    expect(find.text('Choose how to get there'), findsOneWidget);
    expect(
      find.text('1 leg has no duration: the times leave it out'),
      findsOneWidget,
    );
    await tapKey(tester, legKey(duomo, torre));
    expect(find.byKey(const Key('legFarApart')), findsOneWidget);
    expect(find.text('Choose the means of transport first'), findsOneWidget);
    expect(find.byKey(const Key('legHours')), findsNothing);
  });

  testWidgets('after another plan the duration is to check, until '
      'confirmed', (tester) async {
    final [uffizi, pranzo] = await createDay(['Uffizi', 'Pranzo']);
    await enterFirstDuration(LegMode.walk, 20);
    final stopRepository = await stops();
    await stopRepository.addPlan(tripId: trip, slotId: pranzo, name: 'Mercato');
    await stopRepository.setActivePlan(pranzo, Plan.b);
    await openDay(tester);

    expect(find.text('To check'), findsOneWidget);
    // It still counts in the times.
    expect(startOf(tester, pranzo), '10:20 AM');
    await tapKey(tester, legKey(uffizi, pranzo));
    expect(
      find.text(
        'This duration was entered for other stops or places: check it',
      ),
      findsOneWidget,
    );
    await tapKey(tester, 'legDurationConfirm');
    await tapKey(tester, 'closeLegDetail');

    expect(find.text('To check'), findsNothing);
    expect(find.text('Entered by hand'), findsOneWidget);
    expect((await storedLegs()).first.manualDuration, ManualDuration.valid);
  });

  testWidgets('moving a stop: the legs follow the new order', (tester) async {
    final [uffizi, pranzo, duomo] = await createDay([
      'Uffizi',
      'Pranzo',
      'Duomo',
    ]);
    await enterFirstDuration(LegMode.walk, 20);
    await openDay(tester);

    final handle = find.byKey(Key('drag-${duomo.value}'));
    final gesture = await tester.startGesture(tester.getCenter(handle));
    await tester.pump();
    for (var step = 0; step < 20; step++) {
      await gesture.moveBy(const Offset(0, -12));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await gesture.up();
    await tester.pumpAndSettle();

    expect(find.byKey(Key(legKey(duomo, uffizi))), findsOneWidget);
    expect(find.byKey(Key(legKey(uffizi, pranzo))), findsOneWidget);
    expect(find.byKey(Key(legKey(pranzo, duomo))), findsNothing);
    // The leg entered by hand stays with its two stops.
    expect(find.text('Entered by hand'), findsOneWidget);
    expect(startOf(tester, pranzo), '11:20 AM');
  });

  testWidgets('on a desktop the leg opens beside the day; a stop takes its '
      'place', (tester) async {
    final [uffizi, pranzo] = await createDay(['Uffizi', 'Pranzo']);
    await openDay(tester, size: const Size(1440, 900));

    await tapKey(tester, legKey(uffizi, pranzo));
    expect(find.byType(LegPanel), findsOneWidget);
    expect(find.byType(BottomSheet), findsNothing);
    await tapKey(tester, 'legMode-bus');
    // Still open after a choice, now with the departure of the bus.
    expect(find.byKey(const Key('legDeparture')), findsOneWidget);

    await tester.tap(find.text('Pranzo').first);
    await tester.pumpAndSettle();
    expect(find.byType(StopDetailPanel), findsOneWidget);
    expect(find.byType(LegPanel), findsNothing);
  });
}

/// The legs on the database of the app, on a slow disk: each duration
/// entered by hand is saved when the test says so, and nothing is written.
class _SlowLegs extends LegRepository {
  _SlowLegs(super.store);

  /// The durations whose save has started, in order.
  final saves = <int>[];
  final _running = <Completer<void>>[];

  /// Ends the first save still running.
  void endSave() => _running.removeAt(0).complete();

  /// Ends the last save still running, before the earlier ones.
  void endLastSave() => _running.removeLast().complete();

  @override
  Future<void> setDuration({
    required EntityId tripId,
    required EntityId dayId,
    required DayLeg leg,
    required LegMode mode,
    required int minutes,
    DateTime? now,
  }) {
    saves.add(minutes);
    final save = Completer<void>();
    _running.add(save);
    return save.future;
  }
}
