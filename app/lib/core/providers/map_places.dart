// SPDX-License-Identifier: GPL-3.0-or-later

// The places of the layers of the map (F1.7), as the tiles of the map have
// them: the layer "poi" of the OpenMapTiles schema, checked against
// OpenStreetMap in PRD F1.7. openfreemap_map.dart reads the tiles; here is
// what their values mean.

import 'dart:math';

import '../models/cache.dart';
import '../models/place.dart';

/// Zoom of the tiles that hold every place: the highest of the schema.
const int placesZoom = 14;

/// Most tiles read for one area: about 17 by 17 km in Italy.
const int placesMaxTiles = 100;

/// In how many languages a place must be named to be famous
/// ([PlaceKind.famousOnly]).
const int famousLanguages = 10;

/// Layers of places that can be shown on the map (PRD F1.7, F2.7).
enum PoiLayer {
  /// Public toilets.
  toilets,

  /// Fuel stations.
  fuel,

  /// Charging stations.
  charging,

  /// Campsites and camper areas.
  camping,

  /// Hotels, B&Bs, hostels and huts.
  hotels,

  /// Attractions, museums, viewpoints and famous places.
  attractions,
}

/// What a place of a layer is. The app always says the real kind: a famous
/// church among the attractions is a church (decision of 23/12/2026).
enum PlaceKind {
  /// A public toilet.
  toilets(PoiLayer.toilets, 'amenity:toilets'),

  /// A fuel station.
  fuel(PoiLayer.fuel, 'amenity:fuel'),

  /// A charging station.
  charging(PoiLayer.charging, 'amenity:charging_station'),

  /// A campsite.
  campSite(PoiLayer.camping, 'tourism:camp_site'),

  /// An area for campers.
  caravanSite(PoiLayer.camping, 'tourism:caravan_site'),

  /// A hotel.
  hotel(PoiLayer.hotels, 'tourism:hotel'),

  /// A bed and breakfast.
  bedAndBreakfast(PoiLayer.hotels, 'tourism:bed_and_breakfast'),

  /// A guest house.
  guestHouse(PoiLayer.hotels, 'tourism:guest_house'),

  /// A hostel.
  hostel(PoiLayer.hotels, 'tourism:hostel'),

  /// A motel.
  motel(PoiLayer.hotels, 'tourism:motel'),

  /// A mountain hut.
  alpineHut(PoiLayer.hotels, 'tourism:alpine_hut'),

  /// A chalet.
  chalet(PoiLayer.hotels, 'tourism:chalet'),

  /// An attraction OpenStreetMap says nothing more about.
  attraction(PoiLayer.attractions, 'tourism:attraction'),

  /// A viewpoint.
  viewpoint(PoiLayer.attractions, 'tourism:viewpoint'),

  /// A museum.
  museum(PoiLayer.attractions, 'tourism:museum'),

  /// An art gallery.
  gallery(PoiLayer.attractions, 'tourism:gallery'),

  /// A castle, or a historic villa.
  castle(PoiLayer.attractions, 'historic:castle'),

  /// Ruins.
  ruins(PoiLayer.attractions, 'historic:ruins'),

  /// A monument.
  monument(PoiLayer.attractions, 'historic:monument'),

  /// A zoo.
  zoo(PoiLayer.attractions, 'tourism:zoo'),

  /// An aquarium.
  aquarium(PoiLayer.attractions, 'tourism:aquarium'),

  /// A theme park.
  themePark(PoiLayer.attractions, 'tourism:theme_park'),

  /// A church.
  church(PoiLayer.attractions, 'religion:christian', famousOnly: true),

  /// A mosque.
  mosque(PoiLayer.attractions, 'religion:muslim', famousOnly: true),

  /// A synagogue.
  synagogue(PoiLayer.attractions, 'religion:jewish', famousOnly: true),

  /// A place of worship of another religion.
  placeOfWorship(PoiLayer.attractions, 'religion:other', famousOnly: true),

  /// A town hall.
  townHall(PoiLayer.attractions, 'amenity:townhall', famousOnly: true),

  /// A library.
  library(PoiLayer.attractions, 'amenity:library', famousOnly: true),

  /// A theatre.
  theatre(PoiLayer.attractions, 'amenity:theatre', famousOnly: true),

  /// A park.
  park(PoiLayer.attractions, 'leisure:park', famousOnly: true),

  /// A garden.
  garden(PoiLayer.attractions, 'leisure:garden', famousOnly: true),

  /// A cemetery.
  cemetery(PoiLayer.attractions, 'landuse:cemetery', famousOnly: true),

  /// A stadium.
  stadium(PoiLayer.attractions, 'leisure:stadium', famousOnly: true),

  /// A work of art.
  artwork(PoiLayer.attractions, 'tourism:artwork', famousOnly: true),

  /// A market.
  market(PoiLayer.attractions, 'amenity:marketplace', famousOnly: true);

  const PlaceKind(this.layer, this.tag, {this.famousOnly = false});

  /// The layer that shows it.
  final PoiLayer layer;

  /// Its OpenStreetMap tag, which also chooses its icon. The value is what
  /// the tiles call "subclass".
  final String tag;

  /// True for a kind shown only when the place is famous: named in at least
  /// [famousLanguages] languages. In the tiles an attraction that is also a
  /// church is only a church, so without this rule the cathedral of
  /// Florence would be missing.
  final bool famousOnly;

  static final Map<String, PlaceKind> _bySubclass = {
    for (final kind in values) kind.tag.split(':').last: kind,
  };

  /// The kind of a place of the tiles, of [placeClass] and [subclass], named
  /// in [languages] languages; null when no layer shows it.
  static PlaceKind? of({
    required String? placeClass,
    required String? subclass,
    required int languages,
  }) {
    final kind = switch ((placeClass, subclass)) {
      // By class: the subclass may be the sport played there.
      ('stadium', _) => stadium,
      (_, 'grave_yard') => cemetery,
      ('place_of_worship', _) => _bySubclass[subclass] ?? placeOfWorship,
      _ => _bySubclass[subclass],
    };
    if (kind == null || (kind.famousOnly && languages < famousLanguages)) {
      return null;
    }
    return kind;
  }
}

/// A place of a layer of the map (F1.7). Opening hours, contacts and who may
/// enter are not in the tiles: they are asked when the user opens it.
class MapPlace {
  /// Creates a place.
  const MapPlace({
    required this.kind,
    required this.coordinates,
    this.osmId,
    this.name,
  });

  /// What it is.
  final PlaceKind kind;

  /// Where it is.
  final Coordinates coordinates;

  /// OpenStreetMap identifier with its type letter, for example N1420928870;
  /// null when the tile does not give it.
  final String? osmId;

  /// Name, in the language asked for if OpenStreetMap has it; null for a
  /// place without a name, as most toilets.
  final String? name;

  /// Tells this place from the others, also when it is read again.
  String get id => osmId ?? '${coordinates.lat}, ${coordinates.lon}';
}

/// Who may use a toilet of the map (F1.7).
enum ToiletAccess {
  /// Everyone.
  everyone,

  /// Only the customers of the place.
  customers,

  /// Only who has a permit, or nobody from outside.
  restricted,

  /// Not known: OpenStreetMap does not say, or was not asked yet.
  unknown;

  /// What [access], the value of the OpenStreetMap tag, says.
  static ToiletAccess of(String? access) => switch (access) {
    'yes' || 'public' || 'permissive' => everyone,
    'customers' => customers,
    'permit' || 'private' || 'no' => restricted,
    _ => unknown,
  };
}

/// Whether one pays, from the OpenStreetMap tags [fee] and [charge]; null
/// when they do not say. Some write the price in place of "yes".
bool? isPaid({required String? fee, required String? charge}) => switch (fee) {
  'no' => false,
  'donation' => null,
  null || 'unknown' => charge == null ? null : true,
  _ => true,
};

/// The place of a feature of the tiles, with its [tags]; null when no layer
/// shows it.
MapPlace? placeOfFeature({
  required int id,
  required Map<String, String> tags,
  required Coordinates coordinates,
  required String language,
}) {
  final kind = PlaceKind.of(
    placeClass: tags['class'],
    subclass: tags['subclass'],
    // The two others are "the name in this alphabet", not languages.
    languages: tags.keys
        .where(
          (key) =>
              key.startsWith('name:') &&
              key != 'name:latin' &&
              key != 'name:nonlatin',
        )
        .length,
  );
  if (kind == null) return null;
  return MapPlace(
    kind: kind,
    coordinates: coordinates,
    osmId: osmIdOfFeature(id),
    name: tags['name:$language'] ?? tags['name:latin'] ?? tags['name'],
  );
}

/// The OpenStreetMap identifier in the [id] of a feature: the number, then a
/// digit for its type. Null for any other digit, and for a number that
/// OpenStreetMap cannot have: a place without identifier is better than the
/// opening hours of another one.
String? osmIdOfFeature(int id) {
  final number = id ~/ 10;
  if (number < 1 || number >= 1e15) return null;
  return switch (id % 10) {
    1 => 'N$number',
    2 => 'W$number',
    3 => 'R$number',
    _ => null,
  };
}

/// Where [point] is on the square map of the world, in fractions of its
/// side: how far right of the 180th meridian and how far down from the top.
({double right, double down}) positionInWorld(Coordinates point) {
  final sine = sin(point.lat * pi / 180);
  return (
    right: (point.lon + 180) / 360,
    // The poles are outside the map.
    down: (0.5 - log((1 + sine) / (1 - sine)) / (4 * pi))
        .clamp(0, 1)
        .toDouble(),
  );
}

/// The tiles at [placesZoom] that cover [area], also across the 180th
/// meridian.
Iterable<({int x, int y})> tilesOf(BoundingBox area) sync* {
  const count = 1 << placesZoom;
  final southWest = positionInWorld(area.southWest);
  final northEast = positionInWorld(area.northEast);
  final west = (southWest.right * count).floor();
  var east = (northEast.right * count).floor();
  if (east < west) east += count;
  // The south pole is on the edge of the map, in its last row.
  int rowOf(double down) => min((down * count).floor(), count - 1);
  final bottom = rowOf(southWest.down);
  for (var y = rowOf(northEast.down); y <= bottom; y++) {
    for (var x = west; x <= east; x++) {
      yield (x: x % count, y: y);
    }
  }
}

/// The position of a point of the [tile], by its fractions of the side:
/// [right] from the left border and [down] from the top.
Coordinates positionInTile(
  ({int x, int y}) tile, {
  required double right,
  required double down,
}) {
  const count = 1 << placesZoom;
  final n = pi * (1 - 2 * (tile.y + down) / count);
  return Coordinates(
    lat: atan((exp(n) - exp(-n)) / 2) * 180 / pi,
    lon: (tile.x + right) / count * 360 - 180,
  );
}
