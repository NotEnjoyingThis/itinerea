// SPDX-License-Identifier: GPL-3.0-or-later

import 'dart:async';
import 'dart:io' show Directory;
import 'dart:ui' show Tristate;

import 'package:drift/drift.dart'
    show QueryExecutor, QueryInterceptor, TransactionExecutor;
import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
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
import 'package:itinerea/core/providers/openfreemap_map.dart';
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
  Future<BaseMap> Function(MapLook look)? baseMap,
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
          (ref, look) => baseMap?.call(look) ?? Future.value(plainBaseMap()),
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

/// A base map that opens offline, with the check of the app whether the
/// network is back, answered by [transport]: no tiles, never the disk.
Future<BaseMap> offlineBaseMap(FakeTransport transport) async {
  final map = OpenFreeMap(
    transport: transport,
    styleFolder: Directory('none'),
    tileFolder: Directory('none'),
    now: TestWidgetsFlutterBinding.instance.clock.now,
  );
  final answer = transport.handler;
  transport.goOffline();
  await expectLater(
    map.style(dark: false, language: 'it'),
    throwsA(isA<ServiceFailure>()),
  );
  transport
    ..handler = answer
    ..requests.clear();
  return BaseMap(
    layer: const SizedBox.shrink(),
    offline: map.offline,
    attribution: map.attribution,
    watchOffline: map.watchOffline,
  );
}

/// A base map drawn with the tiles of the map package, all transparent: see
/// [expectTiled].
BaseMap tiledBaseMap() => BaseMap(
  layer: TileLayer(
    tileProvider: _TransparentTiles(),
    tileBuilder: (_, _, tile) => _TileOnMap(tile),
  ),
  offline: ValueNotifier(false),
  attribution: 'OpenFreeMap © OpenMapTiles Data from OpenStreetMap',
);

class _TransparentTiles extends TileProvider {
  @override
  ImageProvider getImage(TileCoordinates coordinates, TileLayer options) =>
      MemoryImage(TileProvider.transparentImage);
}

class _TileOnMap extends StatelessWidget {
  const _TileOnMap(this.tile);

  final TileImage tile;

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}

/// The map on screen, with a [tiledBaseMap], has asked for every tile of what
/// it shows, at the zoom it is at.
void expectTiled(WidgetTester tester) {
  final map = find.byType(FlutterMap);
  final camera = tester.widget<FlutterMap>(map).mapController!.camera;
  final zoom = camera.zoom.round();
  final onMap = find.descendant(of: map, matching: find.byType(_TileOnMap));
  final asked = {
    for (final TileImage(:coordinates, :loadStarted)
        in tester.widgetList<_TileOnMap>(onMap).map((shown) => shown.tile))
      if (loadStarted != null) coordinates,
  };
  Offset tileAt(Offset corner) =>
      camera.projectAtZoom(
        camera.screenOffsetToLatLng(corner),
        zoom.toDouble(),
      ) /
      256;
  final first = tileAt(Offset.zero);
  final last = tileAt(camera.nonRotatedSize.bottomRight(Offset.zero));
  expect(
    asked,
    containsAll([
      for (var x = first.dx.floor(); x <= last.dx.floor(); x++)
        for (var y = first.dy.floor(); y <= last.dy.floor(); y++)
          TileCoordinates(x, y, zoom),
    ]),
  );
}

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

/// What a screen reader says of what has the focus of the keyboard at each
/// of [times] presses of Tab: its label or its tooltip; empty when silent.
Future<List<String>> heardWithTab(
  WidgetTester tester, {
  required int times,
}) async {
  final heard = <String>[];
  for (var i = 0; i < times; i++) {
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump(const Duration(milliseconds: 300));
    final focused = find.semantics
        .byPredicate(
          (node) =>
              !node.isMergedIntoParent &&
              node.getSemanticsData().flagsCollection.isFocused ==
                  Tristate.isTrue,
        )
        .evaluate()
        .map((node) => node.getSemanticsData());
    heard.add(
      focused
          .map((data) => data.label.isEmpty ? data.tooltip : data.label)
          .join(' + '),
    );
  }
  return heard;
}

/// How many times a screen reader reads [text] by itself.
int announced(String text) => find.semantics
    .byPredicate((node) {
      final data = node.getSemanticsData();
      return data.flagsCollection.isLiveRegion && data.label.contains(text);
    })
    .evaluate()
    .length;
