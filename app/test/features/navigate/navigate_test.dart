// SPDX-License-Identifier: GPL-3.0-or-later

// "Navigate" and "Open in a navigation app" (F1.12) from the card of today,
// a stop, a leg and a day: the whole app on a database in memory, with a
// fake system that opens the links.

import 'dart:async';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter/services.dart' show FontLoader, rootBundle;
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:itinerea/core/database/data_database.dart';
import 'package:itinerea/core/database/database_providers.dart';
import 'package:itinerea/core/models/ids.dart';
import 'package:itinerea/core/models/stop.dart';
import 'package:itinerea/core/models/time.dart';
import 'package:itinerea/core/models/trip.dart';
import 'package:itinerea/core/theme/app_theme.dart';
import 'package:itinerea/features/day/schedule_text.dart' show WarningLine;
import 'package:itinerea/features/day/stop_detail_panel.dart';
import 'package:itinerea/features/navigate/navigator_choice.dart';
import 'package:itinerea/features/navigate/navigator_links.dart';
import 'package:itinerea/features/navigate/navigator_sheet.dart';
import 'package:itinerea/features/trips/trip_screen.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/failing_legs.dart';
import '../../support/navigate_trip.dart';
import '../../support/test_app.dart';

const _walk = LegMode.walk;
const _car = LegMode.car;
const _skipped = StopStatus.skipped;
const _visited = StopStatus.visited;

final _onAndroid = TargetPlatformVariant.only(TargetPlatform.android);
final _onWindows = TargetPlatformVariant.only(TargetPlatform.windows);

/// The choices on the database of the app, as a failing disk leaves them.
Override _failingChoice(NavigatorChoice Function(DataDatabase) choice) =>
    navigatorChoiceProvider.overrideWith(
      (ref) async => choice(await ref.watch(dataDatabaseProvider.future)),
    );

class _NotSaved extends NavigatorChoice {
  const _NotSaved(super.database);

  @override
  Future<void> remember(TravelKind kind, NavigatorApp app) =>
      Future.error(Exception('The disk is full'));
}

class _NotRead extends NavigatorChoice {
  const _NotRead(super.database);

  @override
  Future<NavigatorApp?> appFor(TravelKind kind) =>
      Future.error(Exception('The disk cannot be read'));
}

// The site hides the field of the start in its menu on a phone.
const _writeStart =
    'Gets only the destination: you enter the start. '
    "If you don't see the field, it is in the site's ☰ menu.";

void main() {
  late DataDatabase database;

  // The real width of the texts: in the font of the tests every letter is a
  // square, and "Navigate:" alone would not fit.
  setUpAll(
    () => (FontLoader(
      AppTheme.textFont,
    )..addFont(rootBundle.load('assets/fonts/Inter-Variable.ttf'))).load(),
  );
  setUp(() => database = DataDatabase(NativeDatabase.memory()));
  tearDown(() => database.close());

  Future<NavigateTrip> create(
    List<StopPlan> stops, {
    SegmentType type = SegmentType.itinerary,
    VehicleKind? vehicle,
  }) => NavigateTrip.create(database, stops, type: type, vehicle: vehicle);

  /// The texts of the "Navigate" buttons shown.
  List<String?> buttons(WidgetTester tester) => [
    for (final button in tester.widgetList<Text>(
      find.descendant(
        of: find.byType(NavigateButton),
        matching: find.descendant(
          of: find.bySubtype<ButtonStyleButton>(),
          matching: find.byType(Text),
        ),
      ),
    ))
      button.data,
  ];

  Future<void> tapNavigate(WidgetTester tester, EntityId slot) =>
      tapKey(tester, 'navigate-${slot.value}');

  group('which app', () {
    testWidgets('asked once for each kind of means, then one tap', (
      tester,
    ) async {
      final trip = await create([
        planStop('Uffizi'),
        planStop('Pranzo', by: _walk),
        planStop('Museo', by: _car),
      ]);
      await trip.openApp(tester, now: const LocalTime(9, 30));
      final uffizi = await trip.slot('Uffizi');
      final pranzo = await trip.slot('Pranzo');

      // To the first stop of an itinerary the means is not known.
      await tapNavigate(tester, uffizi);
      expect(find.byType(NavigatorSheet), findsOneWidget);
      expect(
        find.text('When the means is not known, on this device'),
        findsOneWidget,
      );
      await tapKey(tester, 'navigator-googleMaps');
      expect(find.byType(NavigatorSheet), findsNothing);
      await tapNavigate(tester, uffizi);
      expect(find.byType(NavigatorSheet), findsNothing);

      // On foot it asks again, and remembers another one.
      await tapNavigate(tester, pranzo);
      expect(find.text('For going on foot, on this device'), findsOneWidget);
      await tapKey(tester, 'navigator-openStreetMap');
      await tapNavigate(tester, pranzo);

      const google =
          'https://www.google.com/maps/dir/?api=1'
          '&destination=43.70000%2C11.25000&dir_action=navigate';
      const openStreetMap =
          'https://www.openstreetmap.org/directions'
          '?engine=fossgis_valhalla_foot&to=43.70400,11.25000'
          '#map=16/43.70400/11.25000';
      expect(trip.links.opened, [google, google, openStreetMap, openStreetMap]);
    }, variant: _onAndroid);

    testWidgets('the ones on Android, for a walk', (tester) async {
      final trip = await create([
        planStop('Uffizi', status: _visited),
        planStop('Pranzo', by: _walk),
      ]);
      await trip.openApp(tester);
      await tapNavigate(tester, await trip.slot('Pranzo'));

      expect(appsShown(tester), [
        'Google Maps: Gets only the destination',
        'OpenStreetMap: $_writeStart',
        '(off) Waze: Only routes by car or motorbike',
        'Another app: Gets only the destination: you choose the app on Android',
      ]);
      // An app that is off opens nothing.
      await tapKey(tester, 'navigator-waze');
      expect(find.byType(NavigatorSheet), findsOneWidget);
      expect(trip.links.opened, isEmpty);
    }, variant: _onAndroid);

    testWidgets('the ones on a computer, by public transport', (tester) async {
      final trip = await create([
        planStop('Uffizi', status: _visited),
        planStop('Pranzo', by: LegMode.bus),
      ]);
      await trip.openApp(tester, locale: const Locale('it'));
      await tapNavigate(tester, await trip.slot('Pranzo'));

      expect(
        find.text('Per i mezzi pubblici, su questo dispositivo'),
        findsOneWidget,
      );
      expect(appsShown(tester), [
        '(off) Apple Maps: Dai link non apre i mezzi pubblici',
        'Google Maps: Riceve solo la destinazione',
        '(off) OpenStreetMap: Dai link non apre i mezzi pubblici',
        '(off) Waze: Solo percorsi in auto o in moto',
      ]);
    }, variant: _onWindows);

    testWidgets('by bicycle', (tester) async {
      final trip = await create([
        planStop('Uffizi', status: _visited),
        planStop('Cascine', by: LegMode.bike),
      ]);
      await trip.openApp(tester);
      await tapNavigate(tester, await trip.slot('Cascine'));

      expect(find.text('For cycling, on this device'), findsOneWidget);
      expect(appsShown(tester), [
        'Apple Maps: Gets only the destination',
        'Google Maps: Gets only the destination',
        'OpenStreetMap: $_writeStart',
        '(off) Waze: Only routes by car or motorbike',
      ]);
    }, variant: _onWindows);

    testWidgets('by motorbike, who shows the way by car says so', (
      tester,
    ) async {
      final trip = await create(
        [planStop('Passo della Futa')],
        type: SegmentType.roadtrip,
        vehicle: VehicleKind.motorbike,
      );
      await trip.openApp(tester);
      await tapNavigate(tester, await trip.slot('Passo della Futa'));

      expect(
        find.text('For car and motorbike, on this device'),
        findsOneWidget,
      );
      expect(appsShown(tester), [
        'Apple Maps: Gets only the destination · Route by car',
        'Google Maps: Gets only the destination · Route by car',
        'OpenStreetMap: Route by car · $_writeStart',
        'Waze: Gets only the destination',
      ]);
    }, variant: _onWindows);

    for (final (language, shown, spoken) in [
      ('en', _writeStart, "it is in the site's menu."),
      (
        'it',
        'Riceve solo la destinazione: la partenza la scrivi tu. '
            'Se non vedi il campo, è nel menu ☰ del sito.',
        'è nel menu del sito.',
      ),
    ]) {
      testWidgets('OpenStreetMap says where the start is written, and a screen '
          'reader does not read the "☰" ($language)', (tester) async {
        final semantics = tester.ensureSemantics();
        final trip = await create([
          planStop('Uffizi', status: _visited),
          planStop('Pranzo', by: _walk),
        ]);
        await trip.openApp(tester, locale: Locale(language));
        await tapNavigate(tester, await trip.slot('Pranzo'));

        expect(find.text(shown), findsOneWidget);
        final read = tester
            .getSemantics(find.byKey(const Key('navigator-openStreetMap')))
            .label;
        expect(read, startsWith('OpenStreetMap'));
        expect(read, endsWith(spoken));
        expect(read, isNot(contains('☰')));
        semantics.dispose();
      });
    }

    testWidgets('a screen reader hears "Route by car" of OpenStreetMap too', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      final trip = await create([planStop('Uffizi')]);
      await trip.openApp(tester);
      await tapNavigate(tester, await trip.slot('Uffizi'));
      expect(
        tester
            .getSemantics(find.byKey(const Key('navigator-openStreetMap')))
            .label,
        contains('Route by car · Gets only the destination'),
      );
      semantics.dispose();
    });

    testWidgets('the arrow changes the app at any time', (tester) async {
      final trip = await create([planStop('Uffizi')]);
      await trip.openApp(tester);
      final uffizi = await trip.slot('Uffizi');
      await tapNavigate(tester, uffizi);
      await tapKey(tester, 'navigator-waze');

      await tapKey(tester, 'navigateWith-${uffizi.value}');
      await tapKey(tester, 'navigator-other');
      await tapNavigate(tester, uffizi);

      expect(trip.links.opened, [
        'https://waze.com/ul?ll=43.70000%2C11.25000&navigate=yes',
        'geo:43.70000,11.25000?q=43.70000,11.25000',
        'geo:43.70000,11.25000?q=43.70000,11.25000',
      ]);
    }, variant: _onAndroid);

    testWidgets('an app that does not open is not remembered', (tester) async {
      final trip = await create([planStop('Uffizi')]);
      await trip.openApp(tester);
      final uffizi = await trip.slot('Uffizi');
      trip.links.works = false;
      await tapNavigate(tester, uffizi);
      await tapKey(tester, 'navigator-waze');

      expect(
        find.text('Waze did not open. Choose another app.'),
        findsOneWidget,
      );
      final choice = NavigatorChoice(database);
      expect(await choice.appFor(TravelKind.unknown), isNull);

      trip.links.works = true;
      await tapKey(tester, 'navigator-googleMaps');
      expect(find.byType(NavigatorSheet), findsNothing);
      expect(await choice.appFor(TravelKind.unknown), NavigatorApp.googleMaps);

      // The chosen one fails later: the list says which one.
      trip.links.throws = true;
      await tapNavigate(tester, uffizi);
      expect(
        find.text('Google Maps did not open. Choose another app.'),
        findsOneWidget,
      );
      expect(await choice.appFor(TravelKind.unknown), NavigatorApp.googleMaps);
    });

    for (final works in [true, false]) {
      testWidgets('the list closed while the app ${works ? 'opens' : 'does not '
                    'open'}: nothing else closes, and the choice is '
          '${works ? '' : 'not '}remembered', (tester) async {
        final trip = await create([planStop('Uffizi')]);
        await trip.openDay(tester);
        await trip.openStop(tester, 'Uffizi');
        final uffizi = await trip.slot('Uffizi');
        final answer = trip.links.waits = Completer<void>();
        trip.links.works = works;
        await tapNavigate(tester, uffizi);
        await tapKey(tester, 'navigator-googleMaps');
        expect(find.byType(NavigatorSheet), findsOneWidget);
        await tester.tapAt(const Offset(10, 10));
        await tester.pumpAndSettle();
        expect(find.byType(NavigatorSheet), findsNothing);

        answer.complete();
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.byType(StopDetailPanel), findsOneWidget);
        expect(
          await NavigatorChoice(database).appFor(TravelKind.unknown),
          works ? NavigatorApp.googleMaps : isNull,
        );
      });
    }

    testWidgets('a choice that cannot be used here asks again', (tester) async {
      final trip = await create([planStop('Uffizi')]);
      // "Another app" exists only on Android.
      final choice = NavigatorChoice(database);
      await choice.remember(TravelKind.unknown, NavigatorApp.other);
      await trip.openApp(tester);
      await tapNavigate(tester, await trip.slot('Uffizi'));

      expect(find.byType(NavigatorSheet), findsOneWidget);
      expect(trip.links.opened, isEmpty);
    }, variant: _onWindows);

    testWidgets('a choice that cannot be saved: the app says so, and asks '
        'again', (tester) async {
      final trip = await create([planStop('Uffizi')]);
      await trip.openApp(tester, overrides: [_failingChoice(_NotSaved.new)]);
      final uffizi = await trip.slot('Uffizi');
      await tapNavigate(tester, uffizi);
      await tapKey(tester, 'navigator-waze');

      expect(trip.links.opened, hasLength(1));
      expect(
        tester
            .widget<WarningLine>(find.byKey(const Key('navigatorMessage')))
            .text,
        'The change could not be saved. Try again.',
      );
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();
      await tapNavigate(tester, uffizi);
      expect(find.byType(NavigatorSheet), findsOneWidget);
    });

    testWidgets('a choice that cannot be saved, with the list closed '
        'meanwhile: nothing breaks', (tester) async {
      final trip = await create([planStop('Uffizi')]);
      await trip.openApp(tester, overrides: [_failingChoice(_NotSaved.new)]);
      final answer = trip.links.waits = Completer<void>();
      await tapNavigate(tester, await trip.slot('Uffizi'));
      await tapKey(tester, 'navigator-waze');
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();
      expect(find.byType(NavigatorSheet), findsNothing);

      answer.complete();
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });

    testWidgets('then an app that does not open: it says that', (tester) async {
      final trip = await create([planStop('Uffizi')]);
      await trip.openApp(tester, overrides: [_failingChoice(_NotSaved.new)]);
      await tapNavigate(tester, await trip.slot('Uffizi'));
      await tapKey(tester, 'navigator-waze');

      trip.links.works = false;
      await tapKey(tester, 'navigator-waze');

      expect(
        tester
            .widget<WarningLine>(find.byKey(const Key('navigatorMessage')))
            .text,
        'Waze did not open. Choose another app.',
      );
    });

    testWidgets('a choice that cannot be read: it asks', (tester) async {
      final trip = await create([planStop('Uffizi')]);
      await trip.openApp(tester, overrides: [_failingChoice(_NotRead.new)]);
      await tapNavigate(tester, await trip.slot('Uffizi'));

      expect(find.byType(NavigatorSheet), findsOneWidget);
      expect(find.byKey(const Key('navigatorMessage')), findsNothing);
      expect(trip.links.opened, isEmpty);
    });

    testWidgets('two quick taps open one app', (tester) async {
      final trip = await create([planStop('Uffizi')]);
      await trip.openApp(tester);
      final uffizi = await trip.slot('Uffizi');
      final waits = trip.links.waits = Completer<void>();
      // In the sheet, then with the app already chosen.
      await tapNavigate(tester, uffizi);
      await tapKey(tester, 'navigator-waze');
      await tapKey(tester, 'navigator-googleMaps');
      expect(trip.links.opened, hasLength(1));
      waits.complete();
      await tester.pumpAndSettle();
      expect(find.byType(NavigatorSheet), findsNothing);

      final again = trip.links.waits = Completer<void>();
      await tapNavigate(tester, uffizi);
      await tapNavigate(tester, uffizi);
      again.complete();
      await tester.pumpAndSettle();
      expect(trip.links.opened, hasLength(2));
    });

    test('is kept on this device: no operation to sync', () async {
      await create([planStop('Uffizi')]);
      Future<List<String>> operations() async => [
        for (final row in await database.select(database.operationRows).get())
          row.toString(),
      ];
      final before = await operations();
      final choice = NavigatorChoice(database);

      expect(await choice.appFor(TravelKind.road), isNull);
      await choice.remember(TravelKind.road, NavigatorApp.waze);
      await choice.remember(TravelKind.road, NavigatorApp.googleMaps);
      await choice.remember(TravelKind.walk, NavigatorApp.openStreetMap);

      expect(await choice.appFor(TravelKind.road), NavigatorApp.googleMaps);
      expect(await choice.appFor(TravelKind.walk), NavigatorApp.openStreetMap);
      expect(await choice.appFor(TravelKind.bike), isNull);
      expect(before, isNotEmpty);
      expect(await operations(), before);
    });

    test('is still there when the app opens its file again', () async {
      final folder = Directory.systemTemp.createTempSync('itinerea_test');
      addTearDown(() => folder.deleteSync(recursive: true));
      final file = File('${folder.path}/data.sqlite');
      final first = DataDatabase(NativeDatabase(file));
      await NavigatorChoice(first).remember(TravelKind.road, NavigatorApp.waze);
      await first.close();

      final again = DataDatabase(NativeDatabase(file));
      addTearDown(again.close);
      expect(
        await NavigatorChoice(again).appFor(TravelKind.road),
        NavigatorApp.waze,
      );
    });

    test('an app this version does not know asks again', () async {
      await database
          .into(database.metaRows)
          .insert(
            MetaRowsCompanion.insert(name: 'navigator.road', value: 'sygic'),
          );

      expect(await NavigatorChoice(database).appFor(TravelKind.road), isNull);
    });
  });

  group('the card of today', () {
    /// Three stops at 9:00, 10:00 and 11:00; the statuses are given.
    Future<NavigateTrip> threeStops({
      StopStatus uffizi = StopStatus.planned,
      StopStatus pranzo = StopStatus.planned,
      StopStatus museo = StopStatus.planned,
    }) => create([
      planStop('Uffizi', status: uffizi),
      planStop('Pranzo', by: _walk, status: pranzo),
      planStop('Museo', by: _walk, status: museo),
    ]);

    testWidgets('before the first stop: only towards it', (tester) async {
      final trip = await threeStops();
      await trip.openApp(tester);

      expect(buttons(tester), ['Navigate: Uffizi']);
      expect(find.byKey(const Key('todayThen')), findsNothing);
    });

    testWidgets('a stop in progress and one after it: both', (tester) async {
      final trip = await threeStops();
      await trip.openApp(tester, now: const LocalTime(9, 30));

      expect(buttons(tester), ['Navigate: Uffizi', 'Navigate: Pranzo']);
      expect(find.text('Uffizi, since 9:00 AM'), findsOneWidget);
      expect(find.text('Then: Pranzo at 10:00 AM'), findsOneWidget);
    });

    testWidgets('the stop in progress was visited: only the next one', (
      tester,
    ) async {
      final trip = await threeStops(uffizi: _visited);
      await trip.openApp(tester, now: const LocalTime(9, 30));

      expect(buttons(tester), ['Navigate: Pranzo']);
      expect(find.byKey(const Key('todayThen')), findsNothing);
    });

    testWidgets('the stop in progress is the last one: only its own', (
      tester,
    ) async {
      final trip = await threeStops();
      await trip.openApp(tester, now: const LocalTime(11, 30));

      expect(buttons(tester), ['Navigate: Museo']);
      expect(find.byKey(const Key('todayThen')), findsNothing);
    });

    testWidgets('the next stop is skipped: the one after it', (tester) async {
      final trip = await threeStops(pranzo: _skipped);
      await trip.openApp(tester, now: const LocalTime(9, 30));

      expect(buttons(tester), ['Navigate: Uffizi', 'Navigate: Museo']);
      expect(find.text('Then: Museo at 10:00 AM'), findsOneWidget);
    });

    testWidgets('no stop left: no button', (tester) async {
      final trip = await threeStops(uffizi: _visited, pranzo: _skipped);
      await trip.openApp(tester, now: const LocalTime(22, 0));

      expect(find.byKey(const Key('todayNext')), findsOneWidget);
      expect(find.byType(NavigateButton), findsNothing);
    });

    testWidgets('a stop without a position says why', (tester) async {
      final trip = await create([
        planStop('Uffizi'),
        planStop('Pranzo', placed: false),
      ]);
      await trip.openApp(tester, now: const LocalTime(9, 30));

      expect(buttons(tester), ['Navigate: Uffizi']);
      expect(
        find.text('Pranzo has no position: you cannot navigate there'),
        findsOneWidget,
      );
    });

    testWidgets('the legs cannot be read: the means is not known', (
      tester,
    ) async {
      final trip = await threeStops();
      await trip.openApp(
        tester,
        now: const LocalTime(9, 30),
        overrides: [failingLegs(reads: true)],
      );
      await tapNavigate(tester, await trip.slot('Pranzo'));

      expect(
        find.text('When the means is not known, on this device'),
        findsOneWidget,
      );
    });

    testWidgets('a button does not open the trip', (tester) async {
      final trip = await threeStops();
      await trip.openApp(tester);
      await tapNavigate(tester, await trip.slot('Uffizi'));
      await tapKey(tester, 'navigator-googleMaps');

      expect(find.byType(TripScreen), findsNothing);
    });

    for (final (size, scale) in [
      (const Size(320, 640), 2.0),
      (const Size(390, 844), 1.0),
    ]) {
      testWidgets('a long name at ${size.width}, text x$scale', (tester) async {
        const name = 'Galleria degli Uffizi e Corridoio Vasariano';
        final trip = await create([
          planStop(name),
          planStop('Basilica di Santa Maria Novella e chiostri', by: _walk),
        ]);
        final semantics = tester.ensureSemantics();
        await trip.openApp(
          tester,
          now: const LocalTime(9, 30),
          locale: const Locale('it'),
          size: size,
          textScale: scale,
        );
        expect(tester.takeException(), isNull);

        final first = find.byKey(
          Key('navigate-${(await trip.slot(name)).value}'),
        );
        final second = find.byKey(
          Key(
            'navigate-${(await trip.slot('Basilica di Santa Maria Novella e chiostri')).value}',
          ),
        );
        // One under the other, inside the screen.
        expect(
          tester.getTopLeft(second).dy,
          greaterThan(tester.getBottomLeft(first).dy),
        );
        expect(tester.getTopRight(first).dx, lessThan(size.width));
        // The button is cut on one line, after the verb; the line above it
        // goes on to the next ones and is never cut.
        final label = tester.widget<Text>(
          find.descendant(of: first, matching: find.byType(Text)),
        );
        expect(label.maxLines, 1);
        expect(label.overflow, TextOverflow.ellipsis);
        final width = tester
            .getSize(find.descendant(of: first, matching: find.byType(Text)))
            .width;
        final verb = TextPainter(
          text: TextSpan(
            text: 'Naviga:',
            style: DefaultTextStyle.of(
              tester.element(
                find.descendant(of: first, matching: find.byType(Text)),
              ),
            ).style,
          ),
          textDirection: TextDirection.ltr,
          textScaler: TextScaler.linear(scale),
        )..layout();
        expect(width, greaterThan(verb.width));
        verb.dispose();
        final line = tester.widget<Text>(
          find.descendant(
            of: find.byKey(const Key('todayNext')),
            matching: find.byType(Text),
            matchRoot: true,
          ),
        );
        expect(line.maxLines, isNull);
        expect(line.overflow, isNot(TextOverflow.ellipsis));
        // Screen readers read the whole name.
        expect(find.bySemanticsLabel('Naviga: $name'), findsOneWidget);
        semantics.dispose();
      });
    }
  });

  group('the details of a stop', () {
    testWidgets('"Navigate here" uses the means of its leg', (tester) async {
      final trip = await create([
        planStop('Uffizi'),
        planStop('Pisa', by: _car),
      ]);
      await trip.openDay(tester);
      await trip.openStop(tester, 'Pisa');
      expect(find.text('Navigate here'), findsOneWidget);
      await tapNavigate(tester, await trip.slot('Pisa'));
      expect(
        find.text('For car and motorbike, on this device'),
        findsOneWidget,
      );
      await tapKey(tester, 'navigator-waze');

      expect(trip.links.opened, [
        'https://waze.com/ul?ll=43.70400%2C11.25000&navigate=yes',
      ]);
    });

    testWidgets('its sheet closes also under the question of the window', (
      tester,
    ) async {
      final question = find.text('Leave without saving?');
      final trip = await create([planStop('Uffizi')]);
      await trip.openDay(tester);
      await trip.openStop(tester, 'Uffizi');
      // It cannot be saved.
      await tester.enterText(find.byKey(const Key('stopName')), '');
      await tapNavigate(tester, await trip.slot('Uffizi'));
      final waits = trip.links.waits = Completer<void>();
      await tapKey(tester, 'navigator-waze');
      unawaited(tester.binding.handleRequestAppExit());
      await tester.pumpAndSettle();
      expect(question, findsOneWidget);

      waits.complete();
      await tester.pumpAndSettle();
      expect(question, findsOneWidget);
      await tapKey(tester, 'editRouteStay');
      expect(find.byType(NavigatorSheet), findsNothing);
      expect(find.byType(TripScreen), findsOneWidget);
    });

    testWidgets('after a flight it is still there', (tester) async {
      final trip = await create([
        planStop('Peretola'),
        planStop('Catania', by: LegMode.plane),
      ]);
      await trip.openDay(tester);
      await trip.openStop(tester, 'Catania');
      await tapNavigate(tester, await trip.slot('Catania'));

      expect(
        find.text('When the means is not known, on this device'),
        findsOneWidget,
      );
      expect(appsShown(tester), everyElement(isNot(startsWith('(off)'))));
    });

    testWidgets('without a position it says why', (tester) async {
      final trip = await create([planStop('Pranzo', placed: false)]);
      await trip.openDay(tester);
      await trip.openStop(tester, 'Pranzo');

      expect(find.text('Navigate here'), findsNothing);
      expect(
        find.text('Pranzo has no position: you cannot navigate there'),
        findsOneWidget,
      );
    });
  });

  group('a leg', () {
    Future<void> openLeg(
      WidgetTester tester,
      NavigateTrip trip,
      String from,
      String to,
    ) async {
      await trip.openDay(tester);
      await tapKey(
        tester,
        'leg-${(await trip.slot(from)).value}-${(await trip.slot(to)).value}',
      );
    }

    testWidgets('opens with its start and end, and asks every time', (
      tester,
    ) async {
      final trip = await create([
        planStop('Uffizi'),
        planStop('Pranzo', by: _walk),
      ]);
      // The app chosen for "Navigate" does not count here.
      await NavigatorChoice(database)
          .remember(TravelKind.walk, NavigatorApp.googleMaps);
      await openLeg(tester, trip, 'Uffizi', 'Pranzo');
      await tapKey(tester, 'legOpenInNavigator');

      expect(appsShown(tester), [
        'Google Maps: Gets the start and the destination',
        'OpenStreetMap: Gets the start and the destination',
        '(off) Waze: Only routes by car or motorbike',
        'Another app: Gets only the destination: you choose the app on Android',
      ]);
      expect(
        find.text(
          'The app you choose calculates its own route: it can differ from '
          'the one on the map.',
        ),
        findsOneWidget,
      );
      // What does not apply is not said.
      expect(find.textContaining('waypoints as stops'), findsNothing);
      expect(find.textContaining('departure time'), findsNothing);
      await tapKey(tester, 'navigator-openStreetMap');

      expect(find.byType(NavigatorSheet), findsNothing);
      expect(trip.links.opened, [
        'https://www.openstreetmap.org/directions?engine=fossgis_valhalla_foot&route=43.70000,11.25000;43.70400,11.25000',
      ]);
      expect(
        await NavigatorChoice(database).appFor(TravelKind.walk),
        NavigatorApp.googleMaps,
      );
    }, variant: _onAndroid);

    testWidgets('the list closed while the app opens: the details stay', (
      tester,
    ) async {
      final trip = await create([
        planStop('Uffizi'),
        planStop('Pranzo', by: _walk),
      ]);
      await openLeg(tester, trip, 'Uffizi', 'Pranzo');
      final answer = trip.links.waits = Completer<void>();
      await tapKey(tester, 'legOpenInNavigator');
      await tapKey(tester, 'navigator-googleMaps');
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();
      expect(find.byType(NavigatorSheet), findsNothing);

      answer.complete();
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.byKey(const Key('legOpenInNavigator')), findsOneWidget);
    });

    testWidgets('with waypoints: who takes them, who loses them', (
      tester,
    ) async {
      final trip = await create([
        planStop('Uffizi'),
        planStop('Siena', by: _car, waypoints: 4),
      ]);
      await openLeg(tester, trip, 'Uffizi', 'Siena');
      await tapKey(tester, 'legOpenInNavigator');

      expect(appsShown(tester), [
        'Google Maps: Gets the start, the stops and the destination · Without the app installed, the browser may show only 3 stops between',
        'OpenStreetMap: Gets the start and the destination · 4 waypoints are lost',
        'Waze: Gets only the destination · 4 waypoints are lost',
        'Another app: Gets only the destination: you choose the app on Android · 4 waypoints are lost',
      ]);
      expect(
        find.text(
          'The navigation app treats waypoints as stops: it may announce the '
          'arrival at each one.',
        ),
        findsOneWidget,
      );
    }, variant: _onAndroid);

    for (final (what, waypoints, variant) in [
      ('3 waypoints on Android', 3, _onAndroid),
      ('4 waypoints on a computer', 4, _onWindows),
    ]) {
      testWidgets('$what: the browser shows them all', (tester) async {
        final trip = await create([
          planStop('Uffizi'),
          planStop('Siena', by: _car, waypoints: waypoints),
        ]);
        await openLeg(tester, trip, 'Uffizi', 'Siena');
        await tapKey(tester, 'legOpenInNavigator');

        expect(
          appsShown(tester),
          contains(
            'Google Maps: Gets the start, the stops and the destination',
          ),
        );
      }, variant: variant);
    }

    testWidgets('by public transport: the departure is not passed on', (
      tester,
    ) async {
      final trip = await create([
        planStop('Uffizi'),
        planStop('Siena', by: LegMode.bus),
      ]);
      await openLeg(tester, trip, 'Uffizi', 'Siena');
      await tapKey(tester, 'legOpenInNavigator');

      expect(find.text('The departure time is not passed on.'), findsOneWidget);
    });

    for (final (what, stop, reason) in [
      (
        'a flight',
        planStop('Catania', by: LegMode.plane),
        'Flight: it does not open in a navigation app',
      ),
      (
        'a stop without a position',
        planStop('Pranzo', by: _walk, placed: false),
        'Both stops need a position',
      ),
    ]) {
      testWidgets('$what: the button is off, with the reason', (tester) async {
        final trip = await create([planStop('Uffizi'), stop]);
        await openLeg(tester, trip, 'Uffizi', stop.name);
        await tester.ensureVisible(find.byKey(const Key('legOpenWhyNot')));

        expect(
          tester
              .widget<ButtonStyleButton>(
                find.byKey(const Key('legOpenInNavigator')),
              )
              .onPressed,
          isNull,
        );
        expect(
          tester.widget<Text>(find.byKey(const Key('legOpenWhyNot'))).data,
          reason,
        );
      });
    }
  });

  group('a whole day', () {
    bool menuItemOn(WidgetTester tester) => tester
        .widget<PopupMenuItem<VoidCallback>>(
          find.byKey(const Key('dayOpenInNavigator')),
        )
        .enabled;

    Future<void> openMenu(WidgetTester tester, NavigateTrip trip) async {
      await trip.openDay(tester);
      await tapKey(tester, 'dayMenu');
    }

    testWidgets('in one part, with what is left out', (tester) async {
      final trip = await create([
        planStop('Colazione', status: _visited),
        planStop('Uffizi'),
        planStop('Mercato', by: _walk, placed: false),
        planStop('Bargello', by: _walk, status: _skipped),
        planStop('Pranzo', by: _walk),
        planStop('Museo', by: _walk),
      ]);
      await openMenu(tester, trip);
      await tapKey(tester, 'dayOpenInNavigator');

      expect(find.text('Day 2 · Tue, Mar 10'), findsWidgets);
      expect(
        find.text('1 stop without a position is left out'),
        findsOneWidget,
      );
      expect(find.text('1 stop already visited is left out'), findsOneWidget);
      await tapKey(tester, 'navigator-googleMaps');

      expect(find.byType(NavigatorSheet), findsNothing);
      expect(trip.links.opened, [
        'https://www.google.com/maps/dir/?api=1&origin=43.70400%2C11.25000&waypoints=43.71600%2C11.25000&destination=43.72000%2C11.25000&travelmode=walking',
      ]);
    });

    testWidgets('on another day the visited stops count', (tester) async {
      final trip = await create([
        planStop('Uffizi', status: _visited),
        planStop('Pranzo', by: _walk),
      ]);
      await trip.openDay(tester, today: LocalDate(2026, 3, 9));
      await tester.tap(find.text('Day 2'));
      await tester.pumpAndSettle();
      await tapKey(tester, 'dayMenu');
      await tapKey(tester, 'dayOpenInNavigator');

      expect(find.textContaining('already visited'), findsNothing);
      await tapKey(tester, 'navigator-openStreetMap');
      expect(
        trip.links.opened.single,
        endsWith('route=43.70000,11.25000;43.70400,11.25000'),
      );
    });

    testWidgets('a flight and one part: the sheet shows both', (tester) async {
      final trip = await create([
        planStop('Peretola'),
        planStop('Catania', by: LegMode.plane),
        planStop('Hotel', by: _car),
      ]);
      await openMenu(tester, trip);
      await tapKey(tester, 'dayOpenInNavigator');
      await tapKey(tester, 'navigator-googleMaps');

      expect(trip.links.opened, isEmpty);
      expect(appsShown(tester), [
        '(off) Flight: it does not open in a navigation app',
        '1. Catania → Hotel: Car',
      ]);
    });

    testWidgets('in parts: the sheet stays open for the next one', (
      tester,
    ) async {
      final trip = await create([
        planStop('Uffizi'),
        planStop('Peretola', by: _car),
        planStop('Catania', by: LegMode.plane),
        planStop('Hotel', by: _car),
        planStop('Cena', by: _walk),
      ]);
      await openMenu(tester, trip);
      await tapKey(tester, 'dayOpenInNavigator');
      expect(
        appsShown(tester).first,
        'Google Maps: Gets the start and the destination · In 3 parts',
      );
      await tapKey(tester, 'navigator-googleMaps');

      expect(trip.links.opened, isEmpty);
      expect(appsShown(tester), [
        '1. Uffizi → Peretola: Car',
        '(off) Flight: it does not open in a navigation app',
        '2. Catania → Hotel: Car',
        '3. Hotel → Cena: On foot',
      ]);
      await tapKey(tester, 'navigatorStep-0');
      await tapKey(tester, 'navigatorStep-2');

      expect(find.byType(NavigatorSheet), findsOneWidget);
      expect(find.byIcon(Icons.check_circle_rounded), findsNWidgets(2));
      expect(trip.links.opened, [
        'https://www.google.com/maps/dir/?api=1&origin=43.70000%2C11.25000&destination=43.70400%2C11.25000&travelmode=driving',
        'https://www.google.com/maps/dir/?api=1&origin=43.70800%2C11.25000&destination=43.71200%2C11.25000&travelmode=driving',
      ]);

      // A part that does not open keeps no mark and says so.
      trip.links.works = false;
      await tapKey(tester, 'navigatorStep-3');
      expect(find.byKey(const Key('navigatorMessage')), findsOneWidget);
      expect(find.byIcon(Icons.check_circle_rounded), findsNWidgets(2));

      await tapKey(tester, 'navigatorBack');
      expect(appsShown(tester).first, startsWith('Google Maps'));
    }, variant: _onAndroid);

    testWidgets('the list of the parts closed while one opens: nothing '
        'breaks', (tester) async {
      final trip = await create([
        planStop('Uffizi'),
        planStop('Peretola', by: _car),
        planStop('Hotel', by: _walk),
      ]);
      await openMenu(tester, trip);
      await tapKey(tester, 'dayOpenInNavigator');
      final answer = trip.links.waits = Completer<void>();
      await tapKey(tester, 'navigator-googleMaps');
      await tapKey(tester, 'navigatorStep-0');
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();
      expect(find.byType(NavigatorSheet), findsNothing);

      answer.complete();
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(trip.links.opened, hasLength(1));
    });

    testWidgets('a part the app does not open, among others it does', (
      tester,
    ) async {
      final trip = await create([
        planStop('Uffizi'),
        planStop('Siena', by: _car),
        planStop('Duomo', by: _walk),
      ]);
      await openMenu(tester, trip);
      await tapKey(tester, 'dayOpenInNavigator');
      await tapKey(tester, 'navigator-waze');

      expect(appsShown(tester), [
        '1. Uffizi → Siena: Car',
        '(off) 2. Siena → Duomo: On foot · Only routes by car or motorbike',
      ]);
    });

    testWidgets('a leg with 10 waypoints is divided at the last one', (
      tester,
    ) async {
      final trip = await create([
        planStop('Uffizi'),
        planStop('Siena', by: _car, waypoints: 10),
      ]);
      await openMenu(tester, trip);
      await tapKey(tester, 'dayOpenInNavigator');
      await tapKey(tester, 'navigator-googleMaps');

      expect(appsShown(tester), [
        '1. Uffizi → Waypoint 10: Car · 9 stops between · Without the app installed, the browser may show only 3 stops between',
        '2. Waypoint 10 → Siena: Car',
      ]);
    }, variant: _onAndroid);

    testWidgets('the legs cannot be read: the item is off', (tester) async {
      final trip = await create([
        planStop('Peretola'),
        planStop('Catania', by: LegMode.plane),
      ]);
      await trip.openDay(tester, overrides: [failingLegs(reads: true)]);
      await tapKey(tester, 'dayMenu');

      expect(find.text('The legs cannot be read'), findsOneWidget);
      expect(menuItemOn(tester), isFalse);
    });

    testWidgets('the legs are not read yet: off, and no wrong reason', (
      tester,
    ) async {
      final trip = await create([
        planStop('Uffizi'),
        planStop('Pranzo', by: _walk),
      ]);
      final read = Completer<void>();
      await trip.openDay(
        tester,
        today: LocalDate(2026, 3, 9),
        overrides: [
          lateLegs((dayId) => dayId == trip.dayId ? read.future : null),
        ],
      );
      await tester.tap(find.text('Day 2'));
      // Never settles: the day waits for its legs.
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await tester.tap(find.byKey(const Key('dayMenu')));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));

      expect(menuItemOn(tester), isFalse);
      expect(find.text('The legs cannot be read'), findsNothing);
      expect(find.textContaining('two stops'), findsNothing);
      read.complete();
      await tester.pumpAndSettle();
    });

    for (final (what, stops, reason) in [
      (
        'one stop',
        [planStop('Uffizi')],
        'At least two stops with a position are needed',
      ),
      (
        'one stop still to visit',
        [planStop('Uffizi', status: _visited), planStop('Pranzo', by: _walk)],
        'At least two stops still to visit, with a position, are needed',
      ),
      (
        'only a flight',
        [planStop('Peretola'), planStop('Catania', by: LegMode.plane)],
        'There are only flights between the stops',
      ),
    ]) {
      testWidgets('$what: the item is off, with the reason', (tester) async {
        final trip = await create(stops);
        await openMenu(tester, trip);

        expect(find.text(reason), findsOneWidget);
        expect(
          tester
              .widget<PopupMenuItem<Object?>>(
                find.byKey(const Key('dayOpenInNavigator')),
              )
              .enabled,
          isFalse,
        );
      });
    }
  });
}
