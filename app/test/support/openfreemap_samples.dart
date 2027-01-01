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

/// The name of a place as both styles write it, with [between] the name in
/// Latin letters and the one in another alphabet.
List<Object?> _name([String between = '\n']) => [
  'case',
  ['has', 'name:nonlatin'],
  [
    'concat',
    ['get', 'name:latin'],
    between,
    ['get', 'name:nonlatin'],
  ],
  [
    'coalesce',
    ['get', 'name_en'],
    ['get', 'name'],
  ],
];

const _roadNumber = [
  'to-string',
  ['get', 'ref'],
];

/// Labels of the light style (Liberty), with their real identifiers, source
/// layers and texts, in the order it has them: null draws only an icon.
final List<(String, String, Object?)> _lightLabels = [
  ('road_one_way_arrow', 'transportation', null),
  ('waterway_line_label', 'waterway', _name(' ')),
  ('water_name_point_label', 'water_name', _name()),
  ('poi_r1', 'poi', _name()),
  ('poi_transit', 'poi', _name()),
  ('highway-name-minor', 'transportation_name', _name(' ')),
  ('highway-name-major', 'transportation_name', _name(' ')),
  ('highway-shield-non-us', 'transportation_name', _roadNumber),
  ('airport', 'aerodrome_label', _name()),
  ('label_other', 'place', _name()),
  ('label_village', 'place', _name()),
  ('label_town', 'place', _name()),
  ('label_state', 'place', _name()),
  ('label_city', 'place', _name()),
  ('label_city_capital', 'place', _name()),
  ('label_country_3', 'place', _name()),
  ('label_country_2', 'place', _name()),
  ('label_country_1', 'place', _name()),
];

/// The same of the dark style, where a border comes between the labels.
final List<(String, String, Object?)> _darkLabels = [
  ('water_name', 'water_name', _name()),
  ('road_oneway', 'transportation', null),
  ('highway_name_other', 'transportation_name', _name(' ')),
  ('highway_name_motorway', 'transportation_name', _roadNumber),
  ('boundary_state', 'boundary', null),
  ('place_other', 'place', _name()),
  ('place_suburb', 'place', _name()),
  ('place_village', 'place', _name()),
  ('place_town', 'place', _name()),
  ('place_city', 'place', _name()),
  ('place_city_large', 'place', _name()),
  ('place_state', 'place', _name()),
  ('place_country_other', 'place', _name()),
  ('place_country_minor', 'place', _name()),
  ('place_country_major', 'place', _name()),
];

/// The first and the last zoom of the labels, where the styles give one.
const Map<String, (num?, num?)> _zooms = {
  'road_one_way_arrow': (16, null),
  'waterway_line_label': (10, null),
  'poi_r1': (15, null),
  'highway-name-minor': (15, null),
  'highway-name-major': (12.2, null),
  'highway-shield-non-us': (8, null),
  'airport': (10, null),
  'label_other': (8, null),
  'label_village': (9, null),
  'label_town': (6, null),
  'label_state': (5, 8),
  'label_city': (3, null),
  'label_city_capital': (3, null),
  'label_country_3': (2, 9),
  'label_country_2': (null, 9),
  'label_country_1': (null, 9),
  'road_oneway': (15, null),
  'place_other': (null, 14),
  'place_suburb': (null, 15),
  'place_village': (null, 14),
  'place_town': (null, 15),
  'place_city': (null, 14),
  'place_city_large': (null, 12),
  'place_state': (null, 12),
  'place_country_other': (null, 8),
  'place_country_minor': (null, 8),
  'place_country_major': (null, 6),
};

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
    for (final (id, layer, text) in dark ? _darkLabels : _lightLabels)
      if (layer == 'boundary')
        {
          'id': id,
          'type': 'line',
          'source': 'openmaptiles',
          'source-layer': layer,
          'paint': {'line-color': '#363636'},
        }
      else
        {
          'id': id,
          'type': 'symbol',
          'source': 'openmaptiles',
          'source-layer': layer,
          'minzoom': ?_zooms[id]?.$1,
          'maxzoom': ?_zooms[id]?.$2,
          'layout': {
            if (text == null)
              'icon-image': 'oneway'
            else ...{
              'text-field': text,
              'text-font': ['Noto Sans Regular'],
            },
          },
          // Without a colour the package leaves the layer out.
          'paint': {'text-color': dark ? '#cccccc' : '#333333'},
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
