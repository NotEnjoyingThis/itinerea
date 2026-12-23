// SPDX-License-Identifier: GPL-3.0-or-later

import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:itinerea/core/database/data_database.dart';
import 'package:itinerea/core/database/entity_store.dart';
import 'package:itinerea/core/models/ids.dart';
import 'package:itinerea/core/models/place.dart';
import 'package:itinerea/core/models/route.dart';
import 'package:itinerea/core/models/stop.dart';
import 'package:itinerea/core/models/time.dart';
import 'package:itinerea/core/models/trip.dart';
import 'package:itinerea/features/day/leg_repository.dart';
import 'package:itinerea/features/day/stop_repository.dart';
import 'package:itinerea/features/trips/trip_plan.dart';
import 'package:itinerea/features/trips/trip_repository.dart';
import 'package:material_ui/material_ui.dart';

import 'fake_links.dart';
import 'test_app.dart';

/// A stop of 60 minutes to create: its name, how one gets there (null: to be
/// decided by the app), whether it has a position, its status, and how many
/// waypoints its route edited by hand has.
typedef StopPlan = ({
  String name,
  LegMode? by,
  bool placed,
  StopStatus status,
  int waypoints,
});

/// Creates a [StopPlan].
StopPlan planStop(
  String name, {
  LegMode? by,
  bool placed = true,
  StopStatus status = StopStatus.planned,
  int waypoints = 0,
}) =>
    (name: name, by: by, placed: placed, status: status, waypoints: waypoints);

/// Where stop [index] of a [NavigateTrip] is: the stops are about 500 m
/// apart, so in an itinerary one walks.
Coordinates positionOf(int index) =>
    Coordinates(lat: 43.70 + index * 0.004, lon: 11.25);

/// A trip in progress, to navigate in (F1.12): 9-11 March 2026, today is the
/// 10th, day 2, and its stops start at 9:00 one after the other.
class NavigateTrip {
  NavigateTrip._(this._database, this.id, this.dayId);

  final DataDatabase _database;

  /// The trip.
  final EntityId id;

  /// Day 2, today.
  final EntityId dayId;

  /// What the app gave to the system to open.
  final links = FakeLinks();

  /// Creates it in [database], with [stops] on day 2.
  static Future<NavigateTrip> create(
    DataDatabase database,
    List<StopPlan> stops, {
    SegmentType type = SegmentType.itinerary,
    VehicleKind? vehicle,
  }) async {
    final store = await EntityStore.open(database);
    final trips = TripRepository(store);
    final id = await trips.createTrip(
      TripDraft(
        type: type,
        vehicleKind: vehicle,
        name: 'Toscana',
        dayCount: 3,
        startDate: LocalDate(2026, 3, 9),
        timezone: 'Europe/Rome',
        currency: 'EUR',
      ),
    );
    final dayId = (await trips.days(id))[1].id;
    final trip = NavigateTrip._(database, id, dayId);
    final repository = StopRepository(store);
    final legs = LegRepository(store);
    for (final (index, plan) in stops.indexed) {
      await repository.addStop(
        tripId: id,
        dayId: dayId,
        name: plan.name,
        durationMin: 60,
        place: plan.placed
            ? PlaceSnapshot(name: plan.name, coordinates: positionOf(index))
            : null,
      );
      final all = await repository.stopsOfDay(dayId);
      if (plan.status != StopStatus.planned) {
        await repository.setStatus(all.last.stopId, plan.status);
      }
      final mode = plan.by;
      if (index == 0 || mode == null) continue;
      Future<DayLeg> leg() async => (await legs.legsOfDay(dayId, all)).last;
      await legs.setMode(
        tripId: id,
        dayId: dayId,
        leg: await leg(),
        mode: mode,
      );
      if (plan.waypoints == 0) continue;
      final edited = await leg();
      await legs.saveRoute(
        tripId: id,
        dayId: dayId,
        leg: edited,
        route: edited.routeOf(
          const RouteCalculation(geometry: '', durationMin: 9, distanceM: 3200),
          mode: mode,
          provider: 'valhalla-fossgis',
          now: DateTime.utc(2026, 3, 9),
          waypoints: [
            for (var i = 0; i < plan.waypoints; i++) positionOf(100 + i),
          ],
        ),
      );
    }
    return trip;
  }

  /// The slot of the stop called [name], used in the keys of its widgets.
  Future<EntityId> slot(String name) async =>
      (await StopRepository(await EntityStore.open(_database))
              .stopsOfDay(dayId))
          .firstWhere((stop) => stop.name == name)
          .slotId;

  /// Starts the app at [now] of [today], day 2 when it is not given.
  Future<void> openApp(
    WidgetTester tester, {
    LocalDate? today,
    LocalTime now = const LocalTime(8, 30),
    Locale locale = const Locale('en'),
    Size size = const Size(390, 844),
    double textScale = 1,
    List<Override> overrides = const [],
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.view.reset);
    await pumpItinerea(
      tester,
      database: _database,
      systemLocale: locale,
      today: today ?? LocalDate(2026, 3, 10),
      now: now,
      overrides: [links.override, ...overrides],
    );
  }

  /// Starts the app and opens [today], day 2 when it is not given.
  Future<void> openDay(
    WidgetTester tester, {
    LocalDate? today,
    Locale locale = const Locale('en'),
    Size size = const Size(390, 844),
    List<Override> overrides = const [],
  }) async {
    await openApp(
      tester,
      today: today,
      locale: locale,
      size: size,
      overrides: overrides,
    );
    // Its corner: "Navigate" may be in the middle.
    final card = find.byKey(Key('today-${id.value}'));
    await tester.tapAt(tester.getTopLeft(card) + const Offset(24, 24));
    await tester.pumpAndSettle();
  }

  /// Opens the details of the stop called [name], from its day.
  Future<void> openStop(WidgetTester tester, String name) async {
    await tester.tap(find.byKey(Key('stop-${(await slot(name)).value}')));
    await tester.pumpAndSettle();
  }
}

/// The apps of the open sheet, in order, each with what is written under it;
/// the ones that cannot be chosen start with "(off)".
List<String> appsShown(WidgetTester tester) => [
  for (final tile in tester.widgetList<ListTile>(
    find.byWidgetPredicate(
      (widget) => widget is ListTile && widget.leading is Icon,
    ),
  ))
    [
      '${tile.enabled ? '' : '(off) '}${(tile.title! as Text).data}',
      if (tile.subtitle case Text(:final data?)) data,
    ].join(': '),
];
