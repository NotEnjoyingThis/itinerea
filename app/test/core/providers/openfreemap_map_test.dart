// SPDX-License-Identifier: GPL-3.0-or-later

import 'dart:async';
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
import 'package:itinerea/features/map/trip_map.dart' show isCancelledMapLoad;
import 'package:latlong2/latlong.dart';
import 'package:vector_map_tiles/vector_map_tiles.dart';
// The package does not export what a layer writes on the map.
// ignore: implementation_imports
import 'package:vector_tile_renderer/src/themes/expression/expression.dart';
// ignore: implementation_imports
import 'package:vector_tile_renderer/src/themes/theme_layers.dart';
import 'package:vector_tile_renderer/vector_tile_renderer.dart'
    show Logger, ThemeLayerType, TileFeatureType;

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
      final style = await openMap().style(dark: false, language: 'it');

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
      final style = await openMap().style(dark: false, language: 'it');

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
      final light = await map.style(dark: false, language: 'it');
      final dark = await map.style(dark: true, language: 'it');

      expect(dark.theme.id, 'openfreemap-dark');
      expect(light.theme.version, isNot(dark.theme.version));
      expect(
        (await map.style(dark: false, language: 'it')).theme.version,
        light.theme.version,
      );
    });

    /// What the layer called [id] of [style] writes for a place with [tags],
    /// the same at every zoom.
    String? written(Style style, String id, Map<String, String> tags) => {
      for (final layer in style.theme.layers)
        if (layer.id == id)
          (layer as DefaultLayer).style.symbolLayout!.text!.text.evaluate(
            EvaluationContext(
              () => tags,
              TileFeatureType.point,
              const Logger.noop(),
              zoom: 10,
              zoomScaleFactor: 1,
              hasImage: (_) => false,
            ),
          ),
    }.single;

    // The names of the tiles, as OpenFreeMap has them (December 2026).
    for (final (place, tags, italian, english) in [
      (
        'Florence',
        {
          'name': 'Firenze',
          'name_en': 'Florence',
          'name:en': 'Florence',
          'name:it': 'Firenze',
          'name:latin': 'Firenze',
        },
        'Firenze',
        'Florence',
      ),
      (
        'Athens, in another alphabet too',
        {
          'name': 'Αθήνα',
          'name_en': 'Athens',
          'name:en': 'Athens',
          'name:it': 'Atene',
          'name:latin': 'Athens',
          'name:nonlatin': 'Αθήνα',
        },
        'Atene\nΑθήνα',
        'Athens\nΑθήνα',
      ),
      (
        'a place without an Italian name: the local one',
        {
          'name': 'Nord-Ouest',
          'name_en': 'Northwest',
          'name:en': 'Northwest',
          'name:latin': 'Nord-Ouest',
        },
        'Nord-Ouest',
        'Northwest',
      ),
      (
        'the same in another alphabet: the one in Latin letters',
        {
          'name': 'Περιφέρεια Κρήτης',
          'name_en': 'Crete',
          'name:en': 'Crete',
          'name:latin': 'Crete',
          'name:nonlatin': 'Περιφέρεια Κρήτης',
        },
        'Crete\nΠεριφέρεια Κρήτης',
        'Crete\nΠεριφέρεια Κρήτης',
      ),
    ]) {
      test('names in the language of the app: $place', () async {
        final map = openMap();
        for (final (dark, layer) in [
          (false, 'label_city'),
          (true, 'place_city'),
        ]) {
          for (final (language, name) in [('it', italian), ('en', english)]) {
            expect(
              written(
                await map.style(dark: dark, language: language),
                layer,
                tags,
              ),
              name,
              reason: '$language, dark: $dark',
            );
          }
        }
      });
    }

    test('each language has a version of its own: the images kept with the '
        'names of another are drawn again', () async {
      final map = openMap();
      final italian = await map.style(dark: false, language: 'it');
      transport.requests.clear();
      final english = await map.style(dark: false, language: 'en');

      expect(english.theme.id, italian.theme.id);
      expect(english.theme.version, isNot(italian.theme.version));
      expect(transport.requests, isEmpty, reason: 'the style is the same');
    });

    // The package gives the room to the first names it draws.
    group('the order of the names', () {
      /// The layers with names drawn at [zoom], in order.
      Future<Iterable<String>> names(double zoom, {required bool dark}) async =>
          [
            for (final layer in (await openMap().style(
              dark: dark,
              language: 'it',
            )).theme.atZoom(zoom).layers)
              if (!const {
                'background',
                'water',
                'road_one_way_arrow',
                'road_oneway',
                'boundary_state',
              }.contains(layer.id))
                layer.id,
          ];

      test('up to zoom 11 the places go first, the main ones before the '
          'others', () async {
        expect(await names(8, dark: false), [
          'label_country_1',
          'label_country_2',
          'label_country_3',
          'label_city_capital',
          'label_city',
          'label_state',
          'label_town',
          'label_other',
          'water_name_point_label',
          'poi_transit',
          'highway-shield-non-us',
        ]);
        expect(await names(11, dark: false), [
          'label_city_capital',
          'label_city',
          'label_town',
          'label_village',
          'label_other',
          'waterway_line_label',
          'water_name_point_label',
          'poi_transit',
          'highway-shield-non-us',
          'airport',
        ]);
        expect(await names(11, dark: true), [
          'place_state',
          'place_city_large',
          'place_city',
          'place_town',
          'place_village',
          'place_suburb',
          'place_other',
          'water_name',
          'highway_name_other',
          'highway_name_motorway',
        ]);
      });

      // There the places would take the room of names of streets.
      test('from zoom 12 it is that of the style', () async {
        expect(await names(12, dark: false), [
          'waterway_line_label',
          'water_name_point_label',
          'poi_transit',
          'highway-shield-non-us',
          'airport',
          'label_other',
          'label_village',
          'label_town',
          'label_city',
          'label_city_capital',
        ]);
        expect(await names(16, dark: false), [
          'waterway_line_label',
          'water_name_point_label',
          'poi_r1',
          'poi_transit',
          'highway-name-minor',
          'highway-name-major',
          'highway-shield-non-us',
          'airport',
          'label_other',
          'label_village',
          'label_town',
          'label_city',
          'label_city_capital',
        ]);
        expect(await names(12, dark: true), [
          'water_name',
          'highway_name_other',
          'highway_name_motorway',
          'place_other',
          'place_suburb',
          'place_village',
          'place_town',
          'place_city',
          'place_city_large',
          'place_state',
        ]);
      });
    });

    test(
      'the same day the copy kept is used: no request, even offline',
      () async {
        await openMap().style(dark: false, language: 'it');
        transport
          ..requests.clear()
          ..goOffline();
        now = now.add(const Duration(hours: 23));

        final style = await openMap().style(dark: false, language: 'it');

        expect(style.sprites, isNotNull);
        expect(transport.requests, isEmpty);
      },
    );

    test('read again from the service the next day', () async {
      await openMap().style(dark: false, language: 'it');
      transport.requests.clear();
      now = now.add(const Duration(hours: 25));

      await openMap().style(dark: false, language: 'it');

      expect(transport.requests, hasLength(4));
    });

    // A bug: a copy dated in 2028 was not read again until then.
    test('dated in the future (a clock that was wrong): read again, but still '
        'used offline', () async {
      final right = now;
      now = DateTime.utc(2028, 1, 30);
      await openMap().style(dark: false, language: 'it');
      transport.requests.clear();
      now = right;
      final handler = transport.handler;
      transport.goOffline();
      expect(
        (await openMap().style(dark: false, language: 'it')).sprites,
        isNotNull,
      );
      transport
        ..requests.clear()
        ..handler = handler;

      await openMap().style(dark: false, language: 'it');
      expect(transport.requests, hasLength(4));
      await openMap().style(dark: false, language: 'it');
      expect(transport.requests, hasLength(4), reason: 'with the right date');
    });

    test('offline days later: the copy kept, and the map knows it is '
        'offline', () async {
      await openMap().style(dark: false, language: 'it');
      transport.goOffline();
      now = now.add(const Duration(days: 3));
      final map = openMap();

      final style = await map.style(dark: false, language: 'it');

      expect(style.providers.tileProviderBySource, contains('openmaptiles'));
      expect(map.offline.value, isTrue);
    });

    test('never opened and offline: no map', () async {
      transport.goOffline();

      await expectLater(
        openMap().style(dark: false, language: 'it'),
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
        await openMap().style(dark: false, language: 'it');
        now = now.add(const Duration(days: 2));
        // The Wi-Fi of a hotel, before the login.
        transport.handler = (_) => const TransportResponse(200, '<html>');
        await openMap().style(dark: false, language: 'it');
        transport.handler = (_) => throw const ServiceFailure(
          ServiceFailureKind.badResponse,
          'answer too large',
        );
        await openMap().style(dark: false, language: 'it');
        transport.goOffline();

        final style = await openMap().style(dark: false, language: 'it');

        expect(style.theme.id, 'openfreemap-liberty');
      },
    );

    test('a copy cut short, as by a full disk, is not used: read again at '
        'once', () async {
      await openMap().style(dark: false, language: 'it');
      for (final file in Directory(
        '${folder.path}/style',
      ).listSync().whereType<File>()) {
        file.writeAsBytesSync(const []);
        file.setLastModifiedSync(now);
      }
      transport.requests.clear();

      expect(
        (await openMap().style(dark: false, language: 'it')).sprites,
        isNotNull,
      );
      expect(transport.requests, hasLength(4));
    });

    test('a full disk: the map opens all the same, and the copy from before '
        'stays for when there is no network', () async {
      await openMap().style(dark: false, language: 'it');
      // A folder in the place of each file being written.
      for (final file in Directory('${folder.path}/style').listSync()) {
        Directory('${file.path}.new').createSync();
      }
      now = now.add(const Duration(days: 2));
      expect(
        (await openMap().style(dark: false, language: 'it')).sprites,
        isNotNull,
      );

      transport.goOffline();
      final style = await openMap().style(dark: false, language: 'it');
      expect(style.theme.id, 'openfreemap-liberty');
    });

    test('a broken answer and no copy: no map', () async {
      transport.handler = (_) => const TransportResponse(200, '<html>');

      await expectLater(
        openMap().style(dark: false, language: 'it'),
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
      provider = (await map.style(
        dark: false,
        language: 'it',
      )).providers.get('openmaptiles');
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

    test('the new TileJSON cannot be written, as on a full disk: the tile '
        'comes all the same', () async {
      now = now.add(const Duration(hours: 2));
      tilesVersion = '20261221_000000_pt';
      tiles = (uri) => uri.path.contains(ofmTilesVersion)
          ? const TransportResponse(404, '')
          : TransportResponse.bytes(200, ofmTile);
      // A folder in the place of the file.
      final kept = Directory('${folder.path}/style')
          .listSync()
          .singleWhere((file) => file.path.endsWith('planet'));
      final path = kept.path;
      kept.deleteSync();
      Directory(path).createSync();

      expect(await provider.provide(florence), ofmTile);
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
      provider = (await map.style(
        dark: false,
        language: 'it',
      )).providers.get('openmaptiles');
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

  // The check after "Offline" (PRD 5.4, the exception): on the clock of the
  // test.
  group('"Offline" goes on its own when the network is back', () {
    final florence = TileIdentity(14, 8704, 5972);
    final beside = TileIdentity(14, 8705, 5972);
    const planet = 'https://tiles.openfreemap.org/planet';
    final label = Object();
    late OpenFreeMap map;
    late VectorTileProvider provider;

    TransportResponse online(Uri uri) =>
        ofmAnswer(uri, tile: tiles, tilesVersion: tilesVersion);

    Never lost() => throw const ServiceFailure(ServiceFailureKind.noConnection);

    /// The map with its style read, then without network.
    Future<void> openOffline(WidgetTester tester) async {
      final start = tester.binding.clock.now();
      map = OpenFreeMap(
        transport: transport,
        styleFolder: Directory('${folder.path}/style'),
        tileFolder: Directory('${folder.path}/tiles'),
        now: () => now.add(tester.binding.clock.now().difference(start)),
      );
      final style = await tester.runAsync(
        () => map.style(dark: false, language: 'it'),
      );
      provider = style!.providers.get('openmaptiles');
      transport.goOffline();
    }

    Future<void> lose(TileIdentity tile) =>
        expectLater(provider.provide(tile), throwsA(isA<ProviderException>()));

    /// "Offline" with every tile there: only the TileJSON did not come.
    Future<void> loseTheRest(WidgetTester tester) async {
      now = now.add(const Duration(days: 2));
      await tester.runAsync(() => map.style(dark: false, language: 'it'));
      expect(map.offline.value, isTrue);
    }

    /// At which of the next [seconds] something was asked for.
    Future<List<int>> asked(WidgetTester tester, {required int seconds}) async {
      final at = <int>[];
      for (var second = 1; second <= seconds; second++) {
        final before = transport.requests.length;
        await tester.pump(const Duration(seconds: 1));
        if (transport.requests.length > before) at.add(second);
      }
      return at;
    }

    testWidgets('a check after 15 seconds, then 30, then every 60, for a '
        'tile that is missing', (tester) async {
      await openOffline(tester);
      await lose(florence);
      transport.requests.clear();

      map.watchOffline(label, onScreen: true);

      expect(await asked(tester, seconds: 240), [15, 45, 105, 165, 225]);
      expect(transport.requests.map((uri) => '$uri').toSet(), {
        ofmFlorenceTile(),
      });
      expect(map.offline.value, isTrue);
      map.dispose();
    });

    testWidgets('the missing tile comes: "Offline" goes, the layer is made '
        'again and does not ask for that tile twice', (tester) async {
      await openOffline(tester);
      await lose(beside);
      await lose(florence);
      transport
        ..requests.clear()
        ..handler = online;
      map.watchOffline(label, onScreen: true);

      await tester.pump(const Duration(seconds: 15));

      expect(map.offline.value, isFalse);
      expect(map.remade.value, 1);
      expect(await provider.provide(florence), ofmTile);
      expect(transport.requests, hasLength(1));
      expect(await asked(tester, seconds: 120), isEmpty, reason: 'done');
      map.dispose();
    });

    testWidgets('no tile missing: the TileJSON is asked for, and the layer '
        'stays as it is', (tester) async {
      await openOffline(tester);
      await loseTheRest(tester);
      transport
        ..requests.clear()
        ..handler = online;
      map.watchOffline(label, onScreen: true);

      await tester.pump(const Duration(seconds: 15));

      expect(transport.requests.map((uri) => '$uri'), [planet]);
      expect(map.offline.value, isFalse);
      expect(map.remade.value, 0);
      map.dispose();
    });

    testWidgets('a weak network, where the TileJSON passes and the tiles do '
        'not: "Offline" stays, with 11 checks at most in 10 minutes, and the '
        'layer is never made again', (tester) async {
      await openOffline(tester);
      await lose(florence);
      final said = <bool>[];
      map.offline.addListener(() => said.add(map.offline.value));
      // The weekly version of the tiles is gone: the first check finds it
      // out, and reads an old TileJSON again.
      now = now.add(const Duration(hours: 2));
      tilesVersion = '20261221_000000_pt';
      tiles = (uri) => uri.path.contains(ofmTilesVersion)
          ? const TransportResponse(404, '')
          : lost();
      transport
        ..requests.clear()
        ..handler = online;
      map.watchOffline(label, onScreen: true);

      final first = await asked(tester, seconds: 15);
      // The TileJSON is written on the disk before the tile is asked again.
      for (var i = 0; i < 500 && transport.requests.length < 3; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump();
      }
      expect(transport.requests.map((uri) => '$uri'), [
        ofmFlorenceTile(),
        planet,
        ofmFlorenceTile(tilesVersion),
      ]);
      // As when the theme changes: the style and the TileJSON pass too.
      await tester.runAsync(() => map.style(dark: true, language: 'it'));
      final then = await asked(tester, seconds: 585);

      expect(first.length + then.length, inInclusiveRange(9, 11));
      expect(map.offline.value, isTrue);
      expect(said, isEmpty, reason: 'never gone, not even for a moment');
      expect(map.remade.value, 0);
      map.dispose();
    });

    testWidgets('a network that comes and goes: the wait goes on from where '
        'it was, and is 15 seconds again only after 5 minutes without '
        '"Offline"', (tester) async {
      await openOffline(tester);
      await lose(florence);
      map.watchOffline(label, onScreen: true);
      expect(await asked(tester, seconds: 45), [15, 45]);

      Future<void> back() async {
        transport.handler = online;
        await provider.provide(
          TileIdentity(14, 8600 + transport.requests.length, 5972),
        );
        expect(map.offline.value, isFalse);
      }

      await back();
      await tester.pump(const Duration(minutes: 4, seconds: 59));
      transport.goOffline();
      await lose(beside);
      map.watchOffline(label, onScreen: true);
      expect(await asked(tester, seconds: 120), [60, 120]);

      await back();
      await tester.pump(const Duration(minutes: 5));
      transport.goOffline();
      await lose(TileIdentity(14, 8706, 5972));
      map.watchOffline(label, onScreen: true);
      expect(await asked(tester, seconds: 45), [15, 45]);
      map.dispose();
    });

    testWidgets('no check while the label is not on screen; back on screen, '
        'the wait is not made longer', (tester) async {
      await openOffline(tester);
      await lose(florence);
      map.watchOffline(label, onScreen: true);
      await tester.pump(const Duration(seconds: 10));

      map.watchOffline(label, onScreen: false);
      expect(await asked(tester, seconds: 2), isEmpty);
      map.watchOffline(label, onScreen: true);
      expect(await asked(tester, seconds: 3), [3]);

      map.watchOffline(label, onScreen: false);
      expect(await asked(tester, seconds: 600), isEmpty);
      map.watchOffline(label, onScreen: true);
      expect(await asked(tester, seconds: 60), [1, 60]);
      map.dispose();
    });

    testWidgets('back in the foreground: a check at once, and the wait goes '
        'on from where it was', (tester) async {
      await openOffline(tester);
      await lose(florence);
      map.watchOffline(label, onScreen: true);
      expect(await asked(tester, seconds: 50), [15, 45]);
      map.watchOffline(label, onScreen: false);
      transport.requests.clear();

      map.watchOffline(label, onScreen: true, atOnce: true);
      await tester.pump(Duration.zero);

      expect(transport.requests, hasLength(1));
      expect(await asked(tester, seconds: 60), [60]);
      map.dispose();
    });

    testWidgets('one check at a time, also with two maps open and back in '
        'the foreground meanwhile', (tester) async {
      await openOffline(tester);
      await lose(florence);
      final answer = Completer<TransportResponse>();
      transport
        ..requests.clear()
        ..handler = (_) => answer.future;
      final other = Object();
      map
        ..watchOffline(label, onScreen: true)
        ..watchOffline(other, onScreen: true);

      expect(await asked(tester, seconds: 100), [15]);
      map.watchOffline(other, onScreen: true, atOnce: true);
      expect(await asked(tester, seconds: 100), isEmpty);

      map.watchOffline(other, onScreen: false);
      answer.completeError(
        const ServiceFailure(ServiceFailureKind.noConnection),
      );
      expect(await asked(tester, seconds: 30), [30], reason: 'from the answer');
      map.dispose();
    });

    testWidgets('a tile the service cannot give does not keep "Offline" '
        'forever: the next check asks for something else', (tester) async {
      await openOffline(tester);
      await lose(beside);
      await lose(florence);
      tiles = (_) => const TransportResponse(500, '');
      transport
        ..requests.clear()
        ..handler = online;
      map.watchOffline(label, onScreen: true);

      await tester.pump(const Duration(seconds: 15));
      expect(map.offline.value, isTrue, reason: 'no tile has come');
      await tester.pump(const Duration(seconds: 30));
      expect(map.offline.value, isTrue);
      await tester.pump(const Duration(seconds: 60));

      expect(transport.requests.map((uri) => '$uri'), [
        ofmFlorenceTile(),
        ofmFlorenceTile().replaceFirst('8704', '8705'),
        planet,
      ]);
      expect(map.offline.value, isFalse);
      expect(map.remade.value, 1, reason: 'the map may still lack some');
      map.dispose();
    });

    testWidgets('while the service asks to slow down no tile is asked for, '
        'nor taken for one that came', (tester) async {
      await openOffline(tester);
      await lose(florence);
      tiles = (_) => const TransportResponse(503, '');
      transport.handler = online;
      await lose(beside);
      map.watchOffline(label, onScreen: true);
      tiles = (_) => TransportResponse.bytes(200, ofmTile);

      expect(await asked(tester, seconds: 44), isEmpty);
      expect(map.offline.value, isTrue);
      expect(await asked(tester, seconds: 1), [1]);
      expect('${transport.requests.last}', ofmFlorenceTile());
      expect(map.offline.value, isFalse);
      map.dispose();
    });

    testWidgets('nor anything else while it does, not even back in the '
        'foreground: the tiles would find the pause, and leave holes', (
      tester,
    ) async {
      await openOffline(tester);
      await lose(florence);
      tiles = (_) => const TransportResponse(503, '');
      transport
        ..requests.clear()
        ..handler = online;
      map.watchOffline(label, onScreen: true);
      expect(await asked(tester, seconds: 20), [15]);
      tiles = (_) => TransportResponse.bytes(200, ofmTile);

      map
        ..watchOffline(label, onScreen: false)
        ..watchOffline(label, onScreen: true, atOnce: true);
      expect(await asked(tester, seconds: 20), isEmpty);
      expect(map.offline.value, isTrue);
      expect(map.remade.value, 0);

      expect(await asked(tester, seconds: 60), hasLength(1));
      expect(map.offline.value, isFalse);
      expect(map.remade.value, 1);
      map.dispose();
    });

    testWidgets('the TileJSON says to slow down: "Offline" stays, and no tile '
        'is asked for 30 seconds', (tester) async {
      await openOffline(tester);
      await loseTheRest(tester);
      transport
        ..requests.clear()
        ..handler = (_) => const TransportResponse(503, '');
      map.watchOffline(label, onScreen: true);
      expect(await asked(tester, seconds: 15), [15]);
      expect(map.offline.value, isTrue);
      expect(map.remade.value, 0);

      transport.handler = online;
      await lose(florence);
      expect(transport.requests, hasLength(1), reason: 'paused');
      expect(await asked(tester, seconds: 30), [30]);
      expect(map.offline.value, isFalse);
      map.dispose();
    });

    testWidgets('two tiles on their way: the layer waits for both, and stays '
        'as it is when one does not come', (tester) async {
      await openOffline(tester);
      await lose(TileIdentity(14, 8706, 5972));
      final answers = {
        8704: Completer<TransportResponse>(),
        8705: Completer<TransportResponse>(),
      };
      transport.handler = (uri) =>
          answers[int.parse(uri.pathSegments.reversed.elementAt(1))]!.future;
      final (first, second) = (
        provider.provide(florence),
        expectLater(provider.provide(beside), throwsA(anything)),
      );

      answers[8704]!.complete(TransportResponse.bytes(200, ofmTile));
      await first;
      expect(map.offline.value, isFalse);
      expect(map.remade.value, 0);

      answers[8705]!.completeError(
        const ServiceFailure(ServiceFailureKind.noConnection),
      );
      await second;
      expect(map.offline.value, isTrue);
      expect(map.remade.value, 0);

      transport.handler = online;
      await provider.provide(beside);
      expect(map.remade.value, 1);
      map.dispose();
    });

    for (final busyFirst in [true, false]) {
      testWidgets('one tile comes and another is told to slow down, the '
          '${busyFirst ? 'second' : 'first'} one before: the layer is made '
          'again only after the pause', (tester) async {
        await openOffline(tester);
        await lose(TileIdentity(14, 8706, 5972));
        final answers = {
          8704: Completer<TransportResponse>(),
          8705: Completer<TransportResponse>(),
        };
        transport.handler = (uri) =>
            answers[int.parse(uri.pathSegments.reversed.elementAt(1))]!.future;
        final (comes, busy) = (provider.provide(florence), lose(beside));
        Future<void> arrive() async {
          answers[8704]!.complete(TransportResponse.bytes(200, ofmTile));
          await comes;
        }

        Future<void> slowDown() async {
          answers[8705]!.complete(const TransportResponse(503, ''));
          await busy;
        }

        await (busyFirst ? slowDown() : arrive());
        await (busyFirst ? arrive() : slowDown());

        expect(map.offline.value, isFalse);
        await tester.pump(const Duration(seconds: 29));
        expect(map.remade.value, 0, reason: 'the tiles would find the pause');
        await tester.pump(const Duration(seconds: 1));
        expect(map.remade.value, 1);
        map.dispose();
      });
    }

    testWidgets('the clock of the device put back: the wait does not get '
        'longer', (tester) async {
      await openOffline(tester);
      await lose(florence);
      map.watchOffline(label, onScreen: true);
      await tester.pump(const Duration(seconds: 5));

      now = now.subtract(const Duration(hours: 1));
      map
        ..watchOffline(label, onScreen: false)
        ..watchOffline(label, onScreen: true);

      expect(await asked(tester, seconds: 15), [15]);
      map.dispose();
    });

    testWidgets('back in the foreground with the network there: it does not '
        'count for the next time without it', (tester) async {
      await openOffline(tester);
      await lose(florence);
      transport.handler = online;
      map.watchOffline(label, onScreen: true);
      await tester.pump(const Duration(seconds: 15));
      expect(map.offline.value, isFalse);

      // The label is still there: no frame has been drawn since.
      map.watchOffline(label, onScreen: true, atOnce: true);
      await tester.pump(const Duration(minutes: 6));
      transport.goOffline();
      await lose(beside);

      expect(await asked(tester, seconds: 20), [15]);
      map.dispose();
    });
  });

  group('with the package, when the network is back', () {
    late OpenFreeMap map;
    late Style style;
    late VectorTileProvider provider;
    late FutureOr<TransportResponse> Function(Uri uri) online;
    // The layer is made again.
    late Completer<void> again;
    late MapController controller;

    List<TileImage> inView(WidgetTester tester) => [
      for (final tile in tester.widgetList<Tile>(find.byType(Tile)))
        tile.tileImage,
    ];

    Future<void> until(
      WidgetTester tester,
      String what,
      bool Function(List<TileImage> tiles) done,
    ) async {
      final waited = Stopwatch()..start();
      while (!done(inView(tester))) {
        if (waited.elapsed > const Duration(seconds: 30)) {
          final tiles = inView(tester);
          fail(
            '$what: of ${tiles.length} tiles in view '
            '${tiles.where((tile) => tile.imageInfo != null).length} have '
            'come and ${tiles.where((tile) => tile.loadError).length} have '
            'failed',
          );
        }
        await Future<void>.delayed(const Duration(milliseconds: 10));
        await tester.pump();
      }
    }

    /// The map, with another one on another page over it if [covered], or if
    /// that page is [closing]: both are seen then.
    Future<void> show(
      WidgetTester tester, {
      bool covered = false,
      bool closing = false,
    }) {
      Widget page(String name, MapController? controller) => FlutterMap(
        key: ValueKey(name),
        mapController: controller,
        options: const MapOptions(
          initialCenter: LatLng(43.7696, 11.2558),
          initialZoom: 14,
        ),
        children: [map.layer(style)],
      );
      return tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: Stack(
            children: [
              // First, as in the app: the page over the other asks first.
              if (covered || closing) page('over', null),
              TickerMode(
                key: const ValueKey('page'),
                enabled: !covered,
                child: page('map', controller),
              ),
            ],
          ),
        ),
      );
    }

    /// Runs [test] on a map whose tiles have all failed for lack of network,
    /// then waits for all of them to come.
    Future<void> comesBack(
      WidgetTester tester,
      Future<void> Function() test, {
      bool covered = false,
    }) => tester.runAsync(() {
      Future<void> run() async {
        map = openMap();
        style = await map.style(dark: false, language: 'it');
        provider = style.providers.get('openmaptiles');
        controller = MapController();
        again = Completer<void>();
        map.remade.addListener(again.complete);
        PaintingBinding.instance.imageCache
          ..clear()
          ..clearLiveImages();
        // flutter_map prints a line for each tile that failed.
        final print = debugPrint;
        debugPrint = (message, {wrapWidth}) {
          if (!message!.contains('noConnection')) {
            print(message, wrapWidth: wrapWidth);
          }
        };
        addTearDown(() => debugPrint = print);

        online = transport.handler;
        transport.goOffline();
        await show(tester, covered: covered);
        await until(
          tester,
          'no network',
          (tiles) => tiles.isNotEmpty && tiles.every((tile) => tile.loadError),
        );
        expect(map.offline.value, isTrue);

        transport.handler = online;
        await test();

        expect(map.offline.value, isFalse);
        await until(
          tester,
          'network back',
          (tiles) =>
              tiles.isNotEmpty &&
              tiles.every((tile) => tile.imageInfo != null) &&
              PaintingBinding.instance.imageCache.pendingImageCount == 0,
        );
        expect(map.remade.value, 1);

        await tester.pumpWidget(const SizedBox());
        await Future<void>.delayed(const Duration(milliseconds: 300));
        debugPrint = print;
      }

      // Made out of the zone: an error of a future made in it does not come
      // out, and the test would wait for its timeout.
      final done = Completer<void>();
      runZoned(
        () => unawaited(run().then(done.complete, onError: done.completeError)),
        zoneSpecification: ZoneSpecification(
          // As in the app: the package stops the tiles of the old layer.
          handleUncaughtError: (_, parent, zone, error, stack) {
            if (!isCancelledMapLoad(error)) {
              parent.handleUncaughtError(zone, error, stack);
            }
          },
        ),
      );
      return done.future;
    });

    /// Moves the map by three tiles, where none was asked for yet: the map
    /// itself asks for the first ones that come.
    Future<void> move() {
      controller.move(const LatLng(43.7696, 11.3217), 14);
      return again.future;
    }

    testWidgets('the tiles that were missing come, without touching the '
        'map', (tester) async {
      await comesBack(tester, () async {
        await provider.provide(TileIdentity(14, 8704, 5972));
      });
    });

    // A bug: the new layer waited for the images the old one was drawing,
    // which the package never completes.
    testWidgets('so do those the package is still drawing when the layer is '
        'made again', (tester) async {
      await comesBack(tester, () async {
        await move();
        await tester.pump();
        await tester.pump();
      });
    });

    // A bug: the two new layers waited for the same images, which the package
    // never completes once the map that asked first is gone.
    testWidgets('so do those of a map under another page, closed while its '
        'tiles come', (tester) async {
      await comesBack(tester, covered: true, () async {
        await provider.provide(TileIdentity(14, 8704, 5972));
        for (var i = 0; i < 1000 && inView(tester).isNotEmpty; i++) {
          await tester.pump();
        }
        for (var i = 0; i < 1000 && inView(tester).isEmpty; i++) {
          await tester.pump();
        }
        expect(inView(tester), isNotEmpty);

        await show(tester);
      });
    });

    testWidgets('and those still coming when that page has just closed', (
      tester,
    ) async {
      await comesBack(tester, covered: true, () async {
        await provider.provide(TileIdentity(14, 8704, 5972));
        final slow = Completer<void>();
        transport.handler = (uri) async {
          await slow.future;
          return online(uri);
        };
        for (var i = 0; i < 1000 && inView(tester).isNotEmpty; i++) {
          await tester.pump();
        }
        // The new layer of the page over it.
        for (var frame = 0; frame < 8; frame++) {
          await tester.pump();
        }
        final over = inView(tester).length;
        expect(over, isPositive);

        // The page takes longer to go than the new layer to be there.
        await show(tester, closing: true);
        for (var frame = 0; frame < 8; frame++) {
          await tester.pump();
        }
        expect(inView(tester), hasLength(2 * over));
        await show(tester);
        slow.complete();
      });
    });

    testWidgets('one still on its way does not keep the map blank', (
      tester,
    ) async {
      await comesBack(tester, () async {
        // The first tile comes at once, the others only later.
        final slow = Completer<void>();
        var first = true;
        transport.handler = (uri) async {
          if (!first) await slow.future;
          first = false;
          return online(uri);
        };
        await move();
        final asked = transport.requests.length;
        for (var i = 0; i < 1000 && transport.requests.length == asked; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 1));
        }
        expect(transport.requests.length, greaterThan(asked));

        await tester.pump();
        expect(inView(tester), isEmpty, reason: 'the old layer is gone');
        for (var frame = 0; frame < 6; frame++) {
          await tester.pump();
        }

        expect(inView(tester), isNotEmpty);
        slow.complete();
      });
    });
  });

  testWidgets('with the cache of the package: a tile is asked again after a '
      '503, never after a 200, and its places come from its file', (
    tester,
  ) async {
    await tester.runAsync(() async {
      final map = openMap();
      final style = await map.style(dark: false, language: 'it');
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
      await restarted.style(dark: false, language: 'it');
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
