// SPDX-License-Identifier: GPL-3.0-or-later

// Times and warnings of a day (F1.3) and the card of today (PRD 7.4): the
// whole app on a database in memory.

import 'package:drift/native.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:itinerea/core/database/data_database.dart';
import 'package:itinerea/core/database/entity_store.dart';
import 'package:itinerea/core/models/ids.dart';
import 'package:itinerea/core/models/place.dart';
import 'package:itinerea/core/models/stop.dart';
import 'package:itinerea/core/models/time.dart';
import 'package:itinerea/core/models/trip.dart';
import 'package:itinerea/features/day/leg_repository.dart';
import 'package:itinerea/features/day/schedule_text.dart';
import 'package:itinerea/features/day/stop_detail_panel.dart';
import 'package:itinerea/features/day/stop_repository.dart';
import 'package:itinerea/features/trips/trip_plan.dart';
import 'package:itinerea/features/trips/trip_providers.dart';
import 'package:itinerea/features/trips/trip_repository.dart';
import 'package:itinerea/features/trips/trip_screen.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/failing_legs.dart';
import '../../support/test_app.dart';

/// A stop to create: a name, minutes, a fixed time and opening hours.
typedef _Plan = ({String name, int minutes, LocalTime? fixedAt, String? hours});

_Plan _stop(
  String name, {
  int minutes = 60,
  LocalTime? fixedAt,
  String? hours,
}) => (name: name, minutes: minutes, fixedAt: fixedAt, hours: hours);

void main() {
  late DataDatabase database;

  setUp(() => database = DataDatabase(NativeDatabase.memory()));
  tearDown(() => database.close());

  Future<TripRepository> trips() async =>
      TripRepository(await EntityStore.open(database));

  Future<StopRepository> stops() async =>
      StopRepository(await EntityStore.open(database));

  /// A trip of [days] days from [start] (none: without dates), with the
  /// stops given per day.
  Future<({EntityId trip, List<DaySummary> days})> createTrip({
    List<List<_Plan>> stopsPerDay = const [],
    LocalDate? start,
    int days = 2,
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
    for (final (index, plans) in stopsPerDay.indexed) {
      for (final plan in plans) {
        final slot = await stopRepository.addStop(
          tripId: trip,
          dayId: dayList[index].id,
          name: plan.name,
          durationMin: plan.minutes,
          place: plan.hours == null
              ? null
              : PlaceSnapshot(name: plan.name, openingHours: plan.hours),
        );
        if (plan.fixedAt case final time?) {
          final stop = (await stopRepository.stopsOfDay(dayList[index].id))
              .firstWhere((stop) => stop.slotId == slot);
          await stopRepository.setStartTime(stop.stopId, time);
        }
      }
    }
    return (trip: trip, days: dayList);
  }

  Future<void> openApp(
    WidgetTester tester, {
    Locale locale = const Locale('en'),
    LocalDate? today,
    LocalTime now = const LocalTime(9, 30),
    List<Override> overrides = const [],
  }) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await pumpItinerea(
      tester,
      database: database,
      systemLocale: locale,
      today: today,
      now: now,
      overrides: overrides,
    );
  }

  Future<void> openTrip(
    WidgetTester tester,
    EntityId trip, {
    Locale locale = const Locale('en'),
  }) async {
    await openApp(tester, locale: locale);
    await tapKey(tester, 'trip-${trip.value}');
    expect(find.byType(TripScreen), findsOneWidget);
  }

  Future<void> openDetails(WidgetTester tester, String name) async {
    await tester.tap(find.text(name).first);
    await tester.pumpAndSettle();
    expect(find.byType(StopDetailPanel), findsOneWidget);
  }

  Future<DayStop> stored(DaySummary day, String name) async =>
      (await (await stops()).stopsOfDay(day.id))
          .firstWhere((stop) => stop.name == name);

  /// The start shown in the row of [name].
  String startOf(WidgetTester tester, DayStop stop) => tester
      .widget<Text>(find.byKey(Key('stopStart-${stop.slotId.value}')))
      .data!;

  /// Chooses [hour]:[minute] in the open time picker, typing it.
  Future<void> pickTime(WidgetTester tester, int hour, int minute) async {
    await tester.tap(find.byIcon(Icons.keyboard_outlined));
    await tester.pumpAndSettle();
    final fields = find.byType(TextFormField);
    await tester.enterText(fields.at(0), '$hour');
    await tester.enterText(fields.at(1), '$minute'.padLeft(2, '0'));
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
  }

  group('times of a day', () {
    testWidgets('each stop starts when the one before ends', (tester) async {
      final trip = await createTrip(
        stopsPerDay: [
          [_stop('Uffizi'), _stop('Pranzo', minutes: 90), _stop('Duomo')],
        ],
      );
      await openTrip(tester, trip.trip);

      final day = trip.days.first;
      expect(startOf(tester, await stored(day, 'Uffizi')), '9:00 AM');
      expect(startOf(tester, await stored(day, 'Pranzo')), '10:00 AM');
      expect(startOf(tester, await stored(day, 'Duomo')), '11:30 AM');
      // Honest about what the times count (T4): the legs have no duration.
      expect(
        find.text('2 legs have no duration: the times leave them out'),
        findsOneWidget,
      );
      expect(find.text('Starts at 9:00 AM'), findsOneWidget);
    });

    testWidgets('the start of the day moves every time', (tester) async {
      final trip = await createTrip(
        stopsPerDay: [
          [_stop('Uffizi'), _stop('Duomo')],
        ],
      );
      await openTrip(tester, trip.trip, locale: const Locale('it'));

      await tapKey(tester, 'dayMenu');
      await tapKey(tester, 'dayChangeStart');
      await pickTime(tester, 8, 30);

      final day = trip.days.first;
      expect(
        (await (await trips()).days(trip.trip)).first.startTime,
        const LocalTime(8, 30),
      );
      expect(startOf(tester, await stored(day, 'Uffizi')), '08:30');
      expect(startOf(tester, await stored(day, 'Duomo')), '09:30');
      expect(find.text('Inizia alle 08:30'), findsOneWidget);
    });

    testWidgets('the lock fixes the time and unfixes it', (tester) async {
      final trip = await createTrip(
        stopsPerDay: [
          [_stop('Uffizi'), _stop('Duomo')],
        ],
      );
      await openTrip(tester, trip.trip);
      final day = trip.days.first;

      await openDetails(tester, 'Duomo');
      await tapKey(tester, 'stopTimeLock');
      var duomo = await stored(day, 'Duomo');
      expect(duomo.timeFixed, isTrue);
      expect(duomo.startTime, const LocalTime(10, 0));
      expect(
        find.descendant(
          of: find.byKey(Key('stop-${duomo.slotId.value}')),
          matching: find.byIcon(Icons.lock_rounded),
        ),
        findsOneWidget,
      );

      await tapKey(tester, 'stopTimeLock');
      duomo = await stored(day, 'Duomo');
      expect(duomo.timeFixed, isFalse);
      expect(duomo.startTime, isNull);
    });

    testWidgets('the lock fixes a time after midnight too', (tester) async {
      final trip = await createTrip(
        stopsPerDay: [
          [_stop('Uffizi'), _stop('Duomo')],
        ],
      );
      final day = trip.days.first;
      await (await trips()).setDayStart(day.id, const LocalTime(23, 30));
      await openTrip(tester, trip.trip);

      await openDetails(tester, 'Duomo');
      await tapKey(tester, 'stopTimeLock');

      final duomo = await stored(day, 'Duomo');
      expect(duomo.timeFixed, isTrue);
      expect(duomo.startTime, const LocalTime(0, 30));
      // Still the night after the day start, not the start of the day.
      expect(startOf(tester, duomo), '12:30 AM (+1)');
    });

    testWidgets('two days after, the times show (+2)', (tester) async {
      final trip = await createTrip(
        stopsPerDay: [
          [
            _stop('Uffizi', minutes: 24 * 60),
            _stop('Duomo', minutes: 24 * 60),
            _stop('Siena'),
          ],
        ],
      );
      final day = trip.days.first;
      await (await trips()).setDayStart(day.id, const LocalTime(23, 0));
      await openTrip(tester, trip.trip);

      final siena = await stored(day, 'Siena');
      expect(startOf(tester, await stored(day, 'Duomo')), '11:00 PM (+1)');
      expect(startOf(tester, siena), '11:00 PM (+2)');
      expect(
        tester
            .widget<Text>(find.byKey(Key('stopStart-${siena.slotId.value}')))
            .semanticsLabel,
        '11:00 PM, 2 days later',
      );
    });

    for (final (locale, texts) in [
      (
        const Locale('en'),
        [
          ('11:59 PM', '11:59 PM'),
          ('12:00 AM (+1)', '12:00 AM, the next day'),
          ('11:59 PM (+1)', '11:59 PM, the next day'),
          ('12:00 AM (+2)', '12:00 AM, 2 days later'),
          ('1:30 AM (+3)', '1:30 AM, 3 days later'),
        ],
      ),
      (
        const Locale('it'),
        [
          ('23:59', '23:59'),
          ('00:00 (+1)', '00:00 del giorno dopo'),
          ('23:59 (+1)', '23:59 del giorno dopo'),
          ('00:00 (+2)', '00:00, 2 giorni dopo'),
          ('01:30 (+3)', '01:30, 3 giorni dopo'),
        ],
      ),
    ]) {
      testWidgets(
        'the days after midnight change at 24 and 48 hours ($locale)',
        (tester) async {
          await openApp(tester, locale: locale);
          final context = tester.element(find.byType(Scaffold));

          expect([
            for (final minutes in [1439, 1440, 2879, 2880, 4410])
              (
                formatClock(context, minutes),
                formatClock(context, minutes, spoken: true),
              ),
          ], texts);
        },
      );
    }

    testWidgets('a time chosen by hand fixes the stop and leaves free time', (
      tester,
    ) async {
      final trip = await createTrip(
        stopsPerDay: [
          [_stop('Uffizi'), _stop('Duomo')],
        ],
      );
      await openTrip(tester, trip.trip, locale: const Locale('it'));
      final day = trip.days.first;

      await openDetails(tester, 'Duomo');
      await tapKey(tester, 'stopTime');
      await pickTime(tester, 11, 15);

      final duomo = await stored(day, 'Duomo');
      expect(duomo.startTime, const LocalTime(11, 15));
      expect(duomo.timeFixed, isTrue);
      expect(find.text('Tempo libero: 1 h 15 min'), findsOneWidget);
    });

    testWidgets('a skipped stop takes no time', (tester) async {
      final trip = await createTrip(
        stopsPerDay: [
          [_stop('Uffizi'), _stop('Duomo')],
        ],
      );
      await openTrip(tester, trip.trip);
      final day = trip.days.first;

      await openDetails(tester, 'Uffizi');
      await tapKey(tester, 'stopStatus-skipped');
      await tapKey(tester, 'closeStopDetail');

      expect(startOf(tester, await stored(day, 'Duomo')), '9:00 AM');
      final uffizi = await stored(day, 'Uffizi');
      expect(find.byKey(Key('stopStart-${uffizi.slotId.value}')), findsNothing);
    });

    testWidgets('moving a stop to another day updates both days', (
      tester,
    ) async {
      final trip = await createTrip(
        stopsPerDay: [
          [_stop('Uffizi'), _stop('Duomo')],
          [_stop('Siena')],
        ],
      );
      await openTrip(tester, trip.trip);

      await openDetails(tester, 'Uffizi');
      await tapKey(tester, 'stopMove');
      await tapKey(tester, 'moveToDay-2');

      expect(
        startOf(tester, await stored(trip.days.first, 'Duomo')),
        '9:00 AM',
      );
      await tapKey(tester, 'day-2');
      expect(
        startOf(tester, await stored(trip.days.last, 'Uffizi')),
        '10:00 AM',
      );
    });
  });

  group('warnings', () {
    testWidgets('a fixed stop that cannot be reached in time', (tester) async {
      final trip = await createTrip(
        start: LocalDate(2026, 12, 8),
        stopsPerDay: [
          [
            _stop('Uffizi', minutes: 420),
            _stop('Cena', fixedAt: const LocalTime(15, 0)),
          ],
        ],
      );
      await openTrip(tester, trip.trip);

      const late = 'You may not make it by 3:00 PM';
      expect(find.text(late), findsOneWidget);
      await openDetails(tester, 'Cena');
      // In the day and on the stop (F1.3).
      expect(find.text(late), findsNWidgets(2));
    });

    testWidgets('opening hours: closed on arrival, or all day', (tester) async {
      // 8 December 2026 is a Tuesday.
      final trip = await createTrip(
        start: LocalDate(2026, 12, 8),
        stopsPerDay: [
          [
            _stop('Bargello', hours: 'Mo-Su 10:00-18:00'),
            _stop('Uffizi', hours: 'We-Su 08:15-18:30; Tu off'),
          ],
        ],
      );
      await openTrip(tester, trip.trip);

      expect(
        find.text('You arrive at 9:00 AM, but it opens at 10:00 AM'),
        findsOneWidget,
      );
      expect(find.text('It is closed on this day'), findsOneWidget);
    });

    testWidgets('hours that cannot be read: not verified, no warning', (
      tester,
    ) async {
      final trip = await createTrip(
        start: LocalDate(2026, 12, 8),
        stopsPerDay: [
          [_stop('Bottega', hours: 'by appointment')],
        ],
      );
      await openTrip(tester, trip.trip);

      expect(find.byIcon(Icons.warning_amber_rounded), findsNothing);
      await openDetails(tester, 'Bottega');
      expect(
        find.text('Not verified: no closing warnings for these hours'),
        findsOneWidget,
      );
    });

    testWidgets('without dates the hours wait for the dates', (tester) async {
      final trip = await createTrip(
        stopsPerDay: [
          [_stop('Uffizi', hours: 'Tu off')],
        ],
      );
      await openTrip(tester, trip.trip);

      expect(find.byIcon(Icons.warning_amber_rounded), findsNothing);
      await openDetails(tester, 'Uffizi');
      expect(
        find.text('Set the dates of the trip to check them'),
        findsOneWidget,
      );
    });
  });

  group('the card of today', () {
    // The trip runs from 9 to 11 March 2026; today is the 10th, day 2.
    Future<EntityId> tripInProgress() async => (await createTrip(
      start: LocalDate(2026, 3, 9),
      days: 3,
      stopsPerDay: [
        [],
        [_stop('Uffizi'), _stop('Duomo', hours: 'Mo-Su 08:00-09:30')],
      ],
    )).trip;

    testWidgets('shows the next stop and the warnings of today', (
      tester,
    ) async {
      final trip = await tripInProgress();
      await openApp(
        tester,
        today: LocalDate(2026, 3, 10),
        now: const LocalTime(8, 30),
      );

      expect(find.text('Today'), findsOneWidget);
      expect(find.text('Toscana, day 2'), findsOneWidget);
      expect(find.text('Uffizi at 9:00 AM, in 30 min'), findsOneWidget);
      expect(
        find.text('Duomo: You arrive at 10:00 AM, but it closes at 9:30 AM'),
        findsOneWidget,
      );
      expect(find.byKey(Key('today-${trip.value}')), findsOneWidget);
    });

    testWidgets('a stop in progress, and one tap opens today', (tester) async {
      final trip = await tripInProgress();
      await openApp(
        tester,
        today: LocalDate(2026, 3, 10),
        now: const LocalTime(9, 15),
      );

      expect(find.text('Uffizi, since 9:00 AM'), findsOneWidget);
      await tapKey(tester, 'today-${trip.value}');

      expect(find.byType(TripScreen), findsOneWidget);
      expect(
        tester.widget<Text>(find.byKey(const Key('dayTitle'))).data,
        'Day 2 · Tue, Mar 10',
      );
    });

    testWidgets('shows a departure that may be missed', (tester) async {
      final (:trip, :days) = await createTrip(
        start: LocalDate(2026, 3, 9),
        days: 3,
        stopsPerDay: [
          [],
          [_stop('Uffizi'), _stop('Pisa')],
        ],
      );
      final store = await EntityStore.open(database);
      final legs = LegRepository(store);
      final today = days[1].id;
      Future<DayLeg> leg() async => (await legs.legsOfDay(
        today,
        await StopRepository(store).stopsOfDay(today),
      )).single;
      await legs.setDuration(
        tripId: trip,
        dayId: today,
        leg: await leg(),
        mode: LegMode.train,
        minutes: 60,
      );
      await legs.setDepartureTime(await leg(), const LocalTime(9, 30));
      await openApp(
        tester,
        today: LocalDate(2026, 3, 10),
        now: const LocalTime(8, 30),
      );

      expect(
        find.text('Uffizi → Pisa: You may miss the 9:30 AM departure'),
        findsOneWidget,
      );
    });

    testWidgets('leaves out the legs it cannot read, and says so', (
      tester,
    ) async {
      await tripInProgress();
      await openApp(
        tester,
        today: LocalDate(2026, 3, 10),
        now: const LocalTime(8, 30),
        overrides: [failingLegs(reads: true)],
      );

      expect(find.text('Uffizi at 9:00 AM, in 30 min'), findsOneWidget);
      expect(
        find.text('The legs cannot be read: the times leave them out'),
        findsOneWidget,
      );
      expect(find.textContaining('no duration'), findsNothing);
    });

    testWidgets('says the legs cannot be read also with no more stops', (
      tester,
    ) async {
      await tripInProgress();
      await openApp(
        tester,
        today: LocalDate(2026, 3, 10),
        now: const LocalTime(12, 0),
        overrides: [failingLegs(reads: true)],
      );

      // "No more stops" also comes from the times.
      expect(find.text('No more stops today'), findsOneWidget);
      expect(
        find.text('The legs cannot be read: the times leave them out'),
        findsOneWidget,
      );
    });

    testWidgets('says when the stops of today cannot be read', (tester) async {
      await tripInProgress();
      await openApp(
        tester,
        today: LocalDate(2026, 3, 10),
        now: const LocalTime(8, 30),
        overrides: [
          // An error, not an exception: Riverpod does not try it again.
          dayStopsProvider.overrideWith(
            (ref, dayId) async => throw StateError('The stops cannot be read'),
          ),
        ],
      );

      expect(find.text('Today'), findsOneWidget);
      expect(
        find.text('The app could not open its data on this device.'),
        findsOneWidget,
      );
    });

    testWidgets('no card for a trip that is not in progress', (tester) async {
      await tripInProgress();
      await openApp(tester, today: LocalDate(2026, 4, 1));

      expect(find.text('Today'), findsNothing);
    });
  });
}
