// SPDX-License-Identifier: GPL-3.0-or-later

import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_map/flutter_map.dart';
// The package does not export the widget of a tile, which knows how its image
// is doing.
// ignore: implementation_imports
import 'package:flutter_map/src/layer/tile_layer/tile.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:itinerea/core/models/cache.dart';
import 'package:itinerea/core/models/place.dart';
import 'package:itinerea/core/net/http_transport.dart';
import 'package:itinerea/core/providers/map_places.dart';
import 'package:itinerea/core/providers/openfreemap_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:vector_map_tiles/vector_map_tiles.dart';
import 'package:vector_tile_renderer/vector_tile_renderer.dart'
    show ThemeLayerType;

import '../../support/fake_transport.dart';
import '../../support/openfreemap_samples.dart';

/// The area inside the tile [x], [y] at zoom 14, or up to [toX], [toY].
BoundingBox inTile(int x, int y, {int? toX, int? toY}) => BoundingBox(
  southWest: positionInTile((x: x, y: toY ?? y), right: 0.1, down: 0.9),
  northEast: positionInTile((x: toX ?? x, y: y), right: 0.9, down: 0.1),
);

void main() {
  late Directory folder;
  late DateTime now;
  late FakeTransport transport;
  // The answer of the service for the tiles, and the version of the tiles
  // named by its TileJSON.
  late TransportResponse Function(Uri uri) tiles;
  late String tilesVersion;

  OpenFreeMap openMap() => OpenFreeMap(
    transport: transport,
    styleFolder: Directory('${folder.path}/style'),
    tileFolder: Directory('${folder.path}/tiles'),
    now: () => now,
  );

  setUp(() {
    folder = Directory.systemTemp.createTempSync('itinerea_map');
    now = DateTime.utc(2026, 12, 18, 10);
    tiles = (_) => TransportResponse.bytes(200, ofmTile);
    tilesVersion = ofmTilesVersion;
    transport = FakeTransport(
      (uri) => ofmAnswer(uri, tile: tiles, tilesVersion: tilesVersion),
    );
  });
  tearDown(() => folder.deleteSync(recursive: true));

  group('style', () {
    test('first open: style, TileJSON and icons, all through the transport '
        'of the app (its User-Agent); no glyphs', () async {
      final style = await openMap().style(dark: false);

      expect(style.theme.id, 'openfreemap-liberty');
      expect(style.providers.tileProviderBySource.keys, ['openmaptiles']);
      expect(style.sprites, isNotNull);
      // Labels are drawn with the fonts of the device: no glyph is asked
      // for, so they show offline too.
      expect(transport.requests.map((uri) => uri.path), [
        '/styles/liberty',
        '/planet',
        '/sprites/ofm_f384/ofm@2x.json',
        '/sprites/ofm_f384/ofm@2x.png',
      ]);
    });

    test('the relief is left out: no raster layer, no raster source', () async {
      final style = await openMap().style(dark: false);

      expect(
        style.theme.layers.map((layer) => layer.type),
        isNot(contains(ThemeLayerType.raster)),
      );
      expect(
        style.providers.tileProviderBySource,
        isNot(contains('ne2_shaded')),
      );
    });

    test('light and dark have ids of their own, and a version that follows '
        'their content', () async {
      final map = openMap();
      final light = await map.style(dark: false);
      final dark = await map.style(dark: true);

      expect(dark.theme.id, 'openfreemap-dark');
      expect(light.theme.version, isNot(dark.theme.version));
      expect((await map.style(dark: false)).theme.version, light.theme.version);
    });

    test(
      'the same day the copy kept is used: no request, even offline',
      () async {
        await openMap().style(dark: false);
        transport
          ..requests.clear()
          ..goOffline();
        now = now.add(const Duration(hours: 23));

        final style = await openMap().style(dark: false);

        expect(style.sprites, isNotNull);
        expect(transport.requests, isEmpty);
      },
    );

    test('read again from the service the next day', () async {
      await openMap().style(dark: false);
      transport.requests.clear();
      now = now.add(const Duration(hours: 25));

      await openMap().style(dark: false);

      expect(transport.requests, hasLength(4));
    });

    // A bug: a copy dated in 2028 was not read again until then.
    test('dated in the future (a clock that was wrong): read again, but still '
        'used offline', () async {
      final right = now;
      now = DateTime.utc(2028, 1, 30);
      await openMap().style(dark: false);
      transport.requests.clear();
      now = right;
      final handler = transport.handler;
      transport.goOffline();
      expect((await openMap().style(dark: false)).sprites, isNotNull);
      transport
        ..requests.clear()
        ..handler = handler;

      await openMap().style(dark: false);
      expect(transport.requests, hasLength(4));
      await openMap().style(dark: false);
      expect(transport.requests, hasLength(4), reason: 'with the right date');
    });

    test('offline days later: the copy kept, and the map knows it is '
        'offline', () async {
      await openMap().style(dark: false);
      transport.goOffline();
      now = now.add(const Duration(days: 3));
      final map = openMap();

      final style = await map.style(dark: false);

      expect(style.providers.tileProviderBySource, contains('openmaptiles'));
      expect(map.offline.value, isTrue);
    });

    test('never opened and offline: no map', () async {
      transport.goOffline();

      await expectLater(
        openMap().style(dark: false),
        throwsA(
          isA<ServiceFailure>().having(
            (failure) => failure.kind,
            'kind',
            ServiceFailureKind.noConnection,
          ),
        ),
      );
    });

    test(
      'a broken or too large answer is never kept: the copy stays',
      () async {
        await openMap().style(dark: false);
        now = now.add(const Duration(days: 2));
        // The Wi-Fi of a hotel, before the login.
        transport.handler = (_) => const TransportResponse(200, '<html>');
        await openMap().style(dark: false);
        transport.handler = (_) => throw const ServiceFailure(
          ServiceFailureKind.badResponse,
          'answer too large',
        );
        await openMap().style(dark: false);
        transport.goOffline();

        final style = await openMap().style(dark: false);

        expect(style.theme.id, 'openfreemap-liberty');
      },
    );

    test('a broken answer and no copy: no map', () async {
      transport.handler = (_) => const TransportResponse(200, '<html>');

      await expectLater(
        openMap().style(dark: false),
        throwsA(isA<ServiceFailure>()),
      );
    });
  });

  group('tiles: only 200 and 404 are kept', () {
    final florence = TileIdentity(14, 8704, 5972);
    late OpenFreeMap map;
    late VectorTileProvider provider;

    setUp(() async {
      map = openMap();
      provider = (await map.style(dark: false)).providers.get('openmaptiles');
      transport.requests.clear();
    });

    test('200: the bytes of the tile, to keep', () async {
      expect(await provider.provide(florence), ofmTile);
      expect(transport.requests.single.toString(), ofmFlorenceTile());
    });

    test('404 from a TileJSON read in the last hour: an empty tile, to keep '
        'so that it is not asked again', () async {
      tiles = (_) => const TransportResponse(404, '');
      now = now.add(const Duration(minutes: 59));

      expect(await provider.provide(florence), isEmpty);
      expect(transport.requests, hasLength(1));
    });

    final errors = <String, TransportResponse Function()>{
      '429': () => const TransportResponse(429, ''),
      '500': () => const TransportResponse(500, ''),
      '502': () => const TransportResponse(502, ''),
      '503': () => const TransportResponse(503, ''),
      'a page in place of the tile': () =>
          const TransportResponse(200, '<html>'),
      'timeout': () => throw const ServiceFailure(
        ServiceFailureKind.noConnection,
        'timeout',
      ),
      'no network': () =>
          throw const ServiceFailure(ServiceFailureKind.noConnection),
      'too large': () => throw const ServiceFailure(
        ServiceFailureKind.badResponse,
        'answer too large',
      ),
    };
    for (final MapEntry(key: name, value: answer) in errors.entries) {
      test('$name: an error, never kept', () async {
        tiles = (_) => answer();

        await expectLater(
          provider.provide(florence),
          throwsA(
            isA<ProviderException>().having(
              (error) => error.statusCode,
              // 404 and 204 would make the package draw an empty tile.
              'statusCode',
              isNot(anyOf(404, 204)),
            ),
          ),
        );
      });
    }

    test('404 from a TileJSON read over an hour ago: the TileJSON is read '
        'again, and the tile asked once more at its new address', () async {
      now = now.add(const Duration(hours: 2));
      tilesVersion = '20261221_000000_pt';
      tiles = (uri) => uri.path.contains(ofmTilesVersion)
          ? const TransportResponse(404, '')
          : TransportResponse.bytes(200, ofmTile);

      expect(await provider.provide(florence), ofmTile);
      expect(transport.requests.map((uri) => '$uri'), [
        ofmFlorenceTile(),
        'https://tiles.openfreemap.org/planet',
        ofmFlorenceTile('20261221_000000_pt'),
      ]);
    });

    test('404 from a TileJSON dated in the future: read again too', () async {
      now = now.subtract(const Duration(days: 400));
      tiles = (_) => const TransportResponse(404, '');

      await provider.provide(florence);

      expect(
        transport.requests.where((uri) => uri.path == '/planet'),
        hasLength(1),
      );
    });

    test('many missing tiles read the TileJSON once', () async {
      now = now.add(const Duration(hours: 2));
      tiles = (_) => const TransportResponse(404, '');

      await Future.wait([
        provider.provide(florence),
        provider.provide(TileIdentity(14, 8705, 5972)),
      ]);

      expect(
        transport.requests.where((uri) => uri.path == '/planet'),
        hasLength(1),
      );
    });

    test('missing, and the TileJSON cannot be read again: an error, never '
        'kept', () async {
      now = now.add(const Duration(hours: 2));
      transport.handler = (uri) => uri.path == '/planet'
          ? throw const ServiceFailure(ServiceFailureKind.noConnection)
          : const TransportResponse(404, '');

      await expectLater(
        provider.provide(florence),
        throwsA(isA<ProviderException>()),
      );
    });

    for (final status in [429, 503]) {
      test('after a $status no tile is asked for 30 s', () async {
        tiles = (_) => TransportResponse(status, '');
        await expectLater(
          provider.provide(florence),
          throwsA(isA<ProviderException>()),
        );
        tiles = (_) => TransportResponse.bytes(200, ofmTile);

        now = now.add(const Duration(seconds: 29));
        await expectLater(
          provider.provide(florence),
          throwsA(isA<ProviderException>()),
        );
        expect(transport.requests, hasLength(1));

        now = now.add(const Duration(seconds: 2));
        expect(await provider.provide(florence), ofmTile);
        expect(transport.requests, hasLength(2));
      });
    }

    test('a clock put back during the pause makes it neither longer nor '
        'shorter', () async {
      tiles = (_) => const TransportResponse(503, '');
      await expectLater(
        provider.provide(florence),
        throwsA(isA<ProviderException>()),
      );
      tiles = (_) => TransportResponse.bytes(200, ofmTile);
      for (final back in const [Duration(seconds: 10), Duration(days: 400)]) {
        now = now.subtract(back);
        await expectLater(
          provider.provide(florence),
          throwsA(isA<ProviderException>()),
          reason: '$back',
        );
      }
      expect(transport.requests, hasLength(1));

      now = now.add(OpenFreeMap.busyPause);
      expect(await provider.provide(florence), ofmTile);
    });

    test('offline: the map knows it until an answer arrives', () async {
      transport.goOffline();
      await expectLater(
        provider.provide(florence),
        throwsA(isA<ProviderException>()),
      );
      expect(map.offline.value, isTrue);

      transport.handler = (uri) => ofmAnswer(uri, tile: tiles);
      await provider.provide(florence);
      expect(map.offline.value, isFalse);
    });
  });

  group('places of the layers, from the tiles of the map (F1.7)', () {
    final florence = TileIdentity(14, 8704, 5972);
    const hotel = (
      id: 14209288701,
      x: 1024,
      y: 2048,
      tags: {
        'class': 'lodging',
        'subclass': 'hotel',
        'name': 'Hotel Spagna',
        'rank': 3,
      },
    );
    late OpenFreeMap map;
    late OpenFreeMapPlaces places;
    late VectorTileProvider provider;

    setUp(() async {
      map = openMap();
      places = OpenFreeMapPlaces(map);
      provider = (await map.style(dark: false)).providers.get('openmaptiles');
      transport.requests.clear();
      tiles = (_) => TransportResponse.bytes(200, ofmPlacesTile([hotel]));
    });

    Future<({List<MapPlace> places, bool complete})> read(BoundingBox area) =>
        places.places(area, language: 'it');

    test('kind, name, position and identifier of each place; campsites and '
        'camper areas too; the rest is left out', () async {
      tiles = (_) => TransportResponse.bytes(
        200,
        ofmPlacesTile([
          hotel,
          (
            id: 1234562,
            x: 0,
            y: 0,
            tags: {'class': 'campsite', 'subclass': 'camp_site'},
          ),
          (
            id: 429193,
            x: 4095,
            y: 4095,
            tags: {'class': 'campsite', 'subclass': 'caravan_site'},
          ),
          (
            id: 51,
            x: 9,
            y: 9,
            tags: {'class': 'restaurant', 'subclass': 'restaurant'},
          ),
        ]),
      );

      final answer = await read(inTile(8704, 5972));

      expect(answer.complete, isTrue);
      expect(answer.places.map((place) => (place.kind, place.osmId)), [
        (PlaceKind.hotel, 'N1420928870'),
        (PlaceKind.campSite, 'W123456'),
        (PlaceKind.caravanSite, 'R42919'),
      ]);
      final first = answer.places.first;
      expect(first.name, 'Hotel Spagna');
      expect(first.coordinates.lat, closeTo(43.76316, 1e-5));
      expect(first.coordinates.lon, closeTo(11.25549, 1e-5));
    });

    test('a place by the border, repeated in the tile beside, is there '
        'once', () async {
      tiles = (uri) => TransportResponse.bytes(
        200,
        ofmPlacesTile([
          (
            id: hotel.id,
            x: uri.path.contains('/8704/') ? 4100 : 4,
            y: 1,
            tags: hotel.tags,
          ),
        ]),
      );

      final answer = await read(inTile(8704, 5972, toX: 8705));

      expect(transport.requests, hasLength(2));
      expect(answer.places, hasLength(1));
      expect(answer.places.single.coordinates.lon, greaterThan(11.27197));
    });

    test('asked by the map and by the layers together: one request', () async {
      final both = await Future.wait([
        provider.provide(florence),
        read(inTile(8704, 5972)),
      ]);

      expect(transport.requests, hasLength(1));
      expect((both.last as ({List<MapPlace> places, bool complete})).places, [
        isA<MapPlace>(),
      ]);
    });

    test('just arrived for the map, its file still to be written: no '
        'request', () async {
      await provider.provide(florence);
      transport
        ..requests.clear()
        ..goOffline();

      expect((await read(inTile(8704, 5972))).places, hasLength(1));
      expect(transport.requests, isEmpty);
    });

    test('read once: seen again without a request, also offline and after '
        'many other tiles', () async {
      await read(inTile(8704, 5972));
      await read(inTile(8600, 5972, toX: 8600 + OpenFreeMap.latestTiles));
      transport
        ..requests.clear()
        ..goOffline();

      final again = await read(inTile(8704, 5972));

      expect(again.complete, isTrue);
      expect(again.places, hasLength(1));
      expect(transport.requests, isEmpty);
    });

    test('another language: the same tile, another name', () async {
      tiles = (_) => TransportResponse.bytes(
        200,
        ofmPlacesTile([
          (
            id: 1,
            x: 1,
            y: 1,
            tags: {
              'class': 'museum',
              'subclass': 'museum',
              'name:it': 'Museo',
              'name:en': 'Museum',
            },
          ),
        ]),
      );
      final area = inTile(8704, 5972);

      expect((await read(area)).places.single.name, 'Museo');
      expect(
        (await places.places(area, language: 'en')).places.single.name,
        'Museum',
      );
      expect(transport.requests, hasLength(1));
    });

    test('after a 503: not complete, and no request for 30 s', () async {
      final area = inTile(8704, 5972);
      final good = tiles;
      tiles = (_) => const TransportResponse(503, '');
      expect((await read(area)).complete, isFalse);
      tiles = good;

      now = now.add(const Duration(seconds: 29));
      expect((await read(area)).complete, isFalse);
      expect(transport.requests, hasLength(1));

      now = now.add(const Duration(seconds: 2));
      expect((await read(area)).places, hasLength(1));
      expect(transport.requests, hasLength(2));
    });

    test('offline: the places of the tiles kept, and not complete', () async {
      await read(inTile(8704, 5972));
      transport.goOffline();

      final answer = await read(inTile(8704, 5972, toX: 8705));

      expect(answer.places, hasLength(1));
      expect(answer.complete, isFalse);
    });

    test('a tile with nothing (404) or without places: complete', () async {
      tiles = (uri) => uri.path.contains('/8704/')
          ? const TransportResponse(404, '')
          : TransportResponse.bytes(200, ofmTile);

      final answer = await read(inTile(8704, 5972, toX: 8705));

      expect(answer.places, isEmpty);
      expect(answer.complete, isTrue);
    });

    test('a broken tile: not complete, the others still show', () async {
      tiles = (uri) => TransportResponse.bytes(
        200,
        uri.path.contains('/8704/')
            ? ofmPlacesTile([hotel]).sublist(0, 40)
            : ofmPlacesTile([hotel]),
      );

      final answer = await read(inTile(8704, 5972, toX: 8705));

      expect(answer.places, hasLength(1));
      expect(answer.complete, isFalse);
    });

    test('no style read yet, as offline the first time: not complete, no '
        'request', () async {
      final answer = await OpenFreeMapPlaces(openMap())
          .places(inTile(8704, 5972), language: 'it');

      expect(answer.complete, isFalse);
      expect(transport.requests, isEmpty);
    });

    test('at most 100 tiles at a time', () {
      expect(places.covers(inTile(8704, 5972, toX: 8713, toY: 5981)), isTrue);
      expect(places.covers(inTile(8704, 5972, toX: 8713, toY: 5982)), isFalse);
      expect(
        places.covers(
          const BoundingBox(
            southWest: Coordinates(lat: -80, lon: -180),
            northEast: Coordinates(lat: 80, lon: 179),
          ),
        ),
        isFalse,
      );
    });
  });

  testWidgets('with the cache of the package: a tile is asked again after a '
      '503, never after a 200, and its places come from its file', (
    tester,
  ) async {
    await tester.runAsync(() async {
      final map = openMap();
      final style = await map.style(dark: false);
      var layers = 0;
      // A new layer each time: new caches in memory, the same folder.
      Future<int> showMap() async {
        // The old layer goes first: its tiles are not of this map.
        await tester.pumpWidget(const SizedBox());
        PaintingBinding.instance.imageCache
          ..clear()
          ..clearLiveImages();
        final before = transport.requests.length;
        // flutter_map prints a line for each tile that failed, also around the
        // view, where nothing else tells.
        var lost = 0;
        final print = debugPrint;
        debugPrint = (message, {wrapWidth}) {
          if (message == 'HTTP 503' || message!.startsWith('paused after')) {
            lost++;
          } else {
            print(message, wrapWidth: wrapWidth);
          }
        };
        addTearDown(() => debugPrint = print);
        await tester.pumpWidget(
          Directionality(
            textDirection: TextDirection.ltr,
            child: FlutterMap(
              options: const MapOptions(
                initialCenter: LatLng(43.7696, 11.2558),
                initialZoom: 14,
              ),
              children: [
                KeyedSubtree(key: ValueKey(++layers), child: map.layer(style)),
              ],
            ),
          ),
        );
        // Until all the tiles have failed, or all have come, with those around
        // the view: the cache of the images counts the ones asked for and not
        // come, failed or not. One still on its way would fail with nobody
        // listening, once its map is gone, and fail the test.
        final waited = Stopwatch()..start();
        while (true) {
          final tiles = [
            for (final tile in tester.widgetList<Tile>(find.byType(Tile)))
              tile.tileImage,
          ];
          final failed = tiles.where((tile) => tile.loadError).length;
          final come = tiles.where((tile) => tile.imageInfo != null).length;
          final loading = PaintingBinding.instance.imageCache.pendingImageCount;
          if (tiles.isNotEmpty &&
              (failed == tiles.length && loading == lost ||
                  come == tiles.length && loading == 0)) {
            debugPrint = print;
            break;
          }
          // Four maps take less than the 10 minutes given to a widget test.
          if (waited.elapsed > const Duration(minutes: 1)) {
            fail(
              'Map $layers is not done after a minute: of ${tiles.length} '
              'tiles in view $come have come and $failed have failed; '
              'also around the view, $lost have failed of the $loading not come',
            );
          }
          await Future<void>.delayed(const Duration(milliseconds: 10));
          await tester.pump();
        }
        return transport.requests.length - before;
      }

      transport.requests.clear();
      tiles = (_) => const TransportResponse(503, '');
      expect(await showMap(), greaterThan(0));
      // Past the pause after the 503.
      now = now.add(const Duration(minutes: 1));
      expect(await showMap(), greaterThan(0));

      now = now.add(const Duration(minutes: 1));
      tiles = (_) => TransportResponse.bytes(
        200,
        ofmPlacesTile([
          (
            id: 14209288701,
            x: 1024,
            y: 2048,
            tags: {
              'class': 'lodging',
              'subclass': 'hotel',
              'name': 'Hotel Spagna',
            },
          ),
        ]),
      );
      expect(await showMap(), greaterThan(0));
      expect(await showMap(), 0);

      // As after a restart: only the files of the package are left (R14).
      final restarted = openMap();
      await restarted.style(dark: false);
      transport.requests.clear();
      final answer = await OpenFreeMapPlaces(restarted)
          .places(inTile(8704, 5972), language: 'it');
      expect(answer.complete, isTrue);
      expect(answer.places.single.name, 'Hotel Spagna');
      expect(transport.requests, isEmpty);

      await tester.pumpWidget(const SizedBox());
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
  });
}
