// SPDX-License-Identifier: GPL-3.0-or-later

// The start of a trip, moved in "Dates" and in "New trip" (F1.1). The CI
// runs this file in the time zone of Rome too, for the clock changes.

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

  /// Opens "Dates" of a trip of [days] days from [start], with a stop in the
  /// first and in the last one.
  Future<({EntityId trip, EntityId lastDay})> openDates(
    WidgetTester tester, {
    required LocalDate start,
    int days = 2,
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
    for (final day in {all.first.id, all.last.id}) {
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

  Finder shownEnd(String text) => find.descendant(
    of: find.byKey(const Key('tripEndDate')),
    matching: find.text(text),
  );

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

  for (final (start, end) in [
    (LocalDate(2026, 3, 12), 'Sat, Mar 14, 2026'),
    (LocalDate(2026, 3, 16), 'Mon, Mar 16, 2026'),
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
