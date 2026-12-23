// SPDX-License-Identifier: GPL-3.0-or-later

// The layers of the map (F1.7) without the map: when they read, what they
// show and what they say.

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:itinerea/core/models/cache.dart';
import 'package:itinerea/core/models/place.dart';
import 'package:itinerea/core/providers/map_places.dart';
import 'package:itinerea/features/map/map_layers.dart';

import '../../support/fake_places.dart';

/// The centre of Florence, inside one tile.
const _florence = BoundingBox(
  southWest: Coordinates(lat: 43.757, lon: 11.252),
  northEast: Coordinates(lat: 43.768, lon: 11.265),
);
const _toilet = MapPlace(
  kind: PlaceKind.toilets,
  coordinates: Coordinates(lat: 43.76, lon: 11.255),
  osmId: 'N1',
);
const _hotel = MapPlace(
  kind: PlaceKind.hotel,
  coordinates: Coordinates(lat: 43.765, lon: 11.26),
  osmId: 'N2',
  name: 'Hotel Spagna',
);

/// In the same tile, but outside [_florence].
const _outside = MapPlace(
  kind: PlaceKind.fuel,
  coordinates: Coordinates(lat: 43.756, lon: 11.27),
  osmId: 'N3',
);

void main() {
  late FakePlaces poi;
  late MapLayers layers;

  setUp(() {
    poi = FakePlaces([_toilet, _hotel, _outside]);
    layers = MapLayers();
  });

  Future<void> read({BoundingBox area = _florence, double zoom = 15}) =>
      layers.read(poi, area, zoom: zoom, language: 'it');

  test('none is on at first, and nothing is read', () async {
    await read();

    expect(layers.on, isEmpty);
    expect(layers.notice, isNull);
    expect(poi.readings, isEmpty);
  });

  test('a layer shows its places, and another one its own without reading '
      'again', () async {
    layers.toggle(PoiLayer.toilets);
    await read();
    expect(layers.places, [_toilet]);
    expect(layers.zoom, 15);

    layers.toggle(PoiLayer.hotels);
    expect(layers.places, [_toilet, _hotel]);
    layers.toggle(PoiLayer.toilets);
    expect(layers.places, [_hotel]);
    expect(poi.readings, [_florence]);
  });

  test('with the last layer off, nothing is left', () async {
    layers.toggle(PoiLayer.charging);
    await read();
    expect(layers.notice, LayersNotice.none);

    layers.toggle(PoiLayer.charging);
    expect(layers.notice, isNull);

    // The area may have changed since: the map has to read again.
    layers.toggle(PoiLayer.hotels);
    expect(layers.places, isEmpty);
    expect(layers.notice, isNull);
  });

  test('from far away it says to zoom in, and reads nothing', () async {
    layers.toggle(PoiLayer.hotels);
    await read();
    await read(zoom: 13.9);
    expect(layers.notice, LayersNotice.zoomIn);
    expect(layers.places, isEmpty);

    await read(
      zoom: 14,
      area: const BoundingBox(
        southWest: Coordinates(lat: 43, lon: 11),
        northEast: Coordinates(lat: 44, lon: 12),
      ),
    );
    expect(layers.notice, LayersNotice.zoomIn);
    expect(poi.readings, [_florence]);

    await read();
    expect(layers.notice, isNull);
    expect(layers.places, [_hotel]);
  });

  test('an area without places says so, also when there are some just '
      'outside', () async {
    layers.toggle(PoiLayer.fuel);
    await read();
    expect(layers.places, [_outside]);
    expect(layers.notice, LayersNotice.none);

    layers.toggle(PoiLayer.hotels);
    expect(layers.notice, isNull);
  });

  test('missing places say so, until a reading gets them all', () async {
    layers.toggle(PoiLayer.hotels);
    poi.complete = false;
    await read();
    expect(layers.notice, LayersNotice.incomplete);
    expect(layers.places, [_hotel]);

    poi.complete = true;
    await read();
    expect(layers.notice, isNull);
  });

  testWidgets('a reading says it is slow after half a second; the places '
      'read before stay', (tester) async {
    layers.toggle(PoiLayer.hotels);
    await read();
    final pause = poi.pause = Completer<void>();
    unawaited(read(zoom: 16));
    expect(layers.zoom, 16);

    await tester.pump(const Duration(milliseconds: 499));
    expect(layers.notice, isNull);
    await tester.pump(const Duration(milliseconds: 1));
    expect(layers.notice, LayersNotice.searching);
    expect(layers.places, [_hotel]);

    pause.complete();
    await tester.pump();
    expect(layers.notice, isNull);
  });

  test('the answer to an older reading is dropped', () async {
    layers.toggle(PoiLayer.hotels);
    final pause = poi.pause = Completer<void>();
    final older = read();
    poi
      ..pause = null
      ..all = [];
    await read();

    pause.complete();
    await older;
    expect(layers.places, isEmpty);
    expect(layers.notice, LayersNotice.none);
  });

  test('the answer after the last layer went off, or the map is gone, is '
      'dropped', () async {
    layers.toggle(PoiLayer.hotels);
    var pause = poi.pause = Completer<void>();
    var reading = read();
    layers.toggle(PoiLayer.hotels);
    pause.complete();
    await reading;
    expect(layers.places, isEmpty);

    layers.toggle(PoiLayer.hotels);
    pause = poi.pause = Completer<void>();
    reading = read();
    layers.dispose();
    pause.complete();
    // It would throw, telling who listens to a layer that is gone.
    await reading;
  });
}
