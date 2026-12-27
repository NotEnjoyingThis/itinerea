// SPDX-License-Identifier: GPL-3.0-or-later

import 'dart:async';

import 'package:drift/drift.dart'
    show QueryExecutor, QueryInterceptor, TransactionExecutor;
import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:itinerea/app.dart';
import 'package:itinerea/core/database/cache_database.dart';
import 'package:itinerea/core/database/data_database.dart';
import 'package:itinerea/core/database/database_providers.dart';
import 'package:itinerea/core/models/time.dart';
import 'package:itinerea/core/net/http_transport.dart';
import 'package:itinerea/core/providers/map_places.dart';
import 'package:itinerea/core/providers/service_providers.dart';
import 'package:itinerea/core/time/timezones.dart';
import 'package:itinerea/features/map/trip_map.dart';
import 'package:itinerea/features/scaffold/scaffold_catalog_screen.dart';
import 'package:itinerea/features/trips/trip_list.dart';
import 'package:material_ui/material_ui.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import 'fake_places.dart';
import 'fake_transport.dart';

/// Starts the whole app for a widget test.
///
/// With [database] the app reads and writes that database, as on a device.
/// Otherwise it shows the [trips] given, or what [loadTrips] returns (it may
/// throw, to show the error state).
///
/// External services answer through [transport]; without it the app is
/// offline. The cache is a database in memory, by default empty, or [cache]:
/// never the network, never the disk. The map of a trip draws on [baseMap],
/// by default a plain background, and its layers show the [places], by
/// default none.
///
/// It is [now] of [today] in [deviceTimezone], the zone of the device; or
/// what [clock] says each time it is read, in UTC.
Future<void> pumpItinerea(
  WidgetTester tester, {
  Locale systemLocale = const Locale('en'),
  Brightness systemBrightness = Brightness.light,
  List<TripSummary> trips = const [],
  Future<List<TripSummary>> Function()? loadTrips,
  DataDatabase? database,
  CacheDatabase? cache,
  HttpTransport? transport,
  LocalDate? today,
  LocalTime now = const LocalTime(9, 30),
  DateTime Function()? clock,
  String deviceTimezone = 'Europe/Rome',
  bool scaffoldCatalog = false,
  Future<BaseMap> Function(bool dark)? baseMap,
  FakePlaces? places,
  List<Override> overrides = const [],
}) async {
  tester.platformDispatcher.localesTestValue = [systemLocale];
  tester.platformDispatcher.platformBrightnessTestValue = systemBrightness;
  addTearDown(tester.platformDispatcher.clearAllTestValues);
  final instant =
      clock ??
      () {
        final date = today ?? LocalDate(2026, 3, 10);
        return clockAt(
          deviceTimezone,
          DateTime(date.year, date.month, date.day, now.hour, now.minute),
        );
      };
  final cached = cache ?? CacheDatabase(NativeDatabase.memory());
  if (cache == null) addTearDown(cached.close);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        httpTransportProvider.overrideWithValue(
          transport ?? FakeTransport.offline(),
        ),
        cacheDatabaseProvider.overrideWith((ref) => cached),
        if (database != null)
          dataDatabaseProvider.overrideWith((ref) => database)
        else
          tripSummariesProvider.overrideWith(
            (ref) => loadTrips == null ? Future.value(trips) : loadTrips(),
          ),
        deviceTimezoneProvider.overrideWith((ref) => deviceTimezone),
        nowProvider.overrideWithValue(instant),
        todayProvider.overrideWithValue(
          () => dateIn(deviceTimezone, instant()),
        ),
        scaffoldCatalogEnabledProvider.overrideWithValue(scaffoldCatalog),
        baseMapProvider.overrideWith(
          (ref, dark) => baseMap?.call(dark) ?? Future.value(plainBaseMap()),
        ),
        poiProvider.overrideWith((ref) async => places ?? FakePlaces()),
        ...overrides,
      ],
      child: const ItinereaApp(),
    ),
  );
  await tester.pumpAndSettle();
}

/// The instant, in UTC, when the clocks in [timezone] show [local].
DateTime clockAt(String timezone, DateTime local) {
  tzdata.initializeTimeZones();
  return tz.TZDateTime(
    tz.getLocation(timezone),
    local.year,
    local.month,
    local.day,
    local.hour,
    local.minute,
    local.second,
  ).toUtc();
}

/// Sends the app to the background, or back from it.
Future<void> background(WidgetTester tester, {required bool on}) async {
  const steps = [
    AppLifecycleState.resumed,
    AppLifecycleState.inactive,
    AppLifecycleState.hidden,
    AppLifecycleState.paused,
  ];
  for (final state in (on ? steps : steps.reversed).skip(1)) {
    tester.binding.handleAppLifecycleStateChanged(state);
  }
  await tester.pumpAndSettle();
}

/// A base map for tests: a plain background, never the network.
BaseMap plainBaseMap({bool offline = false}) => BaseMap(
  layer: const SizedBox.shrink(),
  offline: ValueNotifier(offline),
  attribution: 'OpenFreeMap © OpenMapTiles Data from OpenStreetMap',
);

/// Opens the settings screen from the home screen.
Future<void> openSettings(WidgetTester tester) async {
  await tester.tap(find.byKey(const Key('openSettings')));
  await tester.pumpAndSettle();
}

/// Taps the widget with the given key and waits for the app to settle.
Future<void> tapKey(WidgetTester tester, String key) async {
  await tester.ensureVisible(find.byKey(Key(key)));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(Key(key)));
  await tester.pumpAndSettle();
}

/// Taps [layers] in the open menu of the layers of the map (F1.7).
Future<void> tapLayers(WidgetTester tester, List<PoiLayer> layers) async {
  for (final layer in layers) {
    // The package gives the key of a menu button to what it contains too.
    final button = find.byKey(Key('mapLayer-${layer.name}')).first;
    await tester.ensureVisible(button);
    await tester.pumpAndSettle();
    await tester.tap(button);
    await tester.pumpAndSettle();
  }
}

/// Turns [layers] of the map on or off, then closes their menu.
Future<void> toggleLayers(WidgetTester tester, List<PoiLayer> layers) async {
  await tapKey(tester, 'mapLayers');
  await tapLayers(tester, layers);
  await tester.sendKeyEvent(LogicalKeyboardKey.escape);
  await tester.pumpAndSettle();
}

/// Makes every change to [database] fail, as on a full disk, or only those
/// [when] an SQL condition is true of the new row; until [repairDisk].
Future<void> breakDisk(DataDatabase database, {String when = 'TRUE'}) =>
    database.customStatement(
      'CREATE TRIGGER broken BEFORE INSERT ON operation_rows WHEN $when '
      "BEGIN SELECT RAISE(ABORT, 'disk full'); END",
    );

/// Ends [breakDisk].
Future<void> repairDisk(DataDatabase database) =>
    database.customStatement('DROP TRIGGER broken');

/// What [SlowDisk.answer] gives when a change cannot be saved.
final diskFull = Exception('The disk is full');

/// The disk of the app: once there is an [answer], a change waits for it to be
/// saved, or not.
class SlowDisk extends QueryInterceptor {
  Completer<void>? answer;

  @override
  Future<void> commitTransaction(TransactionExecutor inner) async {
    await answer?.future;
    await super.commitTransaction(inner);
  }

  // Outside a transaction a statement is saved by itself.
  Future<void> _alone(QueryExecutor executor) async {
    if (executor is! TransactionExecutor) await answer?.future;
  }

  @override
  Future<int> runInsert(
    QueryExecutor executor,
    String statement,
    List<Object?> args,
  ) async {
    await _alone(executor);
    return super.runInsert(executor, statement, args);
  }

  @override
  Future<int> runDelete(
    QueryExecutor executor,
    String statement,
    List<Object?> args,
  ) async {
    await _alone(executor);
    return super.runDelete(executor, statement, args);
  }
}

/// How many times a screen reader reads [text] by itself.
int announced(String text) => find.semantics
    .byPredicate((node) {
      final data = node.getSemanticsData();
      return data.flagsCollection.isLiveRegion && data.label.contains(text);
    })
    .evaluate()
    .length;
