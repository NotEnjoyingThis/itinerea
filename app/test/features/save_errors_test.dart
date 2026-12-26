// SPDX-License-Identifier: GPL-3.0-or-later

// What the user reads, and what they keep, when a change cannot be saved
// (PRD 9.5): the whole app on a database in memory whose disk fills up.
// Never the network.

import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show AppExitResponse;

import 'package:drift/drift.dart' show ApplyInterceptor;
import 'package:drift/native.dart';
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:itinerea/core/database/data_database.dart';
import 'package:itinerea/core/database/entity_store.dart';
import 'package:itinerea/core/models/entity_kinds.dart';
import 'package:itinerea/core/models/ids.dart';
import 'package:itinerea/core/models/place.dart';
import 'package:itinerea/core/models/route.dart' show RouteCalculation;
import 'package:itinerea/core/models/stop.dart';
import 'package:itinerea/core/models/time.dart';
import 'package:itinerea/core/models/trip.dart';
import 'package:itinerea/core/providers/map_places.dart';
import 'package:itinerea/core/providers/service_providers.dart';
import 'package:itinerea/features/day/leg_repository.dart';
import 'package:itinerea/features/day/stop_detail_panel.dart';
import 'package:itinerea/features/day/stop_repository.dart';
import 'package:itinerea/features/routes/leg_panel.dart';
import 'package:itinerea/features/trips/timezone_picker_screen.dart';
import 'package:itinerea/features/trips/trip_plan.dart';
import 'package:itinerea/features/trips/trip_providers.dart';
import 'package:itinerea/features/trips/trip_repository.dart';
import 'package:itinerea/features/trips/trip_screen.dart';
import 'package:material_ui/material_ui.dart';

import '../support/fake_places.dart';
import '../support/fake_routing.dart';
import '../support/fake_transport.dart';
import '../support/osm_samples.dart';
import '../support/test_app.dart';
import '../support/valhalla_samples.dart';

const _phone = Size(390, 844);
const _desktop = Size(1440, 900);
const _devices = [('a phone', _phone), ('a desktop', _desktop)];

/// The message at the bottom.
const _error = 'The change could not be saved. Try again.';

/// Beside "Try again", where the text that was not saved still is.
const _notSaved = 'The change could not be saved.';

const _leaveQuestion = 'Leave without saving?';

/// Not a failure of the disk: a bug of the app.
final _mistake = StateError('A mistake');
const _lost = 'What you wrote has not been saved.';

/// Only a new name cannot be saved, or only 25 minutes for a leg.
const _ofNames = "NEW.fields LIKE '%\"name\"%'";
const _ofMinutes = "NEW.fields LIKE '%\"durationMin\":25%'";

const _uffizi = Coordinates(lat: 43.76783, lon: 11.25529);
const _duomo = Coordinates(lat: 43.77311, lon: 11.25598);

/// A hotel 80 pixels to the right of the Duomo and 60 below it, on the map
/// at zoom 14 of a day with the Duomo alone.
final _hotel = MapPlace(
  kind: PlaceKind.hotel,
  coordinates: Coordinates(
    lat: _duomo.lat - 60 * _degrees * math.cos(_duomo.lat * math.pi / 180),
    lon: _duomo.lon + 80 * _degrees,
  ),
  osmId: 'N2',
  name: 'Hotel Spagna',
);
const _degrees = 360 / (256 * (1 << 14));

/// Some details with a field that cannot be changed: what they are of, what
/// the user writes there, when it cannot be saved and what is in its place.
typedef _Details = ({
  String of,
  Future<void> Function(WidgetTester tester) open,
  Finder Function() shown,
  String field,
  String text,
  String when,
  Future<Object?> Function() saved,
});

/// A change of the first day: its name, what the user does, and whether the
/// screen shows it done.
typedef _Change = (
  String,
  Future<void> Function(WidgetTester tester),
  bool Function(WidgetTester tester),
);

/// A way to leave a day while it is saved, and to come back.
typedef _Leave = (
  String,
  Future<void> Function(WidgetTester tester),
  Future<void> Function(WidgetTester tester),
);

/// A way to leave some details: its name, the screen it is for, what the user
/// does, and what is true once it is done.
typedef _Way = (
  String,
  Size,
  Future<void> Function(WidgetTester tester),
  FutureOr<bool> Function(WidgetTester tester),
);

void main() {
  late SlowDisk disk;
  late DataDatabase database;
  late FakeTransport transport;
  late EntityId trip;
  late List<EntityId> days;
  late List<EntityId> slots;

  setUp(() {
    disk = SlowDisk();
    database = DataDatabase(NativeDatabase.memory().interceptWith(disk));
    transport = FakeTransport(osmServices());
  });
  tearDown(() => database.close());

  Future<StopRepository> stops() async =>
      StopRepository(await EntityStore.open(database));
  Future<LegRepository> legs() async =>
      LegRepository(await EntityStore.open(database));

  /// The stops saved in the first day.
  Future<List<DayStop>> stored() async => (await stops()).stopsOfDay(days[0]);
  Future<List<String>> names() async => [
    for (final stop in await stored()) stop.name,
  ];

  /// The names of the plans of a stop, by letter.
  Future<List<String>> planNames(int stop) async => [
    for (final plan in await (await stops()).plansOf(slots[stop])) plan.name,
  ];
  Future<DayLeg> firstLeg() async =>
      (await (await legs()).legsOfDay(days[0], await stored())).first;

  /// A trip of two days without dates. On the first the stops [at], of one
  /// hour each: without a position no route is calculated.
  Future<void> createTrip([
    List<(String, Coordinates?)> at = const [
      ('Uffizi', null),
      ('Duomo', null),
      ('Pitti', null),
    ],
  ]) async {
    final store = await EntityStore.open(database);
    final trips = TripRepository(store);
    trip = await trips.createTrip(
      const TripDraft(
        type: SegmentType.itinerary,
        name: 'Firenze',
        dayCount: 2,
        timezone: 'Europe/Rome',
        currency: 'EUR',
      ),
    );
    days = [for (final day in await trips.days(trip)) day.id];
    slots = [
      for (final (name, coordinates) in at)
        await StopRepository(store).addStop(
          tripId: trip,
          dayId: days[0],
          name: name,
          durationMin: 60,
          place: coordinates == null
              ? null
              : PlaceSnapshot(name: name, coordinates: coordinates),
        ),
    ];
  }

  Future<void> addPlan(int stop, String name, [Coordinates? at]) async =>
      (await stops()).addPlan(
        tripId: trip,
        slotId: slots[stop],
        name: name,
        place: at == null ? null : PlaceSnapshot(name: name, coordinates: at),
      );

  /// The minutes of the only leg saved, also once its stops are apart.
  Future<Object?> legMinutes() async {
    final store = await EntityStore.open(database);
    return (await store.list(EntityKinds.leg)).single.fields['durationMin'];
  }

  /// Adds an alternative of the first leg for each of [modes].
  Future<void> addLegPlans(List<LegMode> modes) async {
    for (final mode in modes) {
      await (await legs()).addPlan(
        tripId: trip,
        dayId: days[0],
        leg: await firstLeg(),
        mode: mode,
      );
    }
  }

  /// The first leg takes 20 minutes on foot, entered by hand.
  Future<void> enterDuration() async => (await legs()).setDuration(
    tripId: trip,
    dayId: days[0],
    leg: await firstLeg(),
    mode: LegMode.walk,
    minutes: 20,
  );

  Future<void> openTrip(
    WidgetTester tester, {
    Size size = _phone,
    bool screenReader = false,
    FakePlaces? places,
    List<Override> overrides = const [],
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await pumpItinerea(
      tester,
      database: database,
      transport: transport,
      places: places,
      overrides: [
        routingProvider.overrideWithValue(FakeRouting()),
        ...overrides,
      ],
    );
    if (screenReader) {
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(accessibleNavigation: true);
    }
    await tapKey(tester, 'trip-${trip.value}');
  }

  /// The messages at the bottom that can be read: not those behind a sheet
  /// or a dialog.
  List<String> messages(WidgetTester tester) {
    final read = <String>[];
    for (final bar in find.byType(SnackBar).evaluate()) {
      final text = find
          .descendant(
            of: find.byElementPredicate((element) => element == bar),
            matching: find.byType(Text),
          )
          .first;
      if (text.hitTestable().evaluate().isEmpty) continue;
      read.add(tester.widget<Text>(text).data!);
    }
    return read;
  }

  /// Longer than an error stays.
  Future<void> letErrorGo(WidgetTester tester) async {
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
  }

  /// The [error] is read at once, and nothing else; then what was there
  /// before.
  Future<void> expectError(
    WidgetTester tester, {
    String error = _error,
    List<String> then = const [],
  }) async {
    expect(messages(tester), [error]);
    await letErrorGo(tester);
    expect(messages(tester), then);
  }

  /// Taps the button [label] of the message that can be read.
  Future<void> tapMessage(WidgetTester tester, String label) async {
    await tester.tap(find.text(label).hitTestable());
    await tester.pumpAndSettle();
  }

  String legKey(int from, int to) =>
      'leg-${slots[from].value}-${slots[to].value}';
  Future<void> openStop(WidgetTester tester, int index) =>
      tapKey(tester, 'stop-${slots[index].value}');
  Future<void> openPlans(WidgetTester tester, int stop) =>
      tapKey(tester, 'plans-${slots[stop].value}');

  /// Opens the trip and, on the map of its first day, the card of the hotel.
  Future<void> openHotel(WidgetTester tester, Size size) async {
    await openTrip(tester, size: size, places: FakePlaces([_hotel]));
    if (size == _phone) await tapKey(tester, 'tripTabMap');
    await toggleLayers(tester, [PoiLayer.hotels]);
    await tester.tap(find.byKey(Key('mapPlace-${_hotel.id}')));
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
  }

  /// Deletes a stop from its menu in the list.
  Future<void> deleteStop(WidgetTester tester, String name) async {
    await tester.longPress(find.text(name).first);
    await tester.pumpAndSettle();
    await tapKey(tester, 'menuDeleteStop');
  }

  /// Moves a stop to the second day from its menu in the list.
  Future<void> moveStop(WidgetTester tester, String name) async {
    await tester.longPress(find.text(name).first);
    await tester.pumpAndSettle();
    await tapKey(tester, 'menuMoveStop');
    await tapKey(tester, 'moveToDay-2');
  }

  /// Drags the widget with [key] with the mouse.
  Future<void> drag(WidgetTester tester, String key, Offset offset) async {
    final gesture = await tester.startGesture(
      tester.getCenter(find.byKey(Key(key))),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump();
    for (var step = 0; step < 10; step++) {
      await gesture.moveBy(offset / 10);
      await tester.pump(const Duration(milliseconds: 16));
    }
    await gesture.up();
    await tester.pumpAndSettle();
  }

  Future<void> openMenu(WidgetTester tester, String entry) async {
    await tapKey(tester, 'tripMenu');
    await tapKey(tester, entry);
  }

  /// What is inside the widget with [key].
  Finder inside(String key, Finder what) =>
      find.descendant(of: find.byKey(Key(key)), matching: what);

  /// The text in the field with [key].
  String textOf(WidgetTester tester, String key) => tester
      .widget<EditableText>(inside(key, find.byType(EditableText)))
      .controller
      .text;

  /// Puts the cursor in the field with [key].
  Future<void> touch(WidgetTester tester, String key) async {
    await tester.ensureVisible(find.byKey(Key(key)));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(Key(key)));
    await tester.pumpAndSettle();
  }

  /// Writes [text] in the field with [key], then "done".
  Future<void> enter(WidgetTester tester, String key, String text) async {
    await tester.ensureVisible(find.byKey(Key(key)));
    await tester.enterText(find.byKey(Key(key)), text);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
  }

  /// Writes [text] in the sheet that adds a stop, and lets it search.
  Future<void> search(WidgetTester tester, String text) async {
    await tester.enterText(find.byKey(const Key('newStopName')), text);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
  }

  bool touchable(String key) =>
      find.byKey(Key(key)).hitTestable().evaluate().isNotEmpty;

  Future<void> tapTryAgain(WidgetTester tester) async {
    await tester.ensureVisible(find.text('Try again'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
  }

  Future<void> chooseDublin(WidgetTester tester) async {
    await tester.enterText(find.byKey(const Key('timezoneSearch')), 'Dublin');
    await tester.pumpAndSettle();
    await tapKey(tester, 'timezone-Europe/Dublin');
  }

  bool shows(String key) => find.byKey(Key(key)).evaluate().isNotEmpty;

  final changes = <_Change>[
    (
      'another order',
      (tester) => drag(tester, 'drag-${slots[2].value}', const Offset(0, -80)),
      (tester) =>
          tester.getTopLeft(find.text('Pitti')).dy <
          tester.getTopLeft(find.text('Duomo')).dy,
    ),
    (
      '"Move to…"',
      (tester) => moveStop(tester, 'Duomo'),
      (tester) => find.text('Duomo').evaluate().isEmpty,
    ),
    (
      'the kind of trip',
      (tester) async {
        await tapKey(tester, 'dayMenu');
        await tapKey(tester, 'dayChangeKind');
        await tapKey(tester, 'roadtripByCar');
      },
      (tester) => shows('dayRoadtrip'),
    ),
    (
      'the start',
      (tester) async {
        await tapKey(tester, 'dayMenu');
        await tapKey(tester, 'dayChangeStart');
        await tester.tap(find.byIcon(Icons.keyboard_outlined));
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextFormField).first, '7');
        await tester.tap(find.text('OK'));
        await tester.pumpAndSettle();
      },
      (tester) => find.text('Starts at 7:00 AM').evaluate().isNotEmpty,
    ),
    (
      'the time zone',
      (tester) async {
        await tapKey(tester, 'dayMenu');
        await tapKey(tester, 'dayChangeTimezone');
        await chooseDublin(tester);
      },
      (tester) => shows('dayTimezoneNote'),
    ),
    (
      'the time zone of the trip',
      (tester) async {
        await openMenu(tester, 'tripChangeTimezone');
        await chooseDublin(tester);
      },
      (tester) => shows('dayTimezoneNote'),
    ),
  ];

  group('an error is read at once also with "Restore" on the screen', () {
    for (final reader in [false, true]) {
      testWidgets('in a day${reader ? ', with a screen reader' : ''}', (
        tester,
      ) async {
        await createTrip();
        await openTrip(tester, screenReader: reader);
        await deleteStop(tester, 'Uffizi');
        await breakDisk(database);

        await deleteStop(tester, 'Duomo');

        await expectError(tester, then: ['"Uffizi" deleted']);
        expect(await names(), ['Duomo', 'Pitti']);
        expect(find.text('Duomo'), findsOneWidget);
      });
    }

    for (final (what, change, isDone) in changes) {
      testWidgets('in a day, for $what', (tester) async {
        await createTrip();
        await openTrip(tester);
        await deleteStop(tester, 'Uffizi');
        await breakDisk(database);

        await change(tester);

        await expectError(tester, then: ['"Uffizi" deleted']);
        // The day as it is saved.
        expect(await names(), ['Duomo', 'Pitti']);
        expect(isDone(tester), isFalse);
      });
    }

    for (final (device, size) in _devices) {
      testWidgets('in the details of a stop on $device', (tester) async {
        await createTrip();
        await openTrip(tester, size: size);
        await deleteStop(tester, 'Uffizi');
        await openStop(tester, 1);
        await breakDisk(database);

        await tapKey(tester, 'stopLonger');

        await expectError(tester, then: ['"Uffizi" deleted']);
        expect(
          tester.widget<Text>(find.byKey(const Key('stopDurationValue'))).data,
          '1 h',
        );
      });

      testWidgets('in the details of a leg on $device', (tester) async {
        await createTrip();
        await enterDuration();
        await openTrip(tester, size: size);
        await tapKey(tester, legKey(0, 1));
        await tapKey(tester, 'legMode-bus');
        await breakDisk(database);

        await tapKey(tester, 'legMode-train');

        await expectError(tester, then: ['Duration entered by hand removed']);
        expect((await firstLeg()).chosenMode, LegMode.bus);
      });

      testWidgets('with the alternatives of a leg on $device', (tester) async {
        await createTrip();
        await addLegPlans([LegMode.bus, LegMode.taxi]);
        await openTrip(tester, size: size);
        final plans = legKey(0, 1).replaceFirst('leg', 'legPlans');
        await tapKey(tester, plans);
        await tapKey(tester, 'removePlan-c');
        await breakDisk(database);

        await tapKey(tester, plans);
        await tapKey(tester, 'plan-b');

        await expectError(tester, then: ['Plan C removed']);
        expect((await firstLeg()).plan, Plan.a);
      });
    }

    for (final (what, button) in [
      ('put in use', 'plan-b'),
      ('removed', 'removePlan-b'),
    ]) {
      testWidgets('when an alternative of a stop is $what', (tester) async {
        await createTrip();
        await addPlan(1, 'Museo');
        await openTrip(tester);
        await deleteStop(tester, 'Uffizi');
        await openPlans(tester, 1);
        await breakDisk(database);

        await tapKey(tester, button);

        await expectError(tester, then: ['"Uffizi" deleted']);
        expect(await names(), ['Duomo', 'Pitti']);
        expect(await planNames(1), ['Duomo', 'Museo']);
      });
    }

    testWidgets('in the dates of a trip, where "Save" stays free', (
      tester,
    ) async {
      await createTrip();
      await openTrip(tester);
      await deleteStop(tester, 'Uffizi');
      await openMenu(tester, 'tripEditDates');
      await tapKey(tester, 'moreDays');
      expect(messages(tester), ['"Uffizi" deleted']);
      expect(touchable('datesSave'), isTrue);
      await breakDisk(database);

      await tapKey(tester, 'datesSave');

      await expectError(tester, then: ['"Uffizi" deleted']);
      await repairDisk(database);
      await tapKey(tester, 'datesSave');
      expect(find.byKey(const Key('day-3')), findsOneWidget);
    });

    testWidgets('in a new trip, where "Next" and "Create" stay free', (
      tester,
    ) async {
      await createTrip();
      await openTrip(tester);
      await deleteStop(tester, 'Uffizi');
      // Also once the page is closed without a new trip.
      for (var i = 0; i < 2; i++) {
        await tester.pageBack();
        await tester.pumpAndSettle();
        await tapKey(tester, 'newTrip');
        expect(messages(tester), ['"Uffizi" deleted']);
        expect(touchable('newTripNext'), isTrue);
      }
      await tapKey(tester, 'newTripNext');
      // Above the keyboard, "Next" under the message.
      tester.view.viewInsets = const FakeViewPadding(bottom: 300);
      await tester.pumpAndSettle();
      final next = tester.getRect(find.byKey(const Key('newTripNext')));
      expect(next.bottom, lessThanOrEqualTo(_phone.height - 300));
      expect(
        tester.getRect(find.text('Restore').hitTestable()).bottom,
        lessThanOrEqualTo(next.top),
      );
      tester.view.resetViewInsets();
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('tripName')), 'Siena');
      await tester.tap(find.text('Number of days only'));
      await tester.pumpAndSettle();
      await tapKey(tester, 'newTripNext');
      expect(touchable('newTripCreate'), isTrue);
      await breakDisk(database);

      await tapKey(tester, 'newTripCreate');

      await expectError(
        tester,
        error: 'The trip could not be saved. Try again.',
        then: ['"Uffizi" deleted'],
      );
      await repairDisk(database);
      await tapKey(tester, 'newTripCreate');
      expect(messages(tester), ['"Siena" created']);
    });

    testWidgets('and a screen reader reads it once, in the details too', (
      tester,
    ) async {
      await createTrip();
      await openTrip(tester, screenReader: true);
      await openStop(tester, 1);
      await breakDisk(database);

      await tapKey(tester, 'stopLonger');
      expect(announced(_notSaved), 1);
      await letErrorGo(tester);
      expect(announced(_notSaved), 0);

      // The field says it too, only to who gets there.
      await enter(tester, 'stopName', 'Battistero');
      expect(inside('stopName', find.text(_notSaved)), findsOneWidget);
      expect(announced(_notSaved), 1);
    });
  });

  group('in a sheet, until a change is saved, the error is a line', () {
    testWidgets('in the route preferences', (tester) async {
      await createTrip();
      await openTrip(tester);
      await openMenu(tester, 'tripRoutePreferences');
      bool avoided() => tester
          .widget<SwitchListTile>(find.byKey(const Key('tripAvoidHighways')))
          .value;
      await breakDisk(database);

      await tapKey(tester, 'tripAvoidHighways');
      await tester.pump(const Duration(minutes: 1));
      await tester.pumpAndSettle();

      expect(find.text(_error).hitTestable(), findsOneWidget);
      expect(announced(_error), 1);
      expect(avoided(), isFalse);
      await repairDisk(database);
      await tapKey(tester, 'tripAvoidHighways');
      expect(find.text(_error), findsNothing);
      expect(avoided(), isTrue);
    });

    testWidgets('among the means of an alternative, added once', (
      tester,
    ) async {
      await createTrip();
      await openTrip(tester);
      await tapKey(tester, legKey(0, 1));
      await tapKey(tester, 'legPlans');
      await tapKey(tester, 'addPlan');
      await breakDisk(database);

      await tapKey(tester, 'newPlanMode-car');
      await tester.pump(const Duration(minutes: 1));
      await tester.pumpAndSettle();

      expect(find.text(_error).hitTestable(), findsOneWidget);
      expect(announced(_error), 1);
      await repairDisk(database);
      await tester.tap(find.byKey(const Key('newPlanMode-car')));
      await tester.tap(find.byKey(const Key('newPlanMode-car')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('newPlanMode-car')), findsNothing);
      expect((await firstLeg()).alternatives, hasLength(1));
    });
  });

  group('"Restore" that is not saved says so and is offered again:', () {
    /// With [done] on the screen: a first try that fails, then a second one
    /// that brings [back] what it should.
    Future<void> expectSecondTry(
      WidgetTester tester, {
      required String done,
      required Future<bool> Function() back,
      String button = 'Restore',
    }) async {
      expect(messages(tester), [done]);
      await breakDisk(database);
      await tapMessage(tester, button);

      await expectError(tester, then: [done]);
      expect(await back(), isFalse);
      await repairDisk(database);
      await tapMessage(tester, button);
      expect(await back(), isTrue);
      expect(messages(tester), isEmpty);
    }

    testWidgets('a stop', (tester) async {
      await createTrip();
      await openTrip(tester);
      await deleteStop(tester, 'Uffizi');

      await expectSecondTry(
        tester,
        done: '"Uffizi" deleted',
        back: () async => (await names()).first == 'Uffizi',
      );
      expect(find.text('Uffizi'), findsOneWidget);
    });

    testWidgets('an alternative of a stop', (tester) async {
      await createTrip();
      await addPlan(1, 'Museo');
      await openTrip(tester);
      await openPlans(tester, 1);
      await tapKey(tester, 'removePlan-b');

      await expectSecondTry(
        tester,
        done: 'Plan B removed',
        back: () async => (await planNames(1)).contains('Museo'),
      );
    });

    testWidgets('an alternative of a leg', (tester) async {
      await createTrip();
      await addLegPlans([LegMode.bus]);
      await openTrip(tester);
      await tapKey(tester, legKey(0, 1).replaceFirst('leg', 'legPlans'));
      await tapKey(tester, 'removePlan-b');

      await expectSecondTry(
        tester,
        done: 'Plan B removed',
        back: () async => (await firstLeg()).alternatives.isNotEmpty,
      );
    });

    for (final (device, size) in _devices) {
      testWidgets('the means of a leg on $device', (tester) async {
        await createTrip();
        await enterDuration();
        await openTrip(tester, size: size);
        await tapKey(tester, legKey(0, 1));
        await tapKey(tester, 'legMode-bus');

        await expectSecondTry(
          tester,
          done: 'Duration entered by hand removed',
          back: () async => (await firstLeg()).durationMin == 20,
        );
      });

      testWidgets('"Undo" of a place of the map on $device', (tester) async {
        await createTrip([('Duomo', _duomo)]);
        await openHotel(tester, size);
        await tester.tap(find.byKey(const Key('placeAdd')));
        // The route to it is calculated for ever.
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));
        expect(await names(), ['Duomo', 'Hotel Spagna']);
        expect(messages(tester), ['Hotel Spagna added to day 1']);
        await breakDisk(database);

        // One message goes, then the next one comes.
        Future<void> nextMessage() async {
          for (var i = 0; i < 10; i++) {
            await tester.pump(const Duration(milliseconds: 100));
          }
        }

        await tester.tap(find.text('Undo').hitTestable());
        await nextMessage();
        expect(messages(tester), [_error]);
        await tester.pump(const Duration(seconds: 4));
        await nextMessage();
        expect(messages(tester), ['Hotel Spagna added to day 1']);
        await repairDisk(database);
        await tapMessage(tester, 'Undo');
        expect(await names(), ['Duomo']);
        expect(messages(tester), isEmpty);
      });
    }
  });

  group('a sheet stays open with what was written or chosen:', () {
    testWidgets('a new stop, then added once', (tester) async {
      await createTrip();
      await openTrip(tester);
      await tapKey(tester, 'addStop');
      await search(tester, 'Pranzo');
      await breakDisk(database);

      await tapKey(tester, 'newStopAdd');

      expect(touchable('newStopAdd'), isTrue);
      expect(textOf(tester, 'newStopName'), 'Pranzo');
      expect(find.text(_notSaved).hitTestable(), findsOneWidget);
      expect(announced(_notSaved), 1);
      expect(messages(tester), isEmpty);
      await repairDisk(database);
      await tester.tap(find.text('Try again'));
      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('newStopName')), findsNothing);
      expect(find.byType(TripScreen), findsOneWidget);
      expect(await names(), ['Uffizi', 'Duomo', 'Pitti', 'Pranzo']);
    });

    testWidgets('a new stop, without the error once another is written', (
      tester,
    ) async {
      await createTrip();
      await openTrip(tester);
      await tapKey(tester, 'addStop');
      await search(tester, 'Pranzo');
      await breakDisk(database);
      await tapKey(tester, 'newStopAdd');
      expect(find.text('Try again'), findsOneWidget);

      // "Try again" would add the first one.
      await search(tester, 'Cena');

      expect(find.text('Try again'), findsNothing);
      expect(find.text(_notSaved), findsNothing);
    });

    testWidgets('a place found, without searching it again', (tester) async {
      await createTrip();
      await openTrip(tester);
      await tapKey(tester, 'addStop');
      await search(tester, 'Uffizi');
      await breakDisk(database);

      await tapKey(tester, 'placeSuggestion-0');

      expect(touchable('placeSuggestion-0'), isTrue);
      expect(find.text(_notSaved).hitTestable(), findsOneWidget);
      await repairDisk(database);
      await tapTryAgain(tester);
      expect((await names()).last, 'Galleria degli Uffizi');
      expect(
        transport.requests.where((uri) => uri.path == '/api/'),
        hasLength(1),
      );
    });

    testWidgets('the last place found, with the error in sight', (
      tester,
    ) async {
      await createTrip();
      await openTrip(tester, size: const Size(390, 420));
      await tapKey(tester, 'addStop');
      await search(tester, 'Uffizi');
      await breakDisk(database);
      final last = find.byType(ListTile).last;
      await tester.ensureVisible(last);
      await tester.pumpAndSettle();

      await tester.tap(last);
      await tester.pumpAndSettle();

      expect(find.text(_notSaved).hitTestable(), findsOneWidget);
      expect(find.text('Try again').hitTestable(), findsOneWidget);
    });

    testWidgets('an alternative of a stop', (tester) async {
      await createTrip();
      await openTrip(tester);
      await openStop(tester, 1);
      await tapKey(tester, 'stopPlans');
      await tapKey(tester, 'addPlan');
      await search(tester, 'Parco');
      await breakDisk(database);

      await tapKey(tester, 'newStopAdd');

      expect(textOf(tester, 'newStopName'), 'Parco');
      expect(find.text(_notSaved).hitTestable(), findsOneWidget);
      await repairDisk(database);
      await tapKey(tester, 'newStopAdd');
      expect(find.byKey(const Key('newStopName')), findsNothing);
      expect(await planNames(1), ['Duomo', 'Parco']);
    });

    testWidgets('the place of a stop', (tester) async {
      await createTrip();
      await openTrip(tester);
      await openStop(tester, 0);
      await tapKey(tester, 'stopFindPlace');
      await breakDisk(database);

      await tapKey(tester, 'placeSuggestion-0');

      expect(touchable('placeSuggestion-0'), isTrue);
      expect(find.text(_notSaved).hitTestable(), findsOneWidget);
      await repairDisk(database);
      await tapTryAgain(tester);
      expect(find.byKey(const Key('newStopName')), findsNothing);
      expect((await stored()).first.place!.osmId, 'W477279033');
    });

    testWidgets('closed while it saves, the error is at the bottom', (
      tester,
    ) async {
      await createTrip();
      await openTrip(tester);
      final answer = disk.answer = Completer<void>();
      await tapKey(tester, 'addStop');
      await search(tester, 'Pranzo');
      await tapKey(tester, 'newStopAdd');
      await tester.tapAt(const Offset(195, 20));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('newStopName')), findsNothing);

      answer.completeError(diskFull);
      await tester.pumpAndSettle();

      await expectError(tester);
    });
  });

  group('a stop deleted meanwhile', () {
    testWidgets('closes the search of its place', (tester) async {
      await createTrip();
      await openTrip(tester);
      await openStop(tester, 0);
      final answer = disk.answer = Completer<void>();
      await tapKey(tester, 'stopDelete');
      await tapKey(tester, 'stopFindPlace');
      answer.complete();
      await tester.pumpAndSettle();

      await tapKey(tester, 'placeSuggestion-0');

      expect(tester.takeException(), isNull);
      expect(find.byKey(const Key('newStopName')), findsNothing);
      expect(await names(), ['Duomo', 'Pitti']);
    });

    testWidgets('has nothing more to undo', (tester) async {
      await createTrip([('Duomo', _duomo)]);
      await openHotel(tester, _phone);
      await tapKey(tester, 'placeAdd');
      final added = (await stored()).last.slotId;
      await (await stops()).deleteStop(added);

      await tapMessage(tester, 'Undo');

      expect(tester.takeException(), isNull);
      expect(messages(tester), isEmpty);
    });

    testWidgets('is not back in the list if it is dragged', (tester) async {
      await createTrip();
      await openTrip(tester);
      final answer = disk.answer = Completer<void>();
      await deleteStop(tester, 'Pitti');
      await drag(tester, 'drag-${slots[2].value}', const Offset(0, -80));
      answer.complete();
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(await names(), ['Uffizi', 'Duomo']);
      expect(shows('stop-${slots[2].value}'), isFalse);
      expect(messages(tester), ['"Pitti" deleted']);
    });
  });

  group('the screen shows what is saved:', () {
    for (final (how, leave, comeBack) in <_Leave>[
      (
        'the trip is closed',
        (tester) => tester.tap(find.byType(BackButton)),
        (tester) => tapKey(tester, 'trip-${trip.value}'),
      ),
      (
        'another day is opened',
        (tester) => tapKey(tester, 'day-2'),
        (tester) => tapKey(tester, 'day-1'),
      ),
    ]) {
      for (final (what, change, isDone) in changes) {
        testWidgets('$what, if $how before the disk answers', (tester) async {
          await createTrip();
          await openTrip(tester);
          // Read now: the slow disk would answer nothing else.
          await tapKey(tester, 'day-2');
          await tapKey(tester, 'day-1');
          final answer = disk.answer = Completer<void>();
          await change(tester);
          await leave(tester);
          await tester.pumpAndSettle();
          expect(shows('stop-${slots[0].value}'), isFalse);
          answer.complete();
          await tester.pumpAndSettle();

          await comeBack(tester);

          expect(shows('stop-${slots[0].value}'), isTrue);
          expect(isDone(tester), isTrue);
        });
      }
    }

    testWidgets('no minutes, if another means takes those just written', (
      tester,
    ) async {
      await createTrip();
      await openTrip(tester, size: _desktop);
      await tapKey(tester, legKey(0, 1));
      await tester.enterText(find.byKey(const Key('legMinutes')), '25');

      // On a desktop a click elsewhere leaves the field, which saves.
      await tapKey(tester, 'legMode-bus');
      expect(await legMinutes(), isNull);
      expect(textOf(tester, 'legMinutes'), isEmpty);

      await tapMessage(tester, 'Restore');
      expect(await legMinutes(), 25);
      expect(textOf(tester, 'legMinutes'), '25');
    }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

    testWidgets('a plan comes in use with its routes, or not at all', (
      tester,
    ) async {
      await createTrip([('Uffizi', _uffizi), ('Duomo', _duomo)]);
      await addPlan(1, 'Pisa', const Coordinates(lat: 43.72302, lon: 10.39664));
      final leg = await firstLeg();
      await (await legs()).saveEditedRoute(
        tripId: trip,
        dayId: days[0],
        leg: leg,
        profile: null,
        route: leg.routeOf(
          const RouteCalculation(
            geometry: florenceSienaLine,
            durationMin: 12,
            distanceM: 3000,
          ),
          mode: LegMode.walk,
          provider: 'valhalla-fossgis',
          now: DateTime.now(),
          waypoints: const [_uffizi],
        ),
      );
      await openTrip(tester);
      await openPlans(tester, 1);
      await tapKey(tester, 'plan-b');
      // The plan can be saved, the route cannot.
      await breakDisk(database, when: "NEW.fields LIKE '%\"route\"%'");

      await tapKey(tester, 'recalculatePlanRoute');

      await expectError(tester);
      expect(await names(), ['Uffizi', 'Duomo']);
      expect(find.text('Pisa'), findsNothing);
    });

    testWidgets('a stop whose day is gone comes back on the last one', (
      tester,
    ) async {
      await createTrip([('Uffizi', null)]);
      await (await stops()).addStop(
        tripId: trip,
        dayId: days[1],
        name: 'Siena',
      );
      await openTrip(tester);
      await tapKey(tester, 'day-2');
      await deleteStop(tester, 'Siena');
      await TripRepository(await EntityStore.open(database))
          .changeDates(trip, startDate: null, dayCount: 1, removedStops: null);
      ProviderScope.containerOf(tester.element(find.byType(TripScreen)))
          .invalidate(tripDaysProvider(trip));
      await tester.pumpAndSettle();
      // It can come back, but not be moved: neither of the two is done.
      await breakDisk(database, when: "NEW.fields LIKE '%\"dayId\"%'");

      await tapMessage(tester, 'Restore');
      await expectError(tester, then: ['"Siena" deleted']);
      await repairDisk(database);
      await tapMessage(tester, 'Restore');

      expect(await names(), ['Uffizi', 'Siena']);
      expect(find.text('Siena'), findsOneWidget);
      expect(messages(tester), ['Siena added to day 1']);
    });

    testWidgets('with 4 plans again, the one removed cannot come back', (
      tester,
    ) async {
      await createTrip();
      for (final name in ['B', 'C', 'D']) {
        await addPlan(1, name);
      }
      await openTrip(tester);
      await openPlans(tester, 1);
      await tapKey(tester, 'removePlan-d');
      await addPlan(1, 'Another D');

      await tapMessage(tester, 'Restore');

      await expectError(
        tester,
        error: 'There are already 4 plans: this one cannot be restored.',
      );
    });
  });

  // Otherwise it would save the old value again when it is left.
  group('a field with the cursor in it, and nothing written, shows', () {
    for (final (device, size) in _devices) {
      testWidgets('the name of another plan, on $device', (tester) async {
        await createTrip();
        await addPlan(1, 'Museo');
        await openTrip(tester, size: size);
        await openStop(tester, 1);
        await touch(tester, 'stopName');

        await tapKey(tester, 'stopPlans');
        await tapKey(tester, 'plan-b');
        expect(textOf(tester, 'stopName'), 'Museo');
        await tapKey(tester, 'closeStopDetail');

        expect(find.byType(StopDetailPanel), findsNothing);
        expect(await planNames(1), ['Duomo', 'Museo']);
      });

      testWidgets('that another means has no minutes, on $device', (
        tester,
      ) async {
        await createTrip();
        await enterDuration();
        await openTrip(tester, size: size);
        await tapKey(tester, legKey(0, 1));
        await touch(tester, 'legMinutes');

        await tapKey(tester, 'legMode-bus');
        expect(textOf(tester, 'legMinutes'), isEmpty);
        await tapKey(tester, 'closeLegDetail');

        expect(find.byType(LegPanel), findsNothing);
        expect((await firstLeg()).durationMin, isNull);
      });

      testWidgets('so also after the same minutes in another way, on $device', (
        tester,
      ) async {
        await createTrip();
        await enterDuration();
        await openTrip(tester, size: size);
        await tapKey(tester, legKey(0, 1));
        await touch(tester, 'legHours');
        expect(textOf(tester, 'legHours'), '0');
        await tester.enterText(find.byKey(const Key('legHours')), '');

        await tapKey(tester, 'legMode-bus');
        expect(textOf(tester, 'legMinutes'), isEmpty);
        await tapKey(tester, 'closeLegDetail');

        expect((await firstLeg()).durationMin, isNull);
      });

      testWidgets('so also after minutes that came back by themselves, on '
          '$device', (tester) async {
        await createTrip();
        await enterDuration();
        await openTrip(tester, size: size);
        await tapKey(tester, legKey(0, 1));
        await tapKey(tester, 'legMode-bus');
        await touch(tester, 'legMinutes');
        await tester.enterText(find.byKey(const Key('legMinutes')), '20');

        await tapMessage(tester, 'Restore');
        expect((await firstLeg()).durationMin, 20);
        await tapKey(tester, 'legMode-tram');
        expect(textOf(tester, 'legMinutes'), isEmpty);
        await tapKey(tester, 'closeLegDetail');

        expect((await firstLeg()).durationMin, isNull);
      });

      testWidgets('the hours that arrive from OpenStreetMap, on $device', (
        tester,
      ) async {
        const hours = 'Tu-Su 08:15-18:30; Mo off; Jan 1 off; Dec 25 off';
        await createTrip();
        await (await stops()).setPlace(
          (await stored())[1].stopId,
          const PlaceSnapshot(
            name: 'Uffizi',
            coordinates: _uffizi,
            osmId: 'W23478542',
          ),
        );
        await openTrip(tester, size: size);
        await openStop(tester, 1);
        await touch(tester, 'stopOpeningHours');

        await tapKey(tester, 'placeDetailsRefresh');
        expect(textOf(tester, 'stopOpeningHours'), hours);
        await tapKey(tester, 'closeStopDetail');

        expect((await stored())[1].place!.openingHours, hours);
      });
    }
  });

  testWidgets('a text not saved stays when hours arrive from OpenStreetMap', (
    tester,
  ) async {
    await createTrip();
    await (await stops()).setPlace(
      (await stored())[1].stopId,
      const PlaceSnapshot(
        name: 'Uffizi',
        coordinates: _uffizi,
        osmId: 'W23478542',
      ),
    );
    await openTrip(tester);
    await openStop(tester, 1);
    await breakDisk(database);
    await enter(tester, 'stopOpeningHours', 'Mo-Fr 10:00-12:00');
    await repairDisk(database);

    await tapKey(tester, 'placeDetailsRefresh');

    Future<String?> hours() async => (await stored())[1].place!.openingHours;
    expect(await hours(), startsWith('Tu-Su 08:15'));
    expect(textOf(tester, 'stopOpeningHours'), 'Mo-Fr 10:00-12:00');
    await tapTryAgain(tester);
    expect(await hours(), 'Mo-Fr 10:00-12:00');
  });

  group('a message on the screen hides nothing for good:', () {
    /// Scrolls to the end the list that holds the widget with [key].
    Future<void> scrollToEnd(WidgetTester tester, String key) async {
      final position = Scrollable.of(tester.element(find.byKey(Key(key))))
          .position;
      // The end of a long list is known only once it is near.
      while (position.pixels < position.maxScrollExtent) {
        position.jumpTo(position.maxScrollExtent);
        await tester.pumpAndSettle();
      }
    }

    for (final (device, size) in _devices) {
      testWidgets('"Delete" in the details on $device', (tester) async {
        await createTrip();
        await openTrip(tester, size: size);
        await deleteStop(tester, 'Uffizi');
        await openStop(tester, 1);
        expect(messages(tester), ['"Uffizi" deleted']);

        await scrollToEnd(tester, 'stopDelete');

        expect(touchable('stopDelete'), isTrue);
      });

      testWidgets('the minutes of a leg, just written, on $device', (
        tester,
      ) async {
        await createTrip();
        await openTrip(tester, size: size);
        await tapKey(tester, legKey(0, 1));
        // A means with a timetable.
        await tapKey(tester, 'legMode-bus');
        await breakDisk(database);

        await enter(tester, 'legMinutes', '25');

        expect(messages(tester), [_error]);
        await scrollToEnd(tester, 'legMinutes');
        expect(touchable('legMinutes'), isTrue);
        expect(touchable('legDeparture'), isTrue);
      });

      testWidgets('"Add just the name" and the last time zone on $device', (
        tester,
      ) async {
        await createTrip();
        await TripRepository(await EntityStore.open(database)).setDestinations(
          trip,
          [for (var i = 0; i < 12; i++) PlaceSnapshot(name: 'City $i')],
        );
        await openTrip(tester, size: size);
        await deleteStop(tester, 'Uffizi');

        await openMenu(tester, 'tripDestinations');
        await enter(tester, 'destinationName', 'Nara');
        await scrollToEnd(tester, 'destinationAddName');
        expect(messages(tester), ['"Uffizi" deleted']);
        expect(touchable('destinationAddName'), isTrue);
        await tester.pageBack();
        await tester.pumpAndSettle();

        await openMenu(tester, 'tripChangeTimezone');
        await scrollToEnd(
          tester,
          'timezone-${tester.widgetList<ListTile>(find.byType(ListTile)).map((tile) => tile.key).whereType<ValueKey<String>>().first.value.substring('timezone-'.length)}',
        );
        expect(messages(tester), ['"Uffizi" deleted']);
        expect(find.byType(ListTile).last.hitTestable(), findsOneWidget);
      });
    }
  });

  group('a field that could not be saved keeps its text, marked, and saves '
      'it again', () {
    Future<void> done(WidgetTester tester, String key) async {
      await tester.showKeyboard(find.byKey(Key(key)));
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
    }

    Future<void> goInAndOut(WidgetTester tester, String key) async {
      await tester.showKeyboard(find.byKey(Key(key)));
      await tester.pumpAndSettle();
      FocusManager.instance.primaryFocus!.unfocus();
      await tester.pumpAndSettle();
    }

    /// The details close without asking.
    Future<void> expectNothingToSave(WidgetTester tester) async {
      await tapKey(tester, 'closeStopDetail');
      expect(find.text(_leaveQuestion), findsNothing);
      expect(find.byType(StopDetailPanel), findsNothing);
    }

    Future<void> tryAgain(WidgetTester tester, String _) async {
      final size = tester.getSize(find.widgetWithText(TextButton, 'Try again'));
      expect(size.width, greaterThanOrEqualTo(48));
      expect(size.height, greaterThanOrEqualTo(48));
      await tapTryAgain(tester);
    }

    for (final (how, again) in [
      ('with Enter', done),
      ('when it is left', goInAndOut),
      ('with "Try again"', tryAgain),
    ]) {
      testWidgets('$how: the name of a stop', (tester) async {
        await createTrip();
        await openTrip(tester);
        await openStop(tester, 1);
        final mark = inside('stopName', find.text(_notSaved));
        await breakDisk(database);

        await enter(tester, 'stopName', 'Battistero');
        expect(textOf(tester, 'stopName'), 'Battistero');
        expect(mark, findsOneWidget);
        await expectError(tester);
        // The rest of the details shows what is saved.
        expect(
          find.descendant(
            of: find.byType(StopDetailPanel),
            matching: find.text('Duomo'),
          ),
          findsOneWidget,
        );

        await again(tester, 'stopName');
        expect(mark, findsOneWidget);
        await expectError(tester);
        expect(await names(), ['Uffizi', 'Duomo', 'Pitti']);

        await repairDisk(database);
        await again(tester, 'stopName');
        expect(mark, findsNothing);
        expect(await names(), ['Uffizi', 'Battistero', 'Pitti']);
        await breakDisk(database);
        await expectNothingToSave(tester);
      });

      testWidgets('$how: the minutes of a leg', (tester) async {
        await createTrip();
        await openTrip(tester);
        await tapKey(tester, legKey(0, 1));
        await breakDisk(database);

        await enter(tester, 'legMinutes', '25');
        expect(textOf(tester, 'legMinutes'), '25');
        expect(inside('legDuration', find.text(_notSaved)), findsOneWidget);
        await expectError(tester);

        await repairDisk(database);
        await again(tester, 'legMinutes');
        expect(find.text(_notSaved), findsNothing);
        expect((await firstLeg()).durationMin, 25);
      });
    }

    testWidgets('a new link comes back in its field', (tester) async {
      await createTrip();
      await openTrip(tester);
      await openStop(tester, 1);
      await breakDisk(database);

      await enter(tester, 'stopLinkAdd', 'www.uffizi.it');
      expect(textOf(tester, 'stopLinkAdd'), 'www.uffizi.it');
      expect(inside('stopLinkAdd', find.text(_notSaved)), findsOneWidget);

      await repairDisk(database);
      await tapTryAgain(tester);
      expect(textOf(tester, 'stopLinkAdd'), isEmpty);
      expect(find.text(_notSaved), findsNothing);
      expect((await stored())[1].links, [Uri.parse('https://www.uffizi.it')]);
    });

    testWidgets('unless the text saved is written again', (tester) async {
      await createTrip();
      await openTrip(tester);
      await openStop(tester, 1);
      await breakDisk(database);
      await enter(tester, 'stopName', 'Battistero');
      expect(find.text(_notSaved), findsOneWidget);

      await enter(tester, 'stopName', 'Duomo');

      expect(find.text(_notSaved), findsNothing);
      await expectNothingToSave(tester);
    });

    testWidgets('unless the text saved is written, after one saved in the '
        'same way', (tester) async {
      await createTrip();
      await openTrip(tester);
      await openStop(tester, 1);
      // Saved without the space.
      await enter(tester, 'stopName', 'Duomo ');
      await breakDisk(database);

      await enter(tester, 'stopName', 'Duomo');

      expect(find.text(_notSaved), findsNothing);
      await expectNothingToSave(tester);
    });

    for (final (field, saved, text) in [
      ('stopName', 'Duomo', 'Duomo '),
      ('stopCost', '25.00', '25'),
      ('stopCost', '25.00', ' '),
      ('stopPhone', '055 1234', ' 055 1234'),
      ('stopOpeningHours', '24/7', '24/7 '),
      ('stopWebsite', 'https://www.duomo.it', 'www.duomo.it'),
    ]) {
      final same = text != ' ';
      testWidgets('${same ? 'unless' : 'if not'} the value saved is written '
          'in another way: $field "$text"', (tester) async {
        await createTrip([('Uffizi', null), ('Duomo', _duomo)]);
        await openTrip(tester);
        await openStop(tester, 1);
        await enter(tester, field, saved);
        await breakDisk(database);

        await enter(tester, field, text);

        expect(find.text(_notSaved), same ? findsNothing : findsOneWidget);
        if (same) await expectNothingToSave(tester);
      });
    }

    testWidgets('and one written while another is saved stays, also if it is '
        'the text of before', (tester) async {
      await createTrip();
      await openTrip(tester);
      await openStop(tester, 1);
      final answer = disk.answer = Completer<void>();
      await enter(tester, 'stopName', 'Battistero');
      await touch(tester, 'stopName');
      await tester.enterText(find.byKey(const Key('stopName')), 'Duomo');

      answer.complete();
      await tester.pumpAndSettle();
      expect((await names())[1], 'Battistero');
      expect(textOf(tester, 'stopName'), 'Duomo');

      await tapKey(tester, 'closeStopDetail');
      expect((await names())[1], 'Duomo');
    });

    testWidgets('also the text of before, not saved after another was', (
      tester,
    ) async {
      await createTrip();
      await openTrip(tester);
      await openStop(tester, 1);
      final first = disk.answer = Completer<void>();
      await enter(tester, 'stopName', 'Battistero');
      await enter(tester, 'stopName', 'Duomo');
      final second = disk.answer = Completer<void>();

      first.complete();
      await tester.pumpAndSettle();
      second.completeError(diskFull);
      await tester.pumpAndSettle();

      expect((await names())[1], 'Battistero');
      expect(textOf(tester, 'stopName'), 'Duomo');
      expect(find.text(_notSaved), findsOneWidget);
    });

    testWidgets('also the text of before, written while two others are saved', (
      tester,
    ) async {
      await createTrip();
      await openTrip(tester);
      await openStop(tester, 1);
      final first = disk.answer = Completer<void>();
      await enter(tester, 'stopName', 'Battistero');
      await enter(tester, 'stopName', 'Museo');
      await touch(tester, 'stopName');
      await tester.enterText(find.byKey(const Key('stopName')), 'Duomo');
      final second = disk.answer = Completer<void>();

      first.complete();
      await tester.pumpAndSettle();
      second.completeError(diskFull);
      await tester.pumpAndSettle();
      expect((await names())[1], 'Battistero');
      expect(textOf(tester, 'stopName'), 'Duomo');

      disk.answer = null;
      await tapKey(tester, 'closeStopDetail');
      expect((await names())[1], 'Duomo');
    });

    testWidgets('also if the text saved first is read again meanwhile', (
      tester,
    ) async {
      await createTrip();
      await openTrip(tester);
      await openStop(tester, 1);
      final first = disk.answer = Completer<void>();
      await enter(tester, 'stopName', 'Battistero');
      await touch(tester, 'stopName');
      first.complete();
      // It is being read again, and is not shown yet.
      await tester.pump();
      final second = disk.answer = Completer<void>();
      tester.testTextInput.enterText('Museo');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();

      second.completeError(diskFull);
      await tester.pumpAndSettle();

      expect((await names())[1], 'Battistero');
      expect(textOf(tester, 'stopName'), 'Museo');
      expect(find.text(_notSaved), findsOneWidget);
    });

    testWidgets('but the value saved, written in another way, does not stay '
        'for another plan', (tester) async {
      await createTrip();
      await addPlan(1, 'Museo');
      await openTrip(tester);
      await openStop(tester, 1);
      await enter(tester, 'stopName', 'Duomo ');

      await tapKey(tester, 'stopPlans');
      await tapKey(tester, 'plan-b');

      expect(textOf(tester, 'stopName'), 'Museo');
      await tapKey(tester, 'closeStopDetail');
      expect(await planNames(1), ['Duomo', 'Museo']);
    });

    testWidgets('nor does the value being saved', (tester) async {
      await createTrip();
      await openTrip(tester);
      await openStop(tester, 1);
      final answer = disk.answer = Completer<void>();
      await enter(tester, 'stopName', 'Battistero');
      await enter(tester, 'stopName', 'Battistero ');

      answer.complete();
      await tester.pumpAndSettle();

      expect(textOf(tester, 'stopName'), 'Battistero');
    });

    for (final (field, sent, writing) in [
      ('stopName', 'Battistero', 'Battistero '),
      ('stopCost', '25', '25.0'),
    ]) {
      testWidgets('and what is being written is not touched: $field', (
        tester,
      ) async {
        await createTrip();
        await openTrip(tester);
        await openStop(tester, 1);
        final answer = disk.answer = Completer<void>();
        await enter(tester, field, sent);
        await touch(tester, field);
        await tester.enterText(find.byKey(Key(field)), writing);

        answer.complete();
        await tester.pumpAndSettle();

        expect(textOf(tester, field), writing);
        await expectNothingToSave(tester);
      });
    }

    testWidgets('nor a long website, written without https', (tester) async {
      await createTrip([('Uffizi', null), ('Duomo', _duomo)]);
      await openTrip(tester);
      await openStop(tester, 1);
      final site = 'www.duomo.it/'.padRight(500, 'a');

      await enter(tester, 'stopWebsite', site);

      expect((await stored())[1].place!.website, 'https://$site');
      await expectNothingToSave(tester);
    });
  });

  group('details with a field not saved', () {
    final question = find.text(_leaveQuestion);
    final places = FakePlaces([_hotel]);
    bool seen(Finder what) => what.evaluate().isNotEmpty;
    bool inTrip(WidgetTester _) => seen(find.byType(TripScreen));

    final _Details duomo = (
      of: 'a stop',
      open: (tester) => openStop(tester, 1),
      shown: () => find.byKey(Key('stopDetail-${slots[1].value}')),
      field: 'stopName',
      text: 'Battistero',
      when: _ofNames,
      saved: () async => (await planNames(1)).single,
    );
    final _Details walk = (
      of: 'a leg',
      open: (tester) => tapKey(tester, legKey(0, 1)),
      shown: () => find.byType(LegPanel),
      field: 'legMinutes',
      text: '25',
      when: _ofMinutes,
      saved: legMinutes,
    );

    /// Taps the cross of the details, which may have scrolled away.
    Future<void> tapCross(WidgetTester tester) async {
      final cross = find.byTooltip('Close');
      await tester.ensureVisible(cross);
      await tester.pumpAndSettle();
      await tester.tap(cross);
    }

    /// The ways to leave the details of the Duomo, or of the leg to it, and
    /// what is true once each one has done what it is for.
    final ways = <_Way>[
      for (final (device, size) in _devices) ...[
        ('the cross on $device', size, tapCross, inTrip),
        (
          'Esc on $device',
          size,
          (tester) => tester.sendKeyEvent(LogicalKeyboardKey.escape),
          inTrip,
        ),
        (
          '"back" on $device',
          size,
          (tester) => tester.binding.handlePopRoute(),
          (tester) => inTrip(tester) == (size == _phone),
        ),
      ],
      (
        'a tap above the sheet',
        _phone,
        (tester) => tester.tapAt(const Offset(195, 20)),
        inTrip,
      ),
      (
        'the sheet dragged down',
        _phone,
        (tester) => tester.flingFrom(
          tester.getTopLeft(find.byType(BottomSheet)) + const Offset(195, 20),
          const Offset(0, 500),
          2000,
        ),
        inTrip,
      ),
      (
        '"Move to…" in the list',
        _desktop,
        (tester) => moveStop(tester, 'Duomo'),
        (_) async => (await names()).length == 2,
      ),
      (
        'the stop dragged onto another day',
        _desktop,
        (tester) {
          final stop = 'stop-${slots[1].value}';
          return drag(
            tester,
            stop,
            tester.getCenter(find.byKey(const Key('day-2'))) -
                tester.getCenter(find.byKey(Key(stop))),
          );
        },
        (_) async => (await names()).length == 2,
      ),
      (
        'another stop',
        _desktop,
        (tester) => openStop(tester, 0),
        (_) => seen(find.byKey(Key('stopDetail-${slots[0].value}'))),
      ),
      (
        'another day',
        _desktop,
        (tester) => tapKey(tester, 'day-2'),
        (_) => !seen(find.byKey(Key('stop-${slots[0].value}'))),
      ),
      (
        'a place of the map',
        _desktop,
        (tester) async {
          await tester.tap(find.byKey(Key('mapPlace-${_hotel.id}')));
          await tester.pump(const Duration(seconds: 1));
        },
        (_) => seen(find.byKey(const Key('placeAdd'))),
      ),
      (
        'the arrow of the trip',
        _desktop,
        (tester) => tester.tap(find.byType(BackButton)),
        (tester) => !inTrip(tester),
      ),
    ];
    final waysOfStop = <_Way>[
      (
        '"Move to…" on a phone',
        _phone,
        (tester) => tapKey(tester, 'stopMove'),
        (tester) async {
          await tapKey(tester, 'moveToDay-2');
          return (await names()).length == 2;
        },
      ),
      (
        '"Move to…" on a desktop',
        _desktop,
        (tester) async {
          await tapKey(tester, 'stopMove');
          await tapKey(tester, 'moveToDay-2');
        },
        (_) async => (await names()).length == 2,
      ),
      (
        'a leg',
        _desktop,
        (tester) => tapKey(tester, legKey(0, 1)),
        (_) => seen(find.byType(LegPanel)),
      ),
    ];
    final waysOfLeg = <_Way>[
      (
        'another order of the stops',
        _desktop,
        (tester) =>
            drag(tester, 'drag-${slots[1].value}', const Offset(0, -30)),
        (_) async => (await names()).first == 'Duomo',
      ),
    ];

    /// Opens [details], on a disk where their field cannot be changed.
    Future<void> open(WidgetTester tester, _Details details, Size size) async {
      await createTrip([('Uffizi', null), ('Duomo', _duomo), ('Pitti', null)]);
      await enterDuration();
      await openTrip(tester, size: size, places: places);
      if (size == _desktop) await toggleLayers(tester, [PoiLayer.hotels]);
      await details.open(tester);
      await breakDisk(database, when: details.when);
    }

    /// Opens [details] and writes what cannot be saved.
    Future<void> write(WidgetTester tester, _Details details, Size size) async {
      await open(tester, details, size);
      await enter(tester, details.field, details.text);
      await letErrorGo(tester);
    }

    /// What was written is still there, marked, and nothing is asked.
    void expectWritten(WidgetTester tester, _Details details) {
      expect(question, findsNothing);
      expect(details.shown().hitTestable(), findsOneWidget);
      expect(textOf(tester, details.field), details.text);
      expect(find.text(_notSaved), findsOneWidget);
    }

    for (final (details, ways) in [
      (duomo, [...ways, ...waysOfStop]),
      (walk, [...ways, ...waysOfLeg]),
    ]) {
      final of = details.of;

      for (final (how, size, leave, done) in ways) {
        testWidgets('of $of, or with nothing written, never ask with $how', (
          tester,
        ) async {
          await open(tester, details, size);
          await touch(tester, details.field);

          await leave(tester);
          await tester.pumpAndSettle();

          expect(question, findsNothing);
          expect(details.shown(), findsNothing);
          expect(await done(tester), isTrue);
        });

        testWidgets('of $of save it now with $how, without asking', (
          tester,
        ) async {
          await write(tester, details, size);
          await repairDisk(database);

          await leave(tester);
          await tester.pumpAndSettle();

          expect(question, findsNothing);
          expect(details.shown(), findsNothing);
          expect(await done(tester), isTrue);
          expect('${await details.saved()}', details.text);
        });

        testWidgets('of $of ask with $how, if it still cannot be saved', (
          tester,
        ) async {
          await write(tester, details, size);
          final before = await details.saved();

          await leave(tester);
          await tester.pumpAndSettle();
          expect(question, findsOneWidget);
          expect(find.text(_lost), findsOneWidget);
          await tapKey(tester, 'editRouteStay');
          expectWritten(tester, details);

          await leave(tester);
          await tester.pumpAndSettle();
          await tapKey(tester, 'editRouteLeave');
          // Asked once, then what was asked for is done.
          expect(question, findsNothing);
          expect(details.shown(), findsNothing);
          expect(await done(tester), isTrue);
          expect(messages(tester), isEmpty);
          expect(await details.saved(), before);
        });
      }

      testWidgets('of $of stay if the question is closed without an answer', (
        tester,
      ) async {
        await write(tester, details, _phone);

        for (final close in [
          () => tester.sendKeyEvent(LogicalKeyboardKey.escape),
          () => tester.binding.handlePopRoute(),
          () => tester.tapAt(const Offset(20, 20)),
        ]) {
          await tapCross(tester);
          await tester.pumpAndSettle();
          expect(question, findsOneWidget);
          await close();
          await tester.pumpAndSettle();
          expectWritten(tester, details);
        }
      });

      testWidgets('of $of stay as they are if it is chosen again, or if '
          'another stop is moved', (tester) async {
        await write(tester, details, _desktop);

        await details.open(tester);
        expectWritten(tester, details);
        await moveStop(tester, 'Pitti');
        expect(await names(), ['Uffizi', 'Duomo']);
        expectWritten(tester, details);
      });
    }

    testWidgets('ask once about two of them', (tester) async {
      await createTrip();
      await openTrip(tester);
      await openStop(tester, 1);
      await breakDisk(database);
      await enter(tester, 'stopName', 'Battistero');
      await enter(tester, 'stopNote', 'By the south door');
      expect(find.text(_notSaved), findsNWidgets(2));

      await tapKey(tester, 'closeStopDetail');
      await tapKey(tester, 'editRouteLeave');

      expect(find.text(_leaveQuestion), findsNothing);
      expect(find.byType(StopDetailPanel), findsNothing);
    });

    testWidgets('do not ask about a value that was not valid before', (
      tester,
    ) async {
      await createTrip();
      // As from a file or another device: here it could not be written.
      await (await stops()).setPlace(
        (await stored())[1].stopId,
        const PlaceSnapshot(
          name: 'Duomo',
          coordinates: _duomo,
          website: 'no site',
        ),
      );
      await openTrip(tester);
      await openStop(tester, 1);

      await tapKey(tester, 'closeStopDetail');

      expect(find.text(_leaveQuestion), findsNothing);
      expect(duomo.shown(), findsNothing);
    });

    for (final (device, size) in _devices) {
      testWidgets('save it in its own plan before another one on $device', (
        tester,
      ) async {
        await createTrip();
        await addPlan(1, 'Museo');
        await openTrip(tester, size: size);
        await openStop(tester, 1);
        await breakDisk(database);
        await enter(tester, 'stopName', 'Battistero');
        await enter(tester, 'stopNote', 'By the south door');
        await letErrorGo(tester);
        await repairDisk(database);

        await tapKey(tester, 'stopPlans');
        await tapKey(tester, 'plan-b');

        expect(find.text(_leaveQuestion), findsNothing);
        expect(textOf(tester, 'stopName'), 'Museo');
        // Empty in both plans.
        expect(textOf(tester, 'stopNote'), isEmpty);
        await tapKey(tester, 'closeStopDetail');
        expect(
          [
            for (final plan in await (await stops()).plansOf(slots[1]))
              (plan.name, plan.note),
          ],
          [('Battistero', 'By the south door'), ('Museo', '')],
        );
      });

      testWidgets('save the minutes in their own plan on $device', (
        tester,
      ) async {
        await createTrip();
        await addLegPlans([LegMode.bus]);
        await openTrip(tester, size: size);
        await tapKey(tester, legKey(0, 1));
        await breakDisk(database);
        await enter(tester, 'legMinutes', '25');
        await letErrorGo(tester);
        await repairDisk(database);

        await tapKey(tester, 'legPlans');
        await tapKey(tester, 'plan-b');

        expect(find.text(_leaveQuestion), findsNothing);
        expect(textOf(tester, 'legMinutes'), isEmpty);
        await tapKey(tester, 'closeLegDetail');
        final leg = await firstLeg();
        expect((leg.plan, leg.durationMin), (Plan.b, null));
      });

      testWidgets('ask before another plan on $device', (tester) async {
        await createTrip();
        await addPlan(1, 'Museo');
        await openTrip(tester, size: size);
        await openStop(tester, 1);
        await breakDisk(database, when: _ofNames);
        await enter(tester, 'stopName', 'Battistero');

        // Only to look at them: nothing goes away.
        await tapKey(tester, 'stopPlans');
        expect(find.text(_leaveQuestion), findsNothing);
        await tapKey(tester, 'plan-b');
        await tapKey(tester, 'editRouteStay');
        expect(textOf(tester, 'stopName'), 'Battistero');
        await tapKey(tester, 'stopPlans');
        await tapKey(tester, 'plan-b');
        await tapKey(tester, 'editRouteLeave');
        expect(find.text(_leaveQuestion), findsNothing);

        // The text of a plan never ends up in another.
        expect(textOf(tester, 'stopName'), 'Museo');
        expect(await planNames(1), ['Duomo', 'Museo']);
      });

      testWidgets('ask also about the minutes of a leg on $device', (
        tester,
      ) async {
        await createTrip();
        await addLegPlans([LegMode.bus]);
        await openTrip(tester, size: size);
        await tapKey(tester, legKey(0, 1));
        await breakDisk(database, when: _ofMinutes);
        await enter(tester, 'legMinutes', '25');

        for (final leave in [
          ['closeLegDetail'],
          ['legPlans', 'plan-b'],
        ]) {
          for (final key in leave) {
            expect(find.text(_leaveQuestion), findsNothing);
            await tapKey(tester, key);
          }
          expect(find.text(_leaveQuestion), findsOneWidget);
          await tapKey(tester, 'editRouteStay');
          expect(textOf(tester, 'legMinutes'), '25');
        }
        expect((await firstLeg()).plan, Plan.a);
        await tapKey(tester, 'legPlans');
        await tapKey(tester, 'plan-b');
        await tapKey(tester, 'editRouteLeave');
        expect(find.text(_leaveQuestion), findsNothing);
        expect((await firstLeg()).plan, Plan.b);
        expect(textOf(tester, 'legMinutes'), isEmpty);
        await enter(tester, 'legMinutes', '25');
        await tapKey(tester, 'closeLegDetail');
        await tapKey(tester, 'editRouteLeave');

        expect(find.byType(LegPanel), findsNothing);
        expect((await firstLeg()).durationMin, isNull);
      });

      testWidgets('ask also about a text that is not valid on $device', (
        tester,
      ) async {
        await createTrip();
        await openTrip(tester, size: size);
        await openStop(tester, 1);
        await enter(tester, 'stopLinkAdd', 'not a link');

        await tapKey(tester, 'closeStopDetail');
        expect(find.text(_leaveQuestion), findsOneWidget);
        await tapKey(tester, 'editRouteStay');
        expect(textOf(tester, 'stopLinkAdd'), 'not a link');
        expect(find.text('Not a web address'), findsOneWidget);
        await tapKey(tester, 'closeStopDetail');
        await tapKey(tester, 'editRouteLeave');

        expect(find.byType(StopDetailPanel), findsNothing);
      });
    }

    testWidgets('ask before another plan of that stop in the list, not of '
        'another one', (tester) async {
      await createTrip();
      await addPlan(0, 'Accademia');
      await addPlan(1, 'Museo');
      await openTrip(tester, size: _desktop);
      await openStop(tester, 1);
      await breakDisk(database, when: _ofNames);
      await enter(tester, 'stopName', 'Battistero');

      await openPlans(tester, 0);
      await tapKey(tester, 'plan-b');
      expect(find.text(_leaveQuestion), findsNothing);
      expect(await names(), ['Accademia', 'Duomo', 'Pitti']);
      expect(textOf(tester, 'stopName'), 'Battistero');
      await openPlans(tester, 1);
      await tapKey(tester, 'plan-b');
      expect(find.text(_leaveQuestion), findsOneWidget);
    });

    for (final full in [true, false]) {
      testWidgets('wait for a save under way, and ask '
          '${full ? 'once if it fails' : 'nothing if it succeeds'}', (
        tester,
      ) async {
        await createTrip();
        await openTrip(tester);
        await openStop(tester, 1);
        final answer = disk.answer = Completer<void>();
        await enter(tester, 'stopName', 'Battistero');

        for (final close in [
          () => tapKey(tester, 'closeStopDetail'),
          () => tester.binding.handlePopRoute(),
          () => tester.sendKeyEvent(LogicalKeyboardKey.escape),
        ]) {
          await close();
          await tester.pumpAndSettle();
        }
        expect(question, findsNothing);
        expect(duomo.shown(), findsOneWidget);
        full ? answer.completeError(diskFull) : answer.complete();
        await tester.pumpAndSettle();

        expect(question, full ? findsOneWidget : findsNothing);
        if (full) await tapKey(tester, 'editRouteLeave');
        expect(question, findsNothing);
        expect(duomo.shown(), findsNothing);
        expect(find.byType(TripScreen), findsOneWidget);
        expect(await planNames(1), [if (full) 'Duomo' else 'Battistero']);
      });
    }

    for (final (what, keys) in [
      ('the move', ['stopMove', 'moveToDay-2']),
      ('another plan', ['stopPlans', 'plan-b']),
    ]) {
      testWidgets('stay, with what is saved, if then $what fails', (
        tester,
      ) async {
        await createTrip();
        await addPlan(1, 'Museo');
        await openTrip(tester, size: _desktop);
        await openStop(tester, 1);
        await breakDisk(database);
        await enter(tester, 'stopName', 'Battistero');
        await letErrorGo(tester);

        for (final key in [...keys, 'editRouteLeave']) {
          await tapKey(tester, key);
        }

        expect(question, findsNothing);
        expect(textOf(tester, 'stopName'), 'Duomo');
        expect(find.text(_notSaved), findsNothing);
        await expectError(tester);
        expect(await names(), ['Uffizi', 'Duomo', 'Pitti']);
      });
    }

    testWidgets('that go away by themselves save it, or say it is lost', (
      tester,
    ) async {
      await write(tester, duomo, _desktop);

      // On a phone they are not beside the day.
      tester.view.physicalSize = _phone;
      await tester.pumpAndSettle();
      expect(duomo.shown(), findsNothing);
      await expectError(tester, error: _lost);

      tester.view.physicalSize = _desktop;
      await tester.pumpAndSettle();
      await enter(tester, 'stopLinkAdd', 'not a link');
      tester.view.physicalSize = _phone;
      await tester.pumpAndSettle();
      await expectError(tester, error: _lost);

      tester.view.physicalSize = _desktop;
      await tester.pumpAndSettle();
      await enter(tester, 'stopName', 'Battistero');
      await letErrorGo(tester);
      await repairDisk(database);
      tester.view.physicalSize = _phone;
      await tester.pumpAndSettle();
      expect(messages(tester), isEmpty);
      expect(await planNames(1), ['Battistero']);
    });

    testWidgets('of a leg to a stop now deleted say it is lost, and ask '
        'nothing', (tester) async {
      await write(tester, walk, _desktop);

      await deleteStop(tester, 'Duomo');

      expect(question, findsNothing);
      expect(walk.shown(), findsNothing);
      await expectError(tester, error: _lost, then: ['"Duomo" deleted']);
    });
  });

  for (final (how, error) in [
    ('succeed', null),
    ('fail', diskFull),
    ('fail as nobody expected', _mistake),
  ]) {
    final full = error != null;
    group('"back" while a page saves waits for it to $how:', () {
      /// Saves with the button [key], and goes "back" before the disk answers.
      Future<void> saveAndGoBack(WidgetTester tester, String key) async {
        final answer = disk.answer = Completer<void>();
        await tapKey(tester, key);
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        full ? answer.completeError(error) : answer.complete();
        await tester.pumpAndSettle();
        // Those who make the app still see it.
        expect(tester.takeException(), error == _mistake ? _mistake : isNull);
      }

      /// "Back" closes the page with the button [key] again.
      Future<void> expectLeft(WidgetTester tester, String key) async {
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(shows(key), isFalse);
      }

      testWidgets('the dates of a trip', (tester) async {
        await createTrip();
        await openTrip(tester);
        await openMenu(tester, 'tripEditDates');
        await tapKey(tester, 'moreDays');

        await saveAndGoBack(tester, 'datesSave');

        expect(messages(tester), [if (full) _error]);
        expect(touchable('datesSave'), full);
        expect(find.text('3 days'), full ? findsOneWidget : findsNothing);
        expect(
          find.byKey(const Key('day-3')),
          full ? findsNothing : findsOneWidget,
        );
        if (full) await expectLeft(tester, 'datesSave');
      });

      testWidgets('a new trip', (tester) async {
        await createTrip();
        await openTrip(tester);
        await tester.pageBack();
        await tester.pumpAndSettle();
        await tapKey(tester, 'newTrip');
        await tapKey(tester, 'newTripNext');
        await tester.enterText(find.byKey(const Key('tripName')), 'Siena');
        await tester.tap(find.text('Number of days only'));
        await tester.pumpAndSettle();
        await tapKey(tester, 'newTripNext');

        await saveAndGoBack(tester, 'newTripCreate');

        expect(messages(tester), [
          if (full)
            'The trip could not be saved. Try again.'
          else
            '"Siena" created',
        ]);
        expect(touchable('newTripCreate'), full);
        expect(find.byType(TripScreen), full ? findsNothing : findsOneWidget);
        if (full) await expectLeft(tester, 'newTripCreate');
      });
    });
  }

  group('a page takes no touch and no key while it saves:', () {
    /// The button [key], then the keyboard, do not open [what].
    Future<void> expectClosed(
      WidgetTester tester,
      String key,
      Finder what,
    ) async {
      await tester.tap(find.byKey(Key(key)), warnIfMissed: false);
      await tester.pumpAndSettle();
      expect(what, findsNothing);
      for (var i = 0; i < 8; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pumpAndSettle();
        expect(what, findsNothing);
      }
    }

    testWidgets('the dates of a trip', (tester) async {
      await createTrip();
      final trips = TripRepository(await EntityStore.open(database));
      await trips.changeDates(
        trip,
        startDate: LocalDate(2027, 5, 1),
        dayCount: 2,
      );
      await openTrip(tester);
      await openMenu(tester, 'tripEditDates');
      final answer = disk.answer = Completer<void>();
      await tapKey(tester, 'datesSave');

      await expectClosed(tester, 'tripEndDate', find.byType(DatePickerDialog));
      expect(shows('tripEndDate'), isTrue);

      answer.complete();
      await tester.pumpAndSettle();
      expect(shows('datesSave'), isFalse);
      expect(find.byType(TripScreen), findsOneWidget);
    });

    testWidgets('a new trip', (tester) async {
      await createTrip();
      await openTrip(tester);
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tapKey(tester, 'newTrip');
      await tapKey(tester, 'newTripNext');
      await tester.enterText(find.byKey(const Key('tripName')), 'Siena');
      await tester.tap(find.text('Number of days only'));
      await tester.pumpAndSettle();
      await tapKey(tester, 'newTripNext');
      await touch(tester, 'tripDeparture');
      expect(tester.testTextInput.isVisible, isTrue);
      final answer = disk.answer = Completer<void>();
      await tapKey(tester, 'newTripCreate');
      expect(tester.testTextInput.isVisible, isFalse);

      await expectClosed(
        tester,
        'changeTimezone',
        find.byType(TimezonePickerScreen),
      );

      answer.complete();
      await tester.pumpAndSettle();
      expect(find.byType(TripScreen), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(touchable('newTrip'), isTrue);
    });

    testWidgets('a new trip, nor for the page under it', (tester) async {
      await createTrip();
      await openTrip(tester);
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tapKey(tester, 'newTrip');
      await tapKey(tester, 'newTripNext');
      await tester.enterText(find.byKey(const Key('tripName')), 'Siena');
      await tester.tap(find.text('Number of days only'));
      await tester.pumpAndSettle();
      await tapKey(tester, 'newTripNext');
      final answer = disk.answer = Completer<void>();
      // As after a click: no field has the cursor.
      FocusScope.of(tester.element(find.byKey(const Key('newTripCreate'))))
          .focusedChild
          ?.unfocus();
      await tester.pumpAndSettle();
      await tapKey(tester, 'newTripCreate');

      for (final key in [
        LogicalKeyboardKey.arrowRight,
        LogicalKeyboardKey.arrowDown,
        LogicalKeyboardKey.arrowLeft,
        LogicalKeyboardKey.arrowUp,
      ]) {
        await tester.sendKeyEvent(key);
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pumpAndSettle();
        expect(find.byType(TripScreen), findsNothing);
      }

      answer.complete();
      await tester.pumpAndSettle();
      expect(find.byType(TripScreen), findsOneWidget);
    });

    for (final (how, error, answered) in [
      ('', null, null),
      (', then "Leave"', diskFull, 'editRouteLeave'),
      (', then "Keep editing"', diskFull, 'editRouteStay'),
      (', after a mistake of the app', _mistake, 'editRouteLeave'),
    ]) {
      testWidgets('a trip that is left$how', (tester) async {
        final stays = answered == 'editRouteStay';
        final sheet = find.byKey(const Key('newStopName'));
        await createTrip();
        await openTrip(tester, size: _desktop);
        await openStop(tester, 1);
        await tester.enterText(find.byKey(const Key('stopName')), 'Battistero');
        final answer = disk.answer = Completer<void>();
        await tester.pageBack();
        await tester.pumpAndSettle();

        await expectClosed(tester, 'addStop', sheet);
        // "Back" again changes nothing.
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        await expectClosed(tester, 'addStop', sheet);

        error == null ? answer.complete() : answer.completeError(error);
        await tester.pumpAndSettle();
        expect(tester.takeException(), error == _mistake ? _mistake : isNull);
        if (answered != null) await tapKey(tester, answered);

        expect(find.byType(TripScreen), stays ? findsOneWidget : findsNothing);
        expect(touchable('newTrip'), !stays);
        if (!stays) return;
        expect(textOf(tester, 'stopName'), 'Battistero');
        await tapKey(tester, 'addStop');
        expect(shows('newStopName'), isTrue);
      });
    }
  });

  group('the details on a phone close once the day no longer has', () {
    testWidgets('their leg: "Restore" brings back a stop in between', (
      tester,
    ) async {
      await createTrip();
      await openTrip(tester);
      await deleteStop(tester, 'Duomo');
      await tapKey(tester, legKey(0, 2));
      expect(find.byType(LegPanel), findsOneWidget);

      await tapMessage(tester, 'Restore');

      expect(await names(), ['Uffizi', 'Duomo', 'Pitti']);
      expect(find.byType(BottomSheet), findsNothing);
      expect(find.byType(TripScreen), findsOneWidget);
    });

    for (final covered in [false, true]) {
      testWidgets('their stop${covered ? ', also under something else' : ''}', (
        tester,
      ) async {
        await createTrip();
        await openTrip(tester);
        await openStop(tester, 1);
        if (covered) await tapKey(tester, 'stopTime');

        await (await stops()).deleteStop(slots[1]);
        ProviderScope.containerOf(tester.element(find.byType(StopDetailPanel)))
            .invalidate(dayStopsProvider);
        await tester.pumpAndSettle();
        if (covered) {
          expect(find.byType(TimePickerDialog), findsOneWidget);
          await tester.tap(find.text('Cancel'));
          await tester.pumpAndSettle();
        }

        expect(find.byType(BottomSheet), findsNothing);
        expect(find.byType(TripScreen), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }
  });

  testWidgets('a text not saved goes with its stop, deleted with its day', (
    tester,
  ) async {
    await createTrip([('Uffizi', null)]);
    final siena = await (await stops()).addStop(
      tripId: trip,
      dayId: days[1],
      name: 'Siena',
    );
    await openTrip(tester, size: _desktop);
    await tapKey(tester, 'day-2');
    await tapKey(tester, 'stop-${siena.value}');
    await breakDisk(database, when: _ofNames);
    await enter(tester, 'stopName', 'Pisa');
    await letErrorGo(tester);

    await openMenu(tester, 'tripEditDates');
    await tapKey(tester, 'fewerDays');
    await tapKey(tester, 'datesSave');
    await tapKey(tester, 'datesDeleteStops');

    expect(find.byType(StopDetailPanel), findsNothing);
    expect(messages(tester), isEmpty);
    expect(tester.takeException(), isNull);
  });

  group('"Delete" in the details never asks', () {
    for (final (device, size) in _devices) {
      for (final (what, field, text) in [
        ('not saved', 'stopName', 'Battistero'),
        ('not valid', 'stopLinkAdd', 'not a link'),
      ]) {
        testWidgets('with a field $what, on $device', (tester) async {
          await createTrip();
          await openTrip(tester, size: size);
          await openStop(tester, 1);
          await breakDisk(database, when: _ofNames);
          await enter(tester, field, text);

          await tapKey(tester, 'stopDelete');

          expect(find.text(_leaveQuestion), findsNothing);
          expect(find.byType(StopDetailPanel), findsNothing);
          expect(messages(tester), ['"Duomo" deleted']);
          expect(await names(), ['Uffizi', 'Pitti']);
        });

        testWidgets('nor does "Undo" of a place just added, with a field '
            '$what, on $device', (tester) async {
          // The last one without a position: no route is calculated.
          await createTrip([('Duomo', _duomo), ('Pitti', null)]);
          await openHotel(tester, size);
          await tapKey(tester, 'placeAdd');
          if (size == _phone) await tapKey(tester, 'tripTabDays');
          await tapKey(tester, 'stop-${(await stored()).last.slotId.value}');
          await breakDisk(database, when: _ofNames);
          await enter(tester, field, text);
          await letErrorGo(tester);

          await tapMessage(tester, 'Undo');

          expect(find.text(_leaveQuestion), findsNothing);
          expect(find.byType(StopDetailPanel), findsNothing);
          expect(messages(tester), isEmpty);
          expect(await names(), ['Duomo', 'Pitti']);
        });
      }

      testWidgets('and if it fails they stay open, with the text and the '
          'error, on $device', (tester) async {
        await createTrip();
        await openTrip(tester, size: size);
        await openStop(tester, 1);
        await breakDisk(database);
        await enter(tester, 'stopName', 'Battistero');

        await tapKey(tester, 'stopDelete');

        expect(find.text(_leaveQuestion), findsNothing);
        expect(textOf(tester, 'stopName'), 'Battistero');
        expect(inside('stopName', find.text(_notSaved)), findsOneWidget);
        await expectError(tester);
        expect(await names(), ['Uffizi', 'Duomo', 'Pitti']);
      });
    }

    testWidgets('but the text of another stop stays where it is', (
      tester,
    ) async {
      await createTrip();
      await openTrip(tester, size: _desktop);
      await openStop(tester, 1);
      await breakDisk(database, when: _ofNames);
      await enter(tester, 'stopName', 'Battistero');

      await deleteStop(tester, 'Uffizi');

      expect(await names(), ['Duomo', 'Pitti']);
      expect(textOf(tester, 'stopName'), 'Battistero');
      await tapKey(tester, 'closeStopDetail');
      expect(find.text(_leaveQuestion), findsOneWidget);
    });
  });

  group('while a field is being written,', () {
    Future<int> operations() async =>
        (await database.select(database.operationRows).get()).length;

    EditableText box(WidgetTester tester, String key) =>
        tester.widget(inside(key, find.byType(EditableText)));

    /// Writes [text] in the field with [key], with the cursor after its first
    /// character.
    Future<void> write(WidgetTester tester, String key, String text) async {
      await touch(tester, key);
      tester.testTextInput.updateEditingValue(
        TextEditingValue(
          text: text,
          selection: const TextSelection.collapsed(offset: 1),
        ),
      );
      await tester.pumpAndSettle();
    }

    /// Something covers the app: on Android the notifications, and also the
    /// recent apps, from where it can be closed without another word.
    Future<void> cover(WidgetTester tester) async {
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pumpAndSettle();
    }

    Future<void> uncover(WidgetTester tester) async {
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
    }

    /// The cursor is still where the user put it, with the keyboard.
    void expectWriting(WidgetTester tester, String key, String text) {
      expect(textOf(tester, key), text);
      expect(box(tester, key).focusNode.hasFocus, isTrue);
      expect(
        box(tester, key).controller.selection,
        const TextSelection.collapsed(offset: 1),
      );
      expect(tester.testTextInput.isVisible, isTrue);
    }

    Future<void> leaveField(WidgetTester tester) async {
      FocusManager.instance.primaryFocus!.unfocus();
      await tester.pumpAndSettle();
    }

    Future<void> openDuomo(WidgetTester tester, [Size size = _phone]) async {
      await createTrip([('Uffizi', null), ('Duomo', _duomo)]);
      await openTrip(tester, size: size);
      await openStop(tester, 1);
    }

    Future<void> openLeg(WidgetTester tester, [Size size = _phone]) async {
      await createTrip();
      await openTrip(tester, size: size);
      await tapKey(tester, legKey(0, 1));
    }

    group('an app that is covered saves it, and does not touch it:', () {
      for (final (field, text, saved, tidy) in [
        ('stopName', 'Battistero ', 'Battistero', 'Battistero'),
        ('stopCost', '25', '2500', '25.00'),
        ('stopWebsite', 'duomo.it', 'https://duomo.it', 'https://duomo.it'),
        ('stopPhone', ' 055 1234', '055 1234', '055 1234'),
      ]) {
        testWidgets(field, (tester) async {
          await openDuomo(tester);
          final before = await operations();
          await write(tester, field, text);

          await cover(tester);
          final stop = (await stored())[1];
          expect(switch (field) {
            'stopName' => stop.name,
            'stopCost' => '${stop.estimatedCost?.amountMinor}',
            'stopWebsite' => stop.place!.website,
            _ => stop.place!.phone,
          }, saved);
          expectWriting(tester, field, text);

          await uncover(tester);
          expectWriting(tester, field, text);
          await leaveField(tester);
          expect(textOf(tester, field), tidy);
          expect(await operations(), before + 1);
        });
      }

      testWidgets('the hours of a leg, without the minutes', (tester) async {
        await openLeg(tester);
        await write(tester, 'legHours', '1');

        await cover(tester);
        expect((await firstLeg()).durationMin, 60);
        expectWriting(tester, 'legHours', '1');
        expect(textOf(tester, 'legMinutes'), isEmpty);

        await uncover(tester);
        expectWriting(tester, 'legHours', '1');
        await leaveField(tester);
        expect(textOf(tester, 'legMinutes'), '0');
      });
    });

    testWidgets('the rest of the text is saved too, once it is written', (
      tester,
    ) async {
      await openDuomo(tester);
      await write(tester, 'stopName', 'Batti');
      await cover(tester);
      expect((await names())[1], 'Batti');
      await uncover(tester);

      tester.testTextInput.enterText('Battistero');
      await tester.pumpAndSettle();
      await leaveField(tester);

      expect((await names())[1], 'Battistero');
      expect(textOf(tester, 'stopName'), 'Battistero');
    });

    testWidgets('also if it goes on before the first part is saved', (
      tester,
    ) async {
      await openDuomo(tester);
      await write(tester, 'stopName', 'Batti');
      final answer = disk.answer = Completer<void>();
      await cover(tester);
      await uncover(tester);
      tester.testTextInput.enterText('Battistero');
      await tester.pumpAndSettle();

      answer.complete();
      await tester.pumpAndSettle();
      expect((await names())[1], 'Batti');
      expect(textOf(tester, 'stopName'), 'Battistero');

      await leaveField(tester);
      expect((await names())[1], 'Battistero');
    });

    testWidgets('a link waits until the app is in the background', (
      tester,
    ) async {
      const link = 'www.duomo.it';
      Future<List<Uri>> links() async => (await stored())[1].links;
      await openDuomo(tester);
      await write(tester, 'stopLinkAdd', link);

      await cover(tester);
      expect(await links(), isEmpty);
      expectWriting(tester, 'stopLinkAdd', link);
      await uncover(tester);
      expectWriting(tester, 'stopLinkAdd', link);

      await background(tester, on: true);
      await background(tester, on: false);
      expect(await links(), [Uri.parse('https://$link')]);
      expect(textOf(tester, 'stopLinkAdd'), isEmpty);
    });

    testWidgets('a text that is not valid is not a mistake yet', (
      tester,
    ) async {
      const wrong = 'From 0 to 59';
      await openLeg(tester);
      await write(tester, 'legMinutes', '75');

      await cover(tester);
      await uncover(tester);
      expect(find.text(wrong), findsNothing);
      expectWriting(tester, 'legMinutes', '75');

      // Who comes back finds why it is not saved.
      await background(tester, on: true);
      await background(tester, on: false);
      expect(find.text(wrong), findsOneWidget);
      expectWriting(tester, 'legMinutes', '75');
    });

    testWidgets('a text taken away is no longer saved', (tester) async {
      await openDuomo(tester);
      await write(tester, 'stopCost', '25');
      await leaveField(tester);
      expect((await stored())[1].estimatedCost, isNotNull);

      await tester.enterText(find.byKey(const Key('stopCost')), '');
      await cover(tester);
      expect((await stored())[1].estimatedCost, isNull);
    });

    for (final (what, away) in <(String, Future<void> Function(WidgetTester))>[
      ('covered', cover),
      (
        'in the background',
        (tester) async {
          await background(tester, on: true);
          await background(tester, on: false);
        },
      ),
    ]) {
      testWidgets('an app $what that cannot save it says so, and keeps it', (
        tester,
      ) async {
        await openDuomo(tester);
        await breakDisk(database);
        await write(tester, 'stopName', 'Battistero');

        await away(tester);
        await uncover(tester);
        expectWriting(tester, 'stopName', 'Battistero');
        expect(inside('stopName', find.text(_notSaved)), findsOneWidget);
        expect((await names())[1], 'Duomo');

        await repairDisk(database);
        await leaveField(tester);
        expect((await names())[1], 'Battistero');
        expect(find.text(_notSaved), findsNothing);
      });
    }

    testWidgets('a text that is saved already is not saved again', (
      tester,
    ) async {
      await openDuomo(tester);
      final before = await operations();
      await write(tester, 'stopName', 'Duomo ');

      await background(tester, on: true);
      await background(tester, on: false);
      expectWriting(tester, 'stopName', 'Duomo ');
      await leaveField(tester);
      expect(textOf(tester, 'stopName'), 'Duomo');
      expect(await operations(), before);

      await write(tester, 'stopName', 'Battistero');
      await background(tester, on: true);
      await background(tester, on: false);
      await leaveField(tester);
      expect(await operations(), before + 1);
    });

    // Flutter takes the cursor away from the field, and leaving it saves.
    testWidgets('another window in front saves it', (tester) async {
      await openDuomo(tester, _desktop);
      final before = await operations();
      await write(tester, 'stopName', 'Battistero');

      await cover(tester);
      expect(box(tester, 'stopName').focusNode.hasFocus, isFalse);
      expect((await names())[1], 'Battistero');
      expect(await operations(), before + 1);

      await uncover(tester);
      expect(box(tester, 'stopName').focusNode.hasFocus, isTrue);
    }, variant: TargetPlatformVariant.desktop());

    group('the window that closes', () {
      final question = find.text(_leaveQuestion);
      final desktop = TargetPlatformVariant.only(TargetPlatform.windows);

      /// What the app answers to the cross of the window: null until then.
      Future<AppExitResponse? Function()> close(WidgetTester tester) async {
        AppExitResponse? answer;
        unawaited(
          tester.binding.handleRequestAppExit().then((said) => answer = said),
        );
        await tester.pump();
        return () => answer;
      }

      testWidgets('with nothing to save closes', (tester) async {
        await openDuomo(tester, _desktop);
        final before = await operations();
        final answer = await close(tester);
        await tester.pumpAndSettle();
        expect(answer(), AppExitResponse.exit);
        expect(await operations(), before);
      }, variant: desktop);

      for (final (field, text) in [
        ('stopName', 'Battistero'),
        ('stopLinkAdd', 'www.duomo.it'),
      ]) {
        testWidgets('waits until it is saved: $field', (tester) async {
          await openDuomo(tester, _desktop);
          final before = await operations();
          await write(tester, field, text);
          final saved = disk.answer = Completer<void>();

          final answer = await close(tester);
          await tester.pump(const Duration(seconds: 2));
          expect(answer(), isNull);
          saved.complete();
          await tester.pumpAndSettle();

          expect(answer(), AppExitResponse.exit);
          expect(question, findsNothing);
          expect(await operations(), before + 1);
        }, variant: desktop);
      }

      testWidgets('waits 3 seconds for a disk that does not answer', (
        tester,
      ) async {
        await openDuomo(tester, _desktop);
        await write(tester, 'stopName', 'Battistero');
        disk.answer = Completer<void>();

        final answer = await close(tester);
        await tester.pump(const Duration(milliseconds: 2900));
        expect(answer(), isNull);
        await tester.pump(const Duration(milliseconds: 200));
        expect(answer(), AppExitResponse.exit);
      }, variant: desktop);

      testWidgets('also if the details were waiting for it to close', (
        tester,
      ) async {
        await openDuomo(tester, _desktop);
        await write(tester, 'stopName', 'Battistero');
        disk.answer = Completer<void>();
        await tapKey(tester, 'closeStopDetail');

        final answer = await close(tester);
        await tester.pump(const Duration(seconds: 3));
        expect(answer(), AppExitResponse.exit);
      }, variant: desktop);

      for (final (what, text, broken) in [
        ('cannot be saved', '25', true),
        ('is not valid', '75', false),
      ]) {
        testWidgets('asks about a text that $what', (tester) async {
          await openLeg(tester, _desktop);
          await write(tester, 'legMinutes', text);
          if (broken) await breakDisk(database);

          final stay = await close(tester);
          await tester.pumpAndSettle();
          expect(question, findsOneWidget);
          expect(find.text(_lost), findsOneWidget);
          // Nor is it tried again behind the question.
          await background(tester, on: true);
          await background(tester, on: false);
          expect(find.byType(SnackBar), findsNothing);
          expect(stay(), isNull);
          await tapKey(tester, 'editRouteStay');
          expect(stay(), AppExitResponse.cancel);
          expect(question, findsNothing);
          expect(textOf(tester, 'legMinutes'), text);

          final leave = await close(tester);
          await tester.pumpAndSettle();
          // The user has all the time to answer.
          await tester.pump(const Duration(minutes: 1));
          expect(leave(), isNull);
          await tapKey(tester, 'editRouteLeave');
          expect(leave(), AppExitResponse.exit);
          expect((await firstLeg()).durationMin, isNull);
        }, variant: desktop);
      }

      testWidgets('tries again after "Keep editing"', (tester) async {
        await openDuomo(tester, _desktop);
        final before = await operations();
        await write(tester, 'stopName', 'Battistero');
        await breakDisk(database);
        await close(tester);
        await tester.pumpAndSettle();
        await tapKey(tester, 'editRouteStay');

        await repairDisk(database);
        final answer = await close(tester);
        await tester.pumpAndSettle();
        expect(answer(), AppExitResponse.exit);
        expect(question, findsNothing);
        expect((await names())[1], 'Battistero');
        expect(await operations(), before + 1);
      }, variant: desktop);

      for (final (what, ask) in <(String, Future<void> Function(WidgetTester))>[
        ('the window', close),
        ('the details', (tester) => tapKey(tester, 'closeLegDetail')),
      ]) {
        testWidgets('asks once, also if $what asked before', (tester) async {
          await openLeg(tester, _desktop);
          await write(tester, 'legMinutes', '75');
          await ask(tester);
          await tester.pumpAndSettle();
          expect(question, findsOneWidget);

          final answer = await close(tester);
          await tester.pumpAndSettle();
          expect(question, findsOneWidget);
          expect(answer(), AppExitResponse.cancel);

          await tapKey(tester, 'editRouteStay');
          expect(question, findsNothing);
          expect(textOf(tester, 'legMinutes'), '75');
        }, variant: desktop);

        testWidgets('asks once, also if $what waited for the same text', (
          tester,
        ) async {
          await openLeg(tester, _desktop);
          await write(tester, 'legMinutes', '25');
          final saved = disk.answer = Completer<void>();
          await ask(tester);

          final answer = await close(tester);
          expect(question, findsNothing);
          saved.completeError(diskFull);
          await tester.pumpAndSettle();
          expect(question, findsOneWidget);
          await tapKey(tester, 'editRouteStay');

          expect(question, findsNothing);
          expect(answer(), AppExitResponse.cancel);
          expect(textOf(tester, 'legMinutes'), '25');
        }, variant: desktop);
      }

      for (final (what, open, save, saved) in [
        ('a page', 'tripEditDates', 'datesSave', 'day-3'),
        ('a sheet', 'addStop', 'newStopAdd', null),
      ]) {
        testWidgets('asks over $what that is saving, and that closes', (
          tester,
        ) async {
          await openLeg(tester, _desktop);
          await write(tester, 'legMinutes', '75');
          if (saved != null) {
            await openMenu(tester, open);
            await tapKey(tester, 'moreDays');
          } else {
            await tapKey(tester, open);
            await search(tester, 'Pranzo');
          }
          final disks = disk.answer = Completer<void>();
          await tapKey(tester, save);
          final answer = await close(tester);
          await tester.pumpAndSettle();
          expect(question, findsOneWidget);

          disks.complete();
          await tester.pumpAndSettle();
          expect(question, findsOneWidget);
          expect(shows(save), isFalse);
          await tapKey(tester, 'editRouteStay');

          expect(answer(), AppExitResponse.cancel);
          expect(textOf(tester, 'legMinutes'), '75');
          expect(touchable('addStop'), isTrue);
          if (saved != null) return expect(shows(saved), isTrue);
          expect(await names(), ['Uffizi', 'Duomo', 'Pitti', 'Pranzo']);
        }, variant: desktop);
      }

      testWidgets('asks over whatever is open', (tester) async {
        await openDuomo(tester);
        await breakDisk(database);
        await write(tester, 'stopName', 'Battistero');
        await tapKey(tester, 'stopPlans');
        await letErrorGo(tester);
        final sheet = find.byType(BottomSheet).evaluate().length;

        final answer = await close(tester);
        await tester.pumpAndSettle();
        expect(question.hitTestable(), findsOneWidget);
        await tapKey(tester, 'editRouteStay');

        expect(answer(), AppExitResponse.cancel);
        expect(find.byType(BottomSheet), findsNWidgets(sheet));
      }, variant: desktop);
    });
  });

  group('the cross of a message', () {
    final cross = find.widgetWithIcon(IconButton, Icons.close_rounded);

    testWidgets(
      'closes it and restores nothing',
      (tester) async {
        await createTrip();
        await openTrip(tester);
        await deleteStop(tester, 'Uffizi');
        expect(find.byTooltip('Close the message'), findsOneWidget);
        final size = tester.getSize(cross);
        expect(size.width, greaterThanOrEqualTo(48));
        expect(size.height, greaterThanOrEqualTo(48));

        await tester.tap(cross);
        await tester.pumpAndSettle();

        expect(messages(tester), isEmpty);
        expect(await names(), ['Duomo', 'Pitti']);
      },
      variant: const TargetPlatformVariant({
        TargetPlatform.android,
        TargetPlatform.windows,
      }),
    );

    testWidgets('of an error gives "Restore" back', (tester) async {
      await createTrip();
      await openTrip(tester);
      await deleteStop(tester, 'Uffizi');
      await breakDisk(database);
      await deleteStop(tester, 'Duomo');

      await tester.tap(cross);
      await tester.pumpAndSettle();

      expect(messages(tester), ['"Uffizi" deleted']);
    });

    testWidgets('is there with a long name, a small screen and large text', (
      tester,
    ) async {
      const name = 'Galleria degli Uffizi e Corridoio Vasariano';
      await createTrip([(name, null)]);
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      await openTrip(tester, size: const Size(320, 640));
      await openStop(tester, 0);
      await tapKey(tester, 'stopDelete');

      expect(tester.takeException(), isNull);
      expect(find.text('Restore').hitTestable(), findsOneWidget);
      expect(cross.hitTestable(), findsOneWidget);
    });
  });
}
