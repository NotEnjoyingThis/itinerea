// SPDX-License-Identifier: GPL-3.0-or-later

// Answers of OpenFreeMap for the tests, made up in the shape of the real ones
// (tiles.openfreemap.org, December 2026): two styles, their TileJSON, their
// icons, and tiles.

import 'dart:convert';
import 'dart:typed_data';

import 'package:itinerea/core/net/http_transport.dart';

/// Weekly version of the tiles named by the TileJSON of the samples.
const String ofmTilesVersion = '20261214_190122_pt';

/// The tile of central Florence at zoom 14, at [version].
String ofmFlorenceTile([String version = ofmTilesVersion]) =>
    'https://tiles.openfreemap.org/planet/$version/14/8704/5972.pbf';

/// The bytes of a vector tile with one empty layer.
final Uint8List ofmTile = Uint8List.fromList([0x1a, 0x00]);

/// A place in a tile for the tests: its identifier in the tile, its position
/// in 4096ths of the side, and its tags (texts and whole numbers).
typedef OfmPlace = ({int id, int x, int y, Map<String, Object> tags});

/// The bytes of a vector tile whose layer "poi" holds [places], written by
/// hand after the specification of the vector tiles (version 2.1).
Uint8List ofmPlacesTile(List<OfmPlace> places) {
  List<int> varint(int value) =>
      value < 128 ? [value] : [value & 127 | 128, ...varint(value >> 7)];
  List<int> number(int field, int value) => [
    ...varint(field << 3),
    ...varint(value),
  ];
  List<int> block(int field, List<int> content) => [
    ...varint(field << 3 | 2),
    ...varint(content.length),
    ...content,
  ];
  int zigzag(int value) => value < 0 ? -value * 2 - 1 : value * 2;
  final keys = {for (final place in places) ...place.tags.keys}.toList();
  final values = {for (final place in places) ...place.tags.values}.toList();
  return Uint8List.fromList(
    block(3, [
      ...block(1, utf8.encode('poi')),
      for (final place in places)
        ...block(2, [
          ...number(1, place.id),
          ...block(2, [
            for (final MapEntry(:key, :value) in place.tags.entries) ...[
              ...varint(keys.indexOf(key)),
              ...varint(values.indexOf(value)),
            ],
          ]),
          ...number(3, 1),
          ...block(4, [
            9,
            ...varint(zigzag(place.x)),
            ...varint(zigzag(place.y)),
          ]),
        ]),
      for (final key in keys) ...block(3, utf8.encode(key)),
      for (final value in values)
        ...block(4, switch (value) {
          final int whole => number(4, whole),
          _ => block(1, utf8.encode('$value')),
        }),
      ...number(5, 4096),
      ...number(15, 2),
    ]),
  );
}

/// A PNG of 2 by 2 transparent pixels.
final Uint8List ofmPng = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAIAAAACCAYAAABytg0kAAAAC0lEQVR4nGNgQAcAABIAAXfx+gAA'
  'AAAASUVORK5CYII=',
);

/// A style of OpenFreeMap: a vector source, the relief as a raster source,
/// icons and glyphs.
Map<String, Object?> ofmStyle({required bool dark}) => {
  'version': 8,
  'sources': {
    'openmaptiles': {
      'type': 'vector',
      'url': 'https://tiles.openfreemap.org/planet',
    },
    'ne2_shaded': {
      'type': 'raster',
      'maxzoom': 6,
      'tileSize': 256,
      'tiles': [
        'https://tiles.openfreemap.org/natural_earth/ne2sr/{z}/{x}/{y}.png',
      ],
    },
  },
  'sprite': 'https://tiles.openfreemap.org/sprites/ofm_f384/ofm',
  'glyphs': 'https://tiles.openfreemap.org/fonts/{fontstack}/{range}.pbf',
  'layers': [
    {
      'id': 'background',
      'type': 'background',
      'paint': {'background-color': dark ? '#0c0c0c' : '#f8f4f0'},
    },
    {
      'id': 'natural_earth',
      'type': 'raster',
      'source': 'ne2_shaded',
      'maxzoom': 7,
    },
    {
      'id': 'water',
      'type': 'fill',
      'source': 'openmaptiles',
      'source-layer': 'water',
      'paint': {'fill-color': dark ? '#1b1b1d' : '#9ec3e6'},
    },
    {
      'id': 'place',
      'type': 'symbol',
      'source': 'openmaptiles',
      'source-layer': 'place',
      'layout': {
        'text-field': '{name}',
        'text-font': ['Noto Sans Regular'],
      },
    },
  ],
};

/// The TileJSON of the planet, naming the tiles of [version].
Map<String, Object?> ofmTileJson([String version = ofmTilesVersion]) => {
  'tilejson': '3.0.0',
  'tiles': ['https://tiles.openfreemap.org/planet/$version/{z}/{x}/{y}.pbf'],
  'minzoom': 0,
  'maxzoom': 14,
  'attribution': 'OpenFreeMap © OpenMapTiles Data from OpenStreetMap',
};

/// The answer of OpenFreeMap to [uri]; [tile] answers for the tiles, the
/// TileJSON names the tiles of [tilesVersion].
TransportResponse ofmAnswer(
  Uri uri, {
  required TransportResponse Function(Uri uri) tile,
  String tilesVersion = ofmTilesVersion,
}) => switch (uri.path) {
  '/styles/liberty' => TransportResponse(
    200,
    jsonEncode(ofmStyle(dark: false)),
  ),
  '/styles/dark' => TransportResponse(200, jsonEncode(ofmStyle(dark: true))),
  '/planet' => TransportResponse(200, jsonEncode(ofmTileJson(tilesVersion))),
  '/sprites/ofm_f384/ofm@2x.json' => TransportResponse(
    200,
    jsonEncode({
      'airport': {'height': 2, 'pixelRatio': 2, 'width': 2, 'x': 0, 'y': 0},
    }),
  ),
  '/sprites/ofm_f384/ofm@2x.png' => TransportResponse.bytes(200, ofmPng),
  _ => tile(uri),
};
