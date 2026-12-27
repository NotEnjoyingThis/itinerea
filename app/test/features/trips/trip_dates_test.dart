// SPDX-License-Identifier: GPL-3.0-or-later

// The dates and the length of a trip, in "Dates" and in "New trip" (F1.1).
// The CI runs this file in the time zone of Rome too, for the clock changes.

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:itinerea/core/database/data_database.dart';
import 'package:itinerea/core/database/entity_store.dart';
import 'package:itinerea/core/models/ids.dart';
import 'package:itinerea/core/models/time.dart';
import 'package:itinerea/core/models/trip.dart';
import 'package:itinerea/features/day/stop_repository.dart';
import 'package:itinerea/features/trips/trip_plan.dart';
import 'package:itinerea/features/trips/trip_repository.dart';
import 'package:itinerea/features/trips/trip_screen.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/test_app.dart';

void main() {
  late DataDatabase database;

  setUp(() => database = DataDatabase(NativeDatabase.memory()));
  tearDown(() => database.close());

  Future<TripRepository> trips() async =>
      TripRepository(await EntityStore.open(database));

  /// Opens "Dates" of a trip of [days] days from [start], or without dates,
  /// with a stop in the first and in the last one, or in all.
  Future<({EntityId trip, EntityId lastDay})> openDates(
    WidgetTester tester, {
    required LocalDate? start,
    int days = 2,
    bool stopsInAll = false,
  }) async {
    final repository = await trips();
    final trip = await repository.createTrip(
      TripDraft(
        type: SegmentType.itinerary,
        name: 'Toscana',
        startDate: start,
        dayCount: days,
        timezone: 'Europe/Rome',
        currency: 'EUR',
      ),
    );
    final all = await repository.days(trip);
    final stops = StopRepository(await EntityStore.open(database));
    for (final day in {
      all.first.id,
      if (stopsInAll) ...all.map((day) => day.id),
      all.last.id,
    }) {
      await stops.addStop(tripId: trip, dayId: day, name: 'Uffizi');
    }
    await pumpItinerea(tester, database: database);
    await tapKey(tester, 'trip-${trip.value}');
    await tapKey(tester, 'tripMenu');
    await tapKey(tester, 'tripEditDates');
    return (trip: trip, lastDay: all.last.id);
  }

  /// Writes [date] in the calendar of the start.
  Future<void> writeStart(WidgetTester tester, LocalDate date) async {
    await tapKey(tester, 'tripStartDate');
    await tester.tap(find.byIcon(Icons.edit_outlined));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.descendant(
        of: find.byType(DatePickerDialog),
        matching: find.byType(TextField),
      ),
      '${date.month}/${date.day}/${date.year}',
    );
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(find.byType(DatePickerDialog), findsNothing);
  }

  /// Chooses the day [day] of the month shown in the calendar of the end.
  Future<void> pickEnd(WidgetTester tester, int day) async {
    await tapKey(tester, 'tripEndDate');
    await tester.tap(find.text('$day'));
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
  }

  Finder shownEnd(String text) => find.descendant(
    of: find.byKey(const Key('tripEndDate')),
    matching: find.text(text),
  );

  /// The length written under the dates, or between "−" and "+".
  String shownLength(WidgetTester tester) =>
      tester.widget<Text>(find.byKey(const Key('tripLength'))).data!;

  Future<void> choose(WidgetTester tester, String mode) async {
    await tester.tap(find.text(mode));
    await tester.pumpAndSettle();
  }

  const withDates = 'With dates';
  const onlyNumber = 'Number of days only';

  /// Opens the dates of "New trip".
  Future<void> openNewTrip(WidgetTester tester) async {
    await pumpItinerea(tester, database: database);
    await tapKey(tester, 'createFirstTrip');
    await tapKey(tester, 'newTripNext');
  }

  group('a start moved in "Dates" takes the end with it, and no day goes:', () {
    for (final (what, days, start, moved, end) in [
      (
        'later',
        2,
        LocalDate(2024, 6, 1),
        LocalDate(2024, 6, 8),
        'Sun, Jun 9, 2024',
      ),
      (
        'earlier',
        2,
        LocalDate(2037, 6, 15),
        LocalDate(2037, 6, 8),
        'Tue, Jun 9, 2037',
      ),
      (
        'by one day, inside the trip',
        4,
        LocalDate(2026, 5, 4),
        LocalDate(2026, 5, 5),
        'Fri, May 8, 2026',
      ),
      (
        'a trip of 1 day',
        1,
        LocalDate(2026, 5, 11),
        LocalDate(2026, 5, 4),
        'Mon, May 4, 2026',
      ),
      (
        'a trip of 365 days',
        365,
        LocalDate(2026, 5, 4),
        LocalDate(2026, 5, 11),
        'Mon, May 10, 2027',
      ),
      (
        'onto 29 February',
        3,
        LocalDate(2028, 2, 10),
        LocalDate(2028, 2, 28),
        'Wed, Mar 1, 2028',
      ),
      (
        '365 days that end on 29 February',
        365,
        LocalDate(2027, 3, 1),
        LocalDate(2027, 3, 2),
        'Tue, Feb 29, 2028',
      ),
      (
        'away from 29 February',
        3,
        LocalDate(2028, 2, 28),
        LocalDate(2027, 2, 27),
        'Mon, Mar 1, 2027',
      ),
      (
        'onto the clock going forward',
        3,
        LocalDate(2027, 3, 20),
        LocalDate(2027, 3, 27),
        'Mon, Mar 29, 2027',
      ),
      (
        'onto the clock going back',
        3,
        LocalDate(2027, 10, 23),
        LocalDate(2027, 10, 30),
        'Mon, Nov 1, 2027',
      ),
    ]) {
      testWidgets(what, (tester) async {
        final made = await openDates(tester, start: start, days: days);
        await writeStart(tester, moved);

        expect(shownEnd(end), findsOneWidget);
        expect(find.text(days == 1 ? '1 day' : '$days days'), findsOneWidget);
        // Saved at once: nothing to ask about the stops.
        await tapKey(tester, 'datesSave');
        expect(find.byType(AlertDialog), findsNothing);
        expect(find.byType(TripScreen), findsOneWidget);
        final saved = await (await trips()).days(made.trip);
        expect(saved, hasLength(days));
        expect(saved.first.date, moved);
        expect(saved.last.id, made.lastDay);
        final stops = StopRepository(await EntityStore.open(database));
        expect(await stops.stopsOfDay(made.lastDay), hasLength(1));
      });
    }
  });

  testWidgets('a start moved in "New trip" takes the end with it; before an '
      'end is chosen it is the same day', (tester) async {
    await pumpItinerea(tester, database: database);
    await tapKey(tester, 'createFirstTrip');
    await tapKey(tester, 'newTripNext');
    await writeStart(tester, LocalDate(2026, 3, 12));
    expect(shownEnd('Thu, Mar 12, 2026'), findsOneWidget);

    await tapKey(tester, 'tripEndDate');
    await tester.tap(find.text('14'));
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(find.text('3 days'), findsOneWidget);
    await writeStart(tester, LocalDate(2026, 3, 20));
    expect(shownEnd('Sun, Mar 22, 2026'), findsOneWidget);
    await writeStart(tester, LocalDate(2026, 3, 11));
    expect(shownEnd('Fri, Mar 13, 2026'), findsOneWidget);
    expect(find.text('3 days'), findsOneWidget);
  });

  group('a trip with only a number of days keeps it when the start is '
      'chosen, and no day goes:', () {
    for (final (days, length, end) in [
      (1, '1 day', 'Fri, Mar 20, 2026'),
      (5, '5 days', 'Tue, Mar 24, 2026'),
      (365, '365 days', 'Fri, Mar 19, 2027'),
    ]) {
      testWidgets(length, (tester) async {
        final made = await openDates(
          tester,
          start: null,
          days: days,
          stopsInAll: days == 5,
        );
        final before = await (await trips()).days(made.trip);
        await choose(tester, withDates);
        await writeStart(tester, LocalDate(2026, 3, 20));
        expect(shownEnd(end), findsOneWidget);
        expect(shownLength(tester), length);

        await tapKey(tester, 'datesSave');
        expect(find.byType(AlertDialog), findsNothing);
        expect(find.byType(TripScreen), findsOneWidget);
        final saved = await (await trips()).days(made.trip);
        expect(
          [for (final day in saved) (day.id, day.date)],
          [
            for (final (index, day) in before.indexed)
              (day.id, LocalDate(2026, 3, 20).addDays(index)),
          ],
        );
        final stops = StopRepository(await EntityStore.open(database));
        for (final day in days == 5 ? saved : [saved.first, saved.last]) {
          expect(await stops.stopsOfDay(day.id), hasLength(1));
        }
      });
    }
  });

  group('the number of days in "New trip":', () {
    testWidgets('chosen, the end follows it, and the trip has those days', (
      tester,
    ) async {
      await openNewTrip(tester);
      await tester.enterText(find.byKey(const Key('tripName')), 'Sicily');
      await choose(tester, onlyNumber);
      await tapKey(tester, 'moreDays');
      await tapKey(tester, 'moreDays');
      await choose(tester, withDates);
      await writeStart(tester, LocalDate(2026, 3, 12));
      expect(shownEnd('Mon, Mar 16, 2026'), findsOneWidget);
      expect(shownLength(tester), '5 days');

      await tapKey(tester, 'newTripNext');
      await tapKey(tester, 'newTripCreate');
      final trip = (await (await trips()).trips()).single;
      final days = await (await trips()).days(trip.id);
      expect(days.map((day) => day.date), [
        for (var day = 12; day <= 16; day++) LocalDate(2026, 3, day),
      ]);
    });

    testWidgets('3, chosen with "+" and "−", is a choice too', (tester) async {
      await openNewTrip(tester);
      await choose(tester, onlyNumber);
      await tapKey(tester, 'moreDays');
      await tapKey(tester, 'fewerDays');
      await choose(tester, withDates);
      await writeStart(tester, LocalDate(2026, 3, 12));
      expect(shownLength(tester), '3 days');
    });

    testWidgets('not chosen, only seen: the end is the same day', (
      tester,
    ) async {
      await openNewTrip(tester);
      await choose(tester, onlyNumber);
      expect(shownLength(tester), '3 days');
      await choose(tester, withDates);
      await writeStart(tester, LocalDate(2026, 3, 12));
      expect(shownEnd('Thu, Mar 12, 2026'), findsOneWidget);
      // The length shown stays also as a number.
      await choose(tester, onlyNumber);
      expect(shownLength(tester), '1 day');
    });

    testWidgets('an end chosen after it wins, also before the start', (
      tester,
    ) async {
      await openNewTrip(tester);
      await choose(tester, onlyNumber);
      await tapKey(tester, 'moreDays');
      await tapKey(tester, 'moreDays');
      await choose(tester, withDates);
      await pickEnd(tester, 14);
      // Also after a look at the number.
      await choose(tester, onlyNumber);
      await choose(tester, withDates);
      await writeStart(tester, LocalDate(2026, 3, 11));
      expect(shownEnd('Sat, Mar 14, 2026'), findsOneWidget);
      expect(shownLength(tester), '4 days');
      await choose(tester, onlyNumber);
      expect(shownLength(tester), '4 days');
    });

    testWidgets('counts if the trip cannot end on the day chosen', (
      tester,
    ) async {
      await openNewTrip(tester);
      await choose(tester, onlyNumber);
      await tapKey(tester, 'moreDays');
      await tapKey(tester, 'moreDays');
      await choose(tester, withDates);
      await pickEnd(tester, 14);
      await writeStart(tester, LocalDate(2026, 3, 16));
      expect(shownEnd('Fri, Mar 20, 2026'), findsOneWidget);
    });

    testWidgets('chosen after an end without a start, it wins', (tester) async {
      await openNewTrip(tester);
      await pickEnd(tester, 14);
      await choose(tester, onlyNumber);
      expect(shownLength(tester), '3 days');
      await tapKey(tester, 'moreDays');
      await choose(tester, withDates);
      await writeStart(tester, LocalDate(2026, 3, 12));
      expect(shownEnd('Sun, Mar 15, 2026'), findsOneWidget);
      expect(shownLength(tester), '4 days');
    });
  });

  group('from the dates to the number of days and back the length stays:', () {
    testWidgets('the end follows a number changed, also saved', (tester) async {
      final made = await openDates(
        tester,
        start: LocalDate(2026, 5, 4),
        days: 3,
      );
      await choose(tester, onlyNumber);
      expect(shownLength(tester), '3 days');
      await tapKey(tester, 'moreDays');
      await tapKey(tester, 'moreDays');
      await choose(tester, withDates);
      expect(shownEnd('Fri, May 8, 2026'), findsOneWidget);
      expect(shownLength(tester), '5 days');

      await tapKey(tester, 'datesSave');
      final saved = await (await trips()).days(made.trip);
      expect(saved, hasLength(5));
      expect(saved.first.date, LocalDate(2026, 5, 4));
      expect(saved.last.date, LocalDate(2026, 5, 8));
    });

    testWidgets('the number follows an end moved, also saved', (tester) async {
      final made = await openDates(
        tester,
        start: LocalDate(2026, 5, 4),
        days: 3,
      );
      await pickEnd(tester, 10);
      expect(shownLength(tester), '7 days');
      await choose(tester, onlyNumber);
      expect(shownLength(tester), '7 days');

      await tapKey(tester, 'datesSave');
      final saved = await (await trips()).days(made.trip);
      expect(saved, hasLength(7));
      expect(saved.map((day) => day.date).toSet(), {null});
    });

    testWidgets('an end chosen after the number wins', (tester) async {
      await openDates(tester, start: null, days: 5);
      await choose(tester, withDates);
      await writeStart(tester, LocalDate(2026, 3, 20));
      await pickEnd(tester, 21);
      expect(shownLength(tester), '2 days');
      await writeStart(tester, LocalDate(2026, 3, 25));
      expect(shownEnd('Thu, Mar 26, 2026'), findsOneWidget);
      await choose(tester, onlyNumber);
      expect(shownLength(tester), '2 days');
      await choose(tester, withDates);
      expect(shownEnd('Thu, Mar 26, 2026'), findsOneWidget);
    });
  });

  for (final (start, end) in [
    (LocalDate(2026, 3, 12), 'Sat, Mar 14, 2026'),
    (LocalDate(2026, 3, 16), 'Mon, Mar 16, 2026'),
    // 365 days, the longest trip, and one more.
    (LocalDate(2025, 3, 15), 'Sat, Mar 14, 2026'),
    (LocalDate(2025, 3, 14), 'Fri, Mar 14, 2025'),
  ]) {
    testWidgets('an end chosen first stays if the trip can end there: from '
        '${start.toIso()}', (tester) async {
      await pumpItinerea(tester, database: database);
      await tapKey(tester, 'createFirstTrip');
      await tapKey(tester, 'newTripNext');
      await tapKey(tester, 'tripEndDate');
      await tester.tap(find.text('14'));
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      await writeStart(tester, start);
      expect(shownEnd(end), findsOneWidget);
    });
  }

  testWidgets('with only an end "New trip" does not go on, and says what is '
      'missing', (tester) async {
    await openNewTrip(tester);
    await tester.enterText(find.byKey(const Key('tripName')), 'Sicily');
    await pickEnd(tester, 14);
    await tapKey(tester, 'newTripNext');
    expect(find.text('Choose the first day'), findsOneWidget);
    expect(find.byKey(const Key('newTripCreate')), findsNothing);
    expect(shownEnd('Sat, Mar 14, 2026'), findsOneWidget);
  });

  testWidgets('with only an end "Dates" saves nothing, and says what is '
      'missing', (tester) async {
    final made = await openDates(tester, start: null, days: 5);
    await choose(tester, withDates);
    await pickEnd(tester, 14);
    await tapKey(tester, 'datesSave');
    expect(find.text('Choose the first day'), findsOneWidget);
    expect(find.byType(TripScreen), findsNothing);
    expect(await (await trips()).days(made.trip), hasLength(5));

    await writeStart(tester, LocalDate(2026, 3, 12));
    expect(find.text('Choose the first day'), findsNothing);
    expect(shownLength(tester), '3 days');
  });

  group('the calendar of the start goes from a year before to ten years after '
      'today and the date of the trip:', () {
    Future<(DateTime, DateTime)> limits(WidgetTester tester) async {
      await tapKey(tester, 'tripStartDate');
      final dialog = tester.widget<DatePickerDialog>(
        find.byType(DatePickerDialog),
      );
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      return (dialog.firstDate, dialog.lastDate);
    }

    // "Today" is 10 March 2026 in these tests. A year is 365 days.
    final yearAgo = DateTime(2025, 3, 10);
    final tenYearsAhead = DateTime(2036, 3, 7);
    for (final (which, start, first, last) in [
      (
        'of long ago',
        LocalDate(2024, 6, 1),
        DateTime(2023, 6, 2),
        tenYearsAhead,
      ),
      ('of today', LocalDate(2026, 3, 10), yearAgo, tenYearsAhead),
      ('far ahead', LocalDate(2037, 6, 15), yearAgo, DateTime(2047, 6, 13)),
    ]) {
      testWidgets('a trip $which, also after another date is chosen', (
        tester,
      ) async {
        await openDates(tester, start: start);
        expect(await limits(tester), (first, last));
        await writeStart(tester, LocalDate(2026, 3, 12));
        expect(await limits(tester), (first, last));
        await writeStart(tester, start);
      });
    }

    testWidgets('a new trip', (tester) async {
      await pumpItinerea(tester, database: database);
      await tapKey(tester, 'createFirstTrip');
      await tapKey(tester, 'newTripNext');
      expect(await limits(tester), (yearAgo, tenYearsAhead));
      await writeStart(tester, LocalDate(2030, 3, 12));
      expect(await limits(tester), (yearAgo, tenYearsAhead));
    });
  });
}
