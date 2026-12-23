// SPDX-License-Identifier: GPL-3.0-or-later

import 'package:flutter_test/flutter_test.dart';
import 'package:itinerea/core/models/cache.dart';
import 'package:itinerea/core/models/place.dart';
import 'package:itinerea/core/providers/map_places.dart';

void main() {
  PlaceKind? kindOf(String? placeClass, String? subclass, {int languages = 0}) {
    return PlaceKind.of(
      placeClass: placeClass,
      subclass: subclass,
      languages: languages,
    );
  }

  MapPlace? placeWith(Map<String, String> tags, {String language = 'it'}) {
    return placeOfFeature(
      id: 14209288701,
      tags: tags,
      coordinates: const Coordinates(lat: 43.7687, lon: 11.2569),
      language: language,
    );
  }

  group('layer and kind of a place, from the class and subclass of the '
      'tiles', () {
    // As read in the tiles of Florence, Siena, Cortina, Vieste and the A1 on
    // 22/12/2026.
    const seen = {
      ('toilets', 'toilets'): (PoiLayer.toilets, PlaceKind.toilets),
      ('fuel', 'fuel'): (PoiLayer.fuel, PlaceKind.fuel),
      ('fuel', 'charging_station'): (PoiLayer.charging, PlaceKind.charging),
      ('campsite', 'camp_site'): (PoiLayer.camping, PlaceKind.campSite),
      ('campsite', 'caravan_site'): (PoiLayer.camping, PlaceKind.caravanSite),
      ('lodging', 'hotel'): (PoiLayer.hotels, PlaceKind.hotel),
      ('lodging', 'guest_house'): (PoiLayer.hotels, PlaceKind.guestHouse),
      ('lodging', 'bed_and_breakfast'): (
        PoiLayer.hotels,
        PlaceKind.bedAndBreakfast,
      ),
      ('lodging', 'hostel'): (PoiLayer.hotels, PlaceKind.hostel),
      ('lodging', 'motel'): (PoiLayer.hotels, PlaceKind.motel),
      ('lodging', 'alpine_hut'): (PoiLayer.hotels, PlaceKind.alpineHut),
      ('lodging', 'chalet'): (PoiLayer.hotels, PlaceKind.chalet),
      ('attraction', 'attraction'): (
        PoiLayer.attractions,
        PlaceKind.attraction,
      ),
      ('attraction', 'viewpoint'): (PoiLayer.attractions, PlaceKind.viewpoint),
      ('museum', 'museum'): (PoiLayer.attractions, PlaceKind.museum),
      ('art_gallery', 'gallery'): (PoiLayer.attractions, PlaceKind.gallery),
      ('castle', 'castle'): (PoiLayer.attractions, PlaceKind.castle),
      ('castle', 'ruins'): (PoiLayer.attractions, PlaceKind.ruins),
      ('monument', 'monument'): (PoiLayer.attractions, PlaceKind.monument),
      ('zoo', 'zoo'): (PoiLayer.attractions, PlaceKind.zoo),
      ('aquarium', 'aquarium'): (PoiLayer.attractions, PlaceKind.aquarium),
      ('theme_park', 'theme_park'): (PoiLayer.attractions, PlaceKind.themePark),
    };
    for (final MapEntry(key: (placeClass, subclass), value: (layer, kind))
        in seen.entries) {
      test('$placeClass/$subclass: ${kind.name}', () {
        expect(kindOf(placeClass, subclass), kind);
        expect(kind.layer, layer);
      });
    }

    for (final (placeClass, subclass) in const [
      // A student residence is no hotel, an art shop is no gallery.
      ('lodging', 'dormitory'),
      ('art_gallery', 'art'),
      ('restaurant', 'restaurant'),
      ('attraction', null),
      (null, null),
    ]) {
      test('$placeClass/$subclass: in no layer', () {
        expect(kindOf(placeClass, subclass), isNull);
      });
    }
  });

  group('famous places, among the attractions with their real kind', () {
    const famous = {
      ('place_of_worship', 'christian'): PlaceKind.church,
      ('place_of_worship', 'muslim'): PlaceKind.mosque,
      ('place_of_worship', 'jewish'): PlaceKind.synagogue,
      ('place_of_worship', 'buddhist'): PlaceKind.placeOfWorship,
      ('place_of_worship', null): PlaceKind.placeOfWorship,
      ('town_hall', 'townhall'): PlaceKind.townHall,
      ('library', 'library'): PlaceKind.library,
      ('theatre', 'theatre'): PlaceKind.theatre,
      ('park', 'park'): PlaceKind.park,
      ('garden', 'garden'): PlaceKind.garden,
      ('cemetery', 'cemetery'): PlaceKind.cemetery,
      ('cemetery', 'grave_yard'): PlaceKind.cemetery,
      ('stadium', 'stadium'): PlaceKind.stadium,
      ('stadium', 'soccer'): PlaceKind.stadium,
      ('art_gallery', 'artwork'): PlaceKind.artwork,
      ('grocery', 'marketplace'): PlaceKind.market,
    };
    for (final MapEntry(key: (placeClass, subclass), value: kind)
        in famous.entries) {
      test('$placeClass/$subclass: ${kind.name} with 10 languages, nothing '
          'with 9', () {
        expect(kindOf(placeClass, subclass, languages: 10), kind);
        expect(kindOf(placeClass, subclass, languages: 9), isNull);
        expect(kind.layer, PoiLayer.attractions);
      });
    }

    for (final (placeClass, subclass) in const [
      ('office', 'newspaper'),
      ('railway', 'station'),
      ('restaurant', 'restaurant'),
      ('library', 'books'),
      ('town_hall', 'courthouse'),
    ]) {
      test('$placeClass/$subclass with 60 languages: in no layer', () {
        expect(kindOf(placeClass, subclass, languages: 60), isNull);
      });
    }

    test('the languages are those of the names, without "latin" and '
        '"nonlatin"', () {
      const nine = ['ar', 'de', 'en', 'es', 'fr', 'it', 'ja', 'ru', 'zh'];
      final cathedral = {
        'class': 'place_of_worship',
        'subclass': 'christian',
        'name': 'Santa Maria del Fiore',
        'name_en': 'Florence Cathedral',
        'name:latin': 'Santa Maria del Fiore',
        'name:nonlatin': 'Санта-Мария-дель-Фьоре',
        for (final language in nine) 'name:$language': 'in $language',
      };

      expect(placeWith(cathedral), isNull);
      expect(
        placeWith({...cathedral, 'name:pt': 'in pt'})?.kind,
        PlaceKind.church,
      );
    });
  });

  group('name', () {
    const museum = {
      'class': 'museum',
      'subclass': 'museum',
      'name': 'Μουσείο',
      'name:latin': 'Mouseio',
      'name:it': 'Museo',
    };

    test('in the language of the app, then in Latin letters, then as '
        'written there', () {
      expect(placeWith(museum)?.name, 'Museo');
      expect(placeWith(museum, language: 'en')?.name, 'Mouseio');
      expect(
        placeWith({...museum}..remove('name:latin'), language: 'en')?.name,
        'Μουσείο',
      );
    });

    test('a place without a name', () {
      final toilets = placeWith({'class': 'toilets', 'subclass': 'toilets'});

      expect(toilets?.name, isNull);
      expect(toilets?.osmId, 'N1420928870');
    });
  });

  test('the identifier of OpenStreetMap: a node, a way, a relation; none '
      'for a digit never seen or a number it cannot have', () {
    expect(osmIdOfFeature(14209288701), 'N1420928870');
    expect(osmIdOfFeature(1234562), 'W123456');
    expect(osmIdOfFeature(429193), 'R42919');
    for (final unknown in [
      0,
      14209288700,
      14209288704,
      14209288709,
      1,
      -14209288701,
      0x7ffffffffffffffd,
    ]) {
      expect(osmIdOfFeature(unknown), isNull, reason: '$unknown');
    }
  });

  group('toilets', () {
    const access = {
      'yes': ToiletAccess.everyone,
      'public': ToiletAccess.everyone,
      'permissive': ToiletAccess.everyone,
      'customers': ToiletAccess.customers,
      'permit': ToiletAccess.restricted,
      'private': ToiletAccess.restricted,
      'no': ToiletAccess.restricted,
      'unknown': ToiletAccess.unknown,
      'yes;customers': ToiletAccess.unknown,
      null: ToiletAccess.unknown,
    };
    for (final MapEntry(key: tag, :value) in access.entries) {
      test('access=$tag: ${value.name}', () {
        expect(ToiletAccess.of(tag), value);
      });
    }

    for (final (fee, charge, paid) in const [
      ('no', null, false),
      ('no', '1 EUR', false),
      ('yes', null, true),
      ('yes', '1 EUR', true),
      ('1.00', null, true),
      ('yes @ (May-Sep)', null, true),
      (null, '0.50 EUR', true),
      (null, null, null),
      ('unknown', null, null),
      ('donation', null, null),
    ]) {
      test('fee=$fee, charge=$charge: paid $paid', () {
        expect(isPaid(fee: fee, charge: charge), paid);
      });
    }
  });

  test('what is inside an area, also across the 180th meridian', () {
    BoundingBox between(double west, double east) => BoundingBox(
      southWest: Coordinates(lat: -17, lon: west),
      northEast: Coordinates(lat: -16, lon: east),
    );
    bool isIn(BoundingBox area, double lat, double lon) =>
        area.contains(Coordinates(lat: lat, lon: lon));

    expect(isIn(between(178, 179), -16.5, 178.5), isTrue);
    expect(isIn(between(178, 179), -17, 178), isTrue);
    expect(isIn(between(178, 179), -16.5, 179.5), isFalse);
    expect(isIn(between(178, 179), -15.9, 178.5), isFalse);
    expect(isIn(between(178, 179), -17.1, 178.5), isFalse);
    expect(isIn(between(179, -179), -16.5, 179.5), isTrue);
    expect(isIn(between(179, -179), -16.5, -179.5), isTrue);
    expect(isIn(between(179, -179), -16.5, 0), isFalse);
  });

  group('tiles of an area', () {
    test('central Florence: the tile under it, or those around it', () {
      expect(
        tilesOf(
          const BoundingBox(
            southWest: Coordinates(lat: 43.765, lon: 11.252),
            northEast: Coordinates(lat: 43.77, lon: 11.265),
          ),
        ),
        [(x: 8704, y: 5972)],
      );
      expect(
        tilesOf(
          const BoundingBox(
            southWest: Coordinates(lat: 43.755, lon: 11.24),
            northEast: Coordinates(lat: 43.77, lon: 11.265),
          ),
        ),
        [
          (x: 8703, y: 5972),
          (x: 8704, y: 5972),
          (x: 8703, y: 5973),
          (x: 8704, y: 5973),
        ],
      );
    });

    test('across the 180th meridian, however the map writes its sides', () {
      Set<int> columns(double west, double east) => {
        for (final tile in tilesOf(
          BoundingBox(
            southWest: Coordinates(lat: -17, lon: west),
            northEast: Coordinates(lat: -16.99, lon: east),
          ),
        ))
          tile.x,
      };

      expect(columns(179.99, -179.99), {16383, 0});
      expect(columns(179.99, 180.01), {16383, 0});
      expect(columns(-180.01, -179.99), {16383, 0});
    });

    test('the poles stay inside the map', () {
      int rowAt(double lat) => tilesOf(
        BoundingBox(
          southWest: Coordinates(lat: lat, lon: 0),
          northEast: Coordinates(lat: lat, lon: 0),
        ),
      ).single.y;

      expect(rowAt(90), 0);
      expect(rowAt(-90), 16383);
    });
  });

  test('the position of a point of a tile', () {
    // The corners of the tile 14/8704/5972, worked out apart from the app.
    const tile = (x: 8704, y: 5972);
    final corner = positionInTile(tile, right: 0, down: 0);
    final opposite = positionInTile(tile, right: 1, down: 1);

    expect(corner.lat, closeTo(43.7710938, 1e-6));
    expect(corner.lon, closeTo(11.25, 1e-6));
    expect(opposite.lat, closeTo(43.7552251, 1e-6));
    expect(opposite.lon, closeTo(11.2719727, 1e-6));
  });
}
