// SPDX-License-Identifier: GPL-3.0-or-later

import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:itinerea/core/net/http_transport.dart';
import 'package:itinerea/core/providers/openfreemap_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:vector_map_tiles/vector_map_tiles.dart';
import 'package:vector_tile_renderer/vector_tile_renderer.dart'
    show ThemeLayerType;

import '../../support/fake_transport.dart';
import '../../support/openfreemap_samples.dart';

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

  testWidgets('with the cache of the package: a tile is asked again after a '
      '503, never after a 200', (tester) async {
    await tester.runAsync(() async {
      final map = openMap();
      final style = await map.style(dark: false);
      var layers = 0;
      // A new layer each time: new caches in memory, the same folder.
      Future<int> showMap() async {
        PaintingBinding.instance.imageCache
          ..clear()
          ..clearLiveImages();
        final before = transport.requests.length;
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
        // Until no more tiles are asked for.
        var count = -1;
        for (var i = 0; i < 40 && count != transport.requests.length; i++) {
          count = transport.requests.length;
          await Future<void>.delayed(const Duration(milliseconds: 150));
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
      tiles = (_) => TransportResponse.bytes(200, ofmTile);
      expect(await showMap(), greaterThan(0));
      expect(await showMap(), 0);

      await tester.pumpWidget(const SizedBox());
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
  });
}
