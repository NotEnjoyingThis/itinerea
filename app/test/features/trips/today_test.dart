// SPDX-License-Identifier: GPL-3.0-or-later

// Which day is today (PRD 7.4), for the card, the groups of the home screen
// and "Open in a navigation app" (F1.12), when the phone and the days are in
// different time zones; and the card that follows the clock. The whole app
// on a database in memory, with a clock the tests move.

import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:itinerea/core/database/data_database.dart';
import 'package:itinerea/core/database/entity_store.dart';
import 'package:itinerea/core/models/ids.dart';
import 'package:itinerea/core/models/place.dart';
import 'package:itinerea/core/models/stop.dart';
import 'package:itinerea/core/models/time.dart';
import 'package:itinerea/core/models/trip.dart';
import 'package:itinerea/features/day/stop_repository.dart';
import 'package:itinerea/features/navigate/navigator_sheet.dart';
import 'package:itinerea/features/trips/trip_plan.dart';
import 'package:itinerea/features/trips/trip_repository.dart';
import 'package:itinerea/features/trips/trips_home_screen.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/test_app.dart';

const _rome = 'Europe/Rome';
const _tokyo = 'Asia/Tokyo';
const _honolulu = 'Pacific/Honolulu';

/// A day to create: its time zone and its stops of an hour, from 9:00. The
/// ones whose name starts with "✓" are visited.
typedef _Day = (String timezone, List<String> stops);

void main() {
  late DataDatabase database;
  late DateTime now;
  late int reads;

  setUp(() {
    database = DataDatabase(NativeDatabase.memory());
    reads = 0;
  });
  tearDown(() => database.close());

  Future<EntityId> createTrip(
    LocalDate start,
    List<_Day> plans, {
    String name = 'Viaggio',
  }) async {
    final store = await EntityStore.open(database);
    final trips = TripRepository(store);
    final id = await trips.createTrip(
      TripDraft(
        type: SegmentType.itinerary,
        name: name,
        dayCount: plans.length,
        startDate: start,
        timezone: _rome,
        currency: 'EUR',
      ),
    );
    final stops = StopRepository(store);
    for (final (index, day) in (await trips.days(id)).indexed) {
      final (timezone, names) = plans[index];
      await trips.setDayTimezone(day.id, timezone);
      for (final (index, name) in names.indexed) {
        await stops.addStop(
          tripId: id,
          dayId: day.id,
          name: name,
          durationMin: 60,
          place: PlaceSnapshot(
            name: name,
            coordinates: Coordinates(lat: 43.7 + index * 0.004, lon: 11.25),
          ),
        );
        if (name.startsWith('✓')) {
          await stops.setStatus(
            (await stops.stopsOfDay(day.id)).last.stopId,
            StopStatus.visited,
          );
        }
      }
    }
    return id;
  }

  Future<void> openApp(
    WidgetTester tester, {
    String phone = _rome,
    Locale locale = const Locale('en'),
  }) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await pumpItinerea(
      tester,
      database: database,
      deviceTimezone: phone,
      systemLocale: locale,
      clock: () {
        reads++;
        return now;
      },
    );
  }

  /// What the card says: its title, the day of the trip and the next stop.
  List<String?> card(WidgetTester tester) => [
    for (final text
        in tester
            .widgetList<Text>(
              find.descendant(
                of: find.byType(Card, skipOffstage: false),
                matching: find.byType(Text, skipOffstage: false),
                skipOffstage: false,
              ),
            )
            .take(3))
      text.data,
  ];

  String next(WidgetTester tester) => tester
      .widget<Text>(find.byKey(const Key('todayNext'), skipOffstage: false))
      .data!;

  /// Goes on for [time], with the clock.
  Future<void> wait(WidgetTester tester, Duration time) async {
    now = now.add(time);
    await tester.pump(time);
    await tester.pump();
  }

  group('which day is today', () {
    testWidgets('the phone is behind the day', (tester) async {
      await createTrip(LocalDate(2027, 3, 11), [
        (_tokyo, ['Asakusa']),
        (_tokyo, ['Shibuya']),
      ]);
      // In Tokyo it is 7:00 of the 12th.
      now = clockAt(_rome, DateTime(2027, 3, 11, 23));
      await openApp(tester);

      expect(card(tester), [
        'Today',
        'Viaggio, day 2',
        'Shibuya at 9:00 AM, in 2 h',
      ]);
    });

    testWidgets('the phone is ahead of the day', (tester) async {
      await createTrip(LocalDate(2027, 3, 11), [
        (_rome, ['Uffizi']),
        (_rome, ['Duomo']),
      ]);
      // Rome: 7:00 PM of the 11th; the phone is already on the 12th.
      now = clockAt(_rome, DateTime(2027, 3, 11, 19));
      await openApp(tester, phone: _tokyo);
      expect(card(tester), ['Today', 'Viaggio, day 1', 'No more stops today']);
    });

    for (final (phone, day, stop) in [
      (_honolulu, 1, 'Waikiki, since 10:00 AM'),
      (_tokyo, 2, 'Shibuya at 9:00 AM, in 3 h 30 min'),
      // Its date is the one of the first day.
      (_rome, 1, 'Waikiki, since 10:00 AM'),
    ]) {
      testWidgets('two days are today, with the phone in $phone', (
        tester,
      ) async {
        await createTrip(LocalDate(2027, 3, 12), [
          (_honolulu, ['Pearl Harbor', 'Waikiki']),
          (_tokyo, ['Shibuya']),
        ]);
        // 5:30 AM of the 13th in Tokyo.
        now = clockAt(_honolulu, DateTime(2027, 3, 12, 10, 30));
        await openApp(tester, phone: phone);

        expect(card(tester), ['Today', 'Viaggio, day $day', stop]);
      });
    }

    testWidgets('two days are today, and the phone is on neither date', (
      tester,
    ) async {
      await createTrip(LocalDate(2027, 3, 12), [
        (_rome, ['Uffizi']),
        ('Pacific/Kiritimati', ['Aeon Field']),
      ]);
      // 11:30 AM of the 12th in Rome, 0:30 AM of the 13th in Kiritimati,
      // 11:30 PM of the 11th for the phone.
      now = DateTime.utc(2027, 3, 12, 10, 30);
      await openApp(tester, phone: 'Pacific/Pago_Pago');

      expect(card(tester), ['Today', 'Viaggio, day 1', 'No more stops today']);
    });

    for (final (locale, title, trip, stop) in [
      (
        const Locale('en'),
        'Sat, Mar 13',
        'Viaggio, day 2',
        'Colosseo at 9:00 AM, in 16 h',
      ),
      (
        const Locale('it'),
        'Sab 13 mar',
        'Viaggio, giorno 2',
        'Colosseo alle 09:00, tra 16 h',
      ),
    ]) {
      testWidgets('no day is today: the next one, with its date ($locale)', (
        tester,
      ) async {
        await createTrip(LocalDate(2027, 3, 12), [
          (_tokyo, ['Shibuya']),
          (_rome, ['Colosseo']),
          (_rome, ['Pantheon']),
        ]);
        // 1:00 AM of the 13th in Tokyo, 5:00 PM of the 12th in Rome.
        now = clockAt(_rome, DateTime(2027, 3, 12, 17));
        await openApp(tester, locale: locale);

        expect(card(tester), [title, trip, stop]);
        expect(
          find.text(locale.languageCode == 'it' ? 'In corso' : 'Now'),
          findsOneWidget,
        );
      });
    }

    // Not "today": the card is about tomorrow.
    for (final (what, stops, en, it) in [
      (
        'has no stops',
        <String>[],
        'No stops on this day',
        'Nessuna tappa in questo giorno',
      ),
      (
        'has only visited stops',
        ['✓Colosseo'],
        'No more stops on this day',
        "Nessun'altra tappa in questo giorno",
      ),
    ]) {
      for (final (locale, text) in [('en', en), ('it', it)]) {
        testWidgets('no day is today, and the next one $what ($locale)', (
          tester,
        ) async {
          await createTrip(LocalDate(2027, 3, 12), [
            (_tokyo, ['Shibuya']),
            (_rome, stops),
          ]);
          now = clockAt(_rome, DateTime(2027, 3, 12, 17));
          await openApp(tester, locale: Locale(locale));

          expect(next(tester), text);
        });
      }
    }

    testWidgets('the card says the zone of its times, if not the one of the '
        'phone', (tester) async {
      await createTrip(LocalDate(2027, 3, 12), [
        (_tokyo, ['Shibuya']),
        (_rome, ['Colosseo']),
      ]);
      now = clockAt(_rome, DateTime(2027, 3, 11, 23));
      await openApp(tester);
      expect(next(tester), 'Shibuya at 9:00 AM, in 2 h');
      expect(find.text('Times in Asia/Tokyo'), findsOneWidget);

      now = clockAt(_rome, DateTime(2027, 3, 13, 8));
      await background(tester, on: true);
      await background(tester, on: false);
      expect(next(tester), 'Colosseo at 9:00 AM, in 1 h');
      expect(find.textContaining('Times in'), findsNothing);
    });

    for (final (what, timezone, phone, at, group) in [
      (
        'begins first where the trip is',
        _tokyo,
        _rome,
        DateTime(2027, 3, 11, 23),
        'Now',
      ),
      (
        'has not begun where the trip is',
        _honolulu,
        _rome,
        DateTime(2027, 3, 12, 9),
        'Upcoming',
      ),
      (
        'is not over where the trip is',
        _honolulu,
        _rome,
        DateTime(2027, 3, 13, 9),
        'Now',
      ),
      (
        'is over first where the trip is',
        _tokyo,
        _rome,
        DateTime(2027, 3, 12, 17),
        'Past',
      ),
    ]) {
      testWidgets('the only day $what', (tester) async {
        await createTrip(LocalDate(2027, 3, 12), [(timezone, [])]);
        now = clockAt(phone, at);
        await openApp(tester, phone: phone);

        expect(find.text(group), findsOneWidget);
        expect(
          find.byType(Card),
          group == 'Now' ? findsOneWidget : findsNothing,
        );
      });
    }

    testWidgets('a zone changed in the trip moves it in the home screen', (
      tester,
    ) async {
      final trip = await createTrip(LocalDate(2027, 3, 12), [(_rome, [])]);
      now = clockAt(_rome, DateTime(2027, 3, 11, 23));
      await openApp(tester);
      expect(find.text('Upcoming'), findsOneWidget);

      await tapKey(tester, 'trip-${trip.value}');
      await tapKey(tester, 'dayMenu');
      await tapKey(tester, 'dayChangeTimezone');
      await tester.enterText(find.byType(TextField), 'tokyo');
      await tester.pumpAndSettle();
      await tapKey(tester, 'timezone-$_tokyo');
      await tester.pageBack();
      await tester.pumpAndSettle();

      expect(find.text('Now'), findsOneWidget);
    });
  });

  group('a day that cannot be read', () {
    for (final broken in <Map<String, Object?>>[
      {'timezone': null},
      {'timezone': 7},
      {'index': null},
      {'index': 'two'},
    ]) {
      testWidgets('hides no trip, and the other days keep their zone: '
          '$broken', (tester) async {
        final trip = await createTrip(LocalDate(2027, 3, 12), [
          (_rome, []),
          (_honolulu, []),
          (_tokyo, []),
        ]);
        await createTrip(LocalDate(2027, 5, 1), [(_rome, [])], name: 'Altro');
        final store = await EntityStore.open(database);
        final days = await TripRepository(store).days(trip);
        await store.set(days[1].id, broken);
        // 5:00 PM of the 14th in Rome, but the 15th in Tokyo: the trip is
        // over because its last day is, there.
        now = clockAt(_rome, DateTime(2027, 3, 14, 17));
        await openApp(tester);

        expect(find.text('Viaggio'), findsOneWidget);
        expect(find.text('Altro'), findsOneWidget);
        expect(find.text('Past'), findsOneWidget);
        expect(find.text('Upcoming'), findsOneWidget);
        expect(find.text('Now'), findsNothing);
      });
    }
  });

  group('the time left', () {
    for (final (what, at, stop) in [
      (
        'before the clocks go forward',
        DateTime(2027, 3, 28, 1, 30),
        'Uffizi at 9:00 AM, in 6 h 30 min',
      ),
      (
        'after they went forward',
        DateTime(2027, 3, 28, 3, 30),
        'Uffizi at 9:00 AM, in 5 h 30 min',
      ),
      (
        'before the clocks go back',
        DateTime(2027, 10, 31, 1, 30),
        'Uffizi at 9:00 AM, in 8 h 30 min',
      ),
      (
        'in the hour that comes twice, the second time',
        DateTime(2027, 10, 31, 2, 30),
        'Uffizi at 9:00 AM, in 6 h 30 min',
      ),
      (
        'after they went back',
        DateTime(2027, 10, 31, 3, 30),
        'Uffizi at 9:00 AM, in 5 h 30 min',
      ),
    ]) {
      testWidgets(what, (tester) async {
        await createTrip(LocalDate.of(at), [
          (_rome, ['Uffizi']),
        ]);
        now = clockAt(_rome, at);
        await openApp(tester);

        expect(next(tester), stop);
      });
    }
  });

  group('the card follows the clock', () {
    Future<void> openAt8(WidgetTester tester) async {
      await createTrip(LocalDate(2027, 3, 11), [
        (_rome, ['Uffizi', 'Duomo']),
      ]);
      now = clockAt(_rome, DateTime(2027, 3, 11, 8, 0, 40));
      await openApp(tester);
      expect(next(tester), 'Uffizi at 9:00 AM, in 1 h');
    }

    testWidgets('when the minute changes', (tester) async {
      await openAt8(tester);

      await wait(tester, const Duration(seconds: 19));
      expect(next(tester), 'Uffizi at 9:00 AM, in 1 h');
      await wait(tester, const Duration(seconds: 1));
      expect(next(tester), 'Uffizi at 9:00 AM, in 59 min');
      await wait(tester, const Duration(minutes: 1));
      expect(next(tester), 'Uffizi at 9:00 AM, in 58 min');
      for (var i = 0; i < 58; i++) {
        await wait(tester, const Duration(minutes: 1));
      }
      expect(next(tester), 'Uffizi, since 9:00 AM');
    });

    testWidgets('past midnight the trip is over', (tester) async {
      await openAt8(tester);
      now = clockAt(_rome, DateTime(2027, 3, 11, 23, 59, 30));
      await tester.pump(const Duration(seconds: 20));
      await tester.pump();
      expect(find.text('Now'), findsOneWidget);

      await wait(tester, const Duration(seconds: 30));
      expect(find.text('Past'), findsOneWidget);
      expect(find.byType(Card), findsNothing);
    });

    testWidgets('not under another screen, and at once when it closes', (
      tester,
    ) async {
      await openAt8(tester);
      await openSettings(tester);

      reads = 0;
      now = now.add(const Duration(minutes: 30));
      await tester.pump(const Duration(minutes: 30));
      expect(reads, 0);
      expect(next(tester), 'Uffizi at 9:00 AM, in 1 h');

      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(next(tester), 'Uffizi at 9:00 AM, in 30 min');
      await wait(tester, const Duration(minutes: 1));
      expect(next(tester), 'Uffizi at 9:00 AM, in 29 min');
    });

    testWidgets('also behind a dialog', (tester) async {
      await openAt8(tester);
      showDialog<void>(
        context: tester.element(find.byType(TripsHomeScreen)),
        builder: (_) => const AlertDialog(),
      ).ignore();
      await tester.pumpAndSettle();

      await wait(tester, const Duration(minutes: 1));
      expect(next(tester), 'Uffizi at 9:00 AM, in 59 min');
    });

    testWidgets('also in a window behind another one', (tester) async {
      await openAt8(tester);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      addTearDown(
        () => tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        ),
      );

      await wait(tester, const Duration(minutes: 1));
      expect(next(tester), 'Uffizi at 9:00 AM, in 59 min');
    });

    testWidgets('not in the background, and at once on return', (tester) async {
      await openAt8(tester);
      await background(tester, on: true);

      reads = 0;
      now = now.add(const Duration(hours: 2, minutes: 30));
      await tester.pump(const Duration(hours: 2, minutes: 30));
      expect(reads, 0);

      await background(tester, on: false);
      expect(next(tester), 'Duomo, since 10:00 AM');
      await wait(tester, const Duration(minutes: 30));
      expect(next(tester), 'No more stops today');
    });

    testWidgets('and a screen reader does not read it every minute', (
      tester,
    ) async {
      final said = <Object?>[];
      tester.binding.defaultBinaryMessenger.setMockDecodedMessageHandler(
        SystemChannels.accessibility,
        (message) async => said.add(message),
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger
            .setMockDecodedMessageHandler(SystemChannels.accessibility, null),
      );
      final semantics = tester.ensureSemantics();
      await openAt8(tester);
      await wait(tester, const Duration(minutes: 1));

      expect(next(tester), 'Uffizi at 9:00 AM, in 59 min');
      expect(announced('Uffizi'), 0);
      expect(said, isEmpty);
      semantics.dispose();
    });
  });

  group('"Open in a navigation app"', () {
    const left = '1 stop already visited is left out';
    const stops = ['✓Colazione', 'Uffizi', 'Pranzo'];

    /// Opens the day shown in a navigation app: whether the visited stops
    /// are left out.
    Future<bool> leavesOut(WidgetTester tester, {bool menu = true}) async {
      if (menu) await tapKey(tester, 'dayMenu');
      await tapKey(tester, 'dayOpenInNavigator');
      expect(find.byType(NavigatorSheet), findsOneWidget);
      return find.text(left).evaluate().isNotEmpty;
    }

    for (final (what, zones, phone, at, today) in [
      ('the second', [_tokyo, _tokyo], _rome, DateTime.utc(2027, 3, 12, 22), 2),
      (
        'the one of the phone, of two',
        [_honolulu, _tokyo],
        _honolulu,
        DateTime.utc(2027, 3, 12, 20, 30),
        1,
      ),
      ('none', [_tokyo, _rome], _rome, DateTime.utc(2027, 3, 12, 16), null),
    ]) {
      testWidgets('leaves the visited stops out on the day that is today: '
          '$what', (tester) async {
        final trip = await createTrip(LocalDate(2027, 3, 12), [
          for (final zone in zones) (zone, stops),
        ]);
        now = at;
        await openApp(tester, phone: phone);
        await tapKey(tester, 'trip-${trip.value}');

        expect(await leavesOut(tester), today == 1);
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Day 2'));
        await tester.pumpAndSettle();
        expect(await leavesOut(tester), today == 2);
      });
    }

    for (final (what, before, after, leftOut) in [
      ('the day begins', 11, 12, true),
      ('the day ends', 12, 13, false),
    ]) {
      for (final menu in [false, true]) {
        testWidgets('$what ${menu ? 'with the menu open' : 'on the screen'}', (
          tester,
        ) async {
          final trip = await createTrip(LocalDate(2027, 3, 12), [
            (_rome, stops),
          ]);
          now = clockAt(_rome, DateTime(2027, 3, before, 23, 59));
          await openApp(tester);
          await tapKey(tester, 'trip-${trip.value}');
          if (menu) await tapKey(tester, 'dayMenu');

          now = clockAt(_rome, DateTime(2027, 3, after, 0, 1));

          expect(await leavesOut(tester, menu: !menu), leftOut);
        });
      }
    }

    testWidgets('says why when nothing is left to open at the tap', (
      tester,
    ) async {
      final trip = await createTrip(LocalDate(2027, 3, 12), [
        (_rome, ['✓Uffizi', 'Pranzo']),
      ]);
      now = clockAt(_rome, DateTime(2027, 3, 11, 23, 59));
      await openApp(tester);
      await tapKey(tester, 'trip-${trip.value}');
      await tapKey(tester, 'dayMenu');

      now = clockAt(_rome, DateTime(2027, 3, 12, 0, 1));
      await tapKey(tester, 'dayOpenInNavigator');

      expect(
        find.descendant(
          of: find.byType(SnackBar),
          matching: find.text(
            'At least two stops still to visit, with a position, are needed',
          ),
        ),
        findsOneWidget,
      );
    });
  });
}
