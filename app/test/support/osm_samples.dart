// SPDX-License-Identifier: GPL-3.0-or-later

// Small samples of answers of Photon and Nominatim, shortened from real ones
// (16/11/2026; the searches of Nominatim 24/12/2026). The data comes from
// OpenStreetMap: © OpenStreetMap contributors, ODbL.

import 'dart:async';

import 'package:itinerea/core/net/http_transport.dart';

import 'fake_transport.dart';

/// Photon, searching "Uffizi": a museum, a museum with a house number and a
/// street.
const Map<String, Object?> photonUffizi = {
  'type': 'FeatureCollection',
  'features': [
    {
      'type': 'Feature',
      'properties': {
        'osm_type': 'W',
        'osm_id': 477279033,
        'osm_key': 'tourism',
        'osm_value': 'museum',
        'type': 'house',
        'name': 'Galleria degli Uffizi',
        'street': 'Via dei Girolami',
        'city': 'Firenze',
        'state': 'Toscana',
        'country': 'Italia',
        'postcode': '50125',
        'countrycode': 'IT',
      },
      'geometry': {
        'type': 'Point',
        'coordinates': [11.2558009, 43.7683129],
      },
    },
    {
      'type': 'Feature',
      'properties': {
        'osm_type': 'N',
        'osm_id': 1536508344,
        'osm_key': 'tourism',
        'osm_value': 'museum',
        'type': 'house',
        'housenumber': '5',
        'name': 'Gabinetto dei Disegni e delle Stampe degli Uffizi',
        'street': 'Via della Ninna',
        'city': 'Firenze',
        'country': 'Italia',
      },
      'geometry': {
        'type': 'Point',
        'coordinates': [11.2561725, 43.7687716],
      },
    },
    {
      'type': 'Feature',
      'properties': {
        'osm_type': 'W',
        'osm_id': 23298781,
        'osm_key': 'highway',
        'osm_value': 'pedestrian',
        'type': 'street',
        'name': 'Piazzale degli Uffizi',
        'city': 'Firenze',
        'country': 'Italia',
      },
      'geometry': {
        'type': 'Point',
        'coordinates': [11.2554494, 43.7682095],
      },
    },
  ],
};

/// Nominatim, looking up the Uffizi (W477279033) with its extra tags.
const List<Object?> nominatimUffizi = [
  {
    'place_id': 81628855,
    'licence':
        'Data © OpenStreetMap contributors, ODbL 1.0. '
        'http://osm.org/copyright',
    'osm_type': 'way',
    'osm_id': 477279033,
    'lat': '43.7683129',
    'lon': '11.2558009',
    'category': 'tourism',
    'type': 'museum',
    'name': 'Galleria degli Uffizi',
    'extratags': {
      'fee': 'yes',
      'phone': '+39 055 294883',
      'museum': 'art',
      'website': 'https://www.uffizi.it',
      'wikidata': 'Q51252',
      'opening_hours': 'Tu-Su 08:15-18:30; Mo off; Jan 1 off; Dec 25 off',
    },
  },
];

/// Nominatim, looking up a place without any of the tags the app reads.
const List<Object?> nominatimNothing = [
  {
    'osm_type': 'way',
    'osm_id': 23298781,
    'category': 'highway',
    'type': 'pedestrian',
    'name': 'Piazzale degli Uffizi',
    'extratags': <String, Object?>{},
  },
];

/// Nominatim, searching "kyoto" in Italian: a city, 34 km from its centre to
/// the farthest side.
const Map<String, Object?> nominatimKyoto = {
  'osm_type': 'relation',
  'osm_id': 357794,
  'lat': '35.0115754',
  'lon': '135.7681441',
  'category': 'boundary',
  'type': 'administrative',
  'place_rank': 16,
  'addresstype': 'city',
  'name': 'Kyoto',
  'display_name': 'Kyoto, Prefettura di Kyoto, Giappone',
  'boundingbox': ['34.8749160', '35.3212207', '135.5590060', '135.8784420'],
};

/// Nominatim, searching "Sardegna": a region.
const Map<String, Object?> nominatimSardegna = {
  'osm_type': 'relation',
  'osm_id': 7361997,
  'lat': '40.0912813',
  'lon': '9.0305773',
  'category': 'boundary',
  'type': 'administrative',
  'place_rank': 8,
  'addresstype': 'state',
  'name': 'Sardegna',
  'display_name': 'Sardegna, Italia',
  'boundingbox': ['38.8590846', '41.3131122', '8.1308446', '9.8293196'],
};

/// Nominatim, searching "Francia": its box includes the lands overseas.
const Map<String, Object?> nominatimFrancia = {
  'osm_type': 'relation',
  'osm_id': 2202162,
  'lat': '46.6033540',
  'lon': '1.8883335',
  'category': 'boundary',
  'type': 'administrative',
  'place_rank': 4,
  'addresstype': 'country',
  'name': 'Francia',
  'display_name': 'Francia',
  'boundingbox': ['-50.2187169', '51.3055721', '-178.3873749', '172.3057152'],
};

/// Nominatim, searching "Cinque Terre": a single point on OpenStreetMap,
/// with a box of one degree on each side that nobody drew.
const Map<String, Object?> nominatimCinqueTerre = {
  'osm_type': 'node',
  'osm_id': 2739724691,
  'lat': '44.1222144',
  'lon': '9.7132501',
  'category': 'place',
  'type': 'region',
  'place_rank': 18,
  'addresstype': 'region',
  'name': 'Cinque Terre',
  'display_name': 'Cinque Terre, Vernazza, La Spezia, Liguria, 19018, Italia',
  'boundingbox': ['43.1222144', '45.1222144', '8.7132501', '10.7132501'],
};

/// Nominatim, searching "Honolulu": a city.
const Map<String, Object?> nominatimHonolulu = {
  'osm_type': 'relation',
  'osm_id': 119231,
  'lat': '21.3045470',
  'lon': '-157.8556760',
  'category': 'place',
  'type': 'city',
  'place_rank': 16,
  'addresstype': 'city',
  'name': 'Honolulu',
  'display_name': "Honolulu, Honolulu County, Hawaii, Stati Uniti d'America",
  'boundingbox': ['21.2548159', '21.4021936', '-157.9503569', '-157.6486277'],
};

/// Nominatim, searching "Paris, Texas".
const Map<String, Object?> nominatimParisTexas = {
  'osm_type': 'relation',
  'osm_id': 115357,
  'lat': '33.6617962',
  'lon': '-95.5555130',
  'category': 'boundary',
  'type': 'administrative',
  'place_rank': 16,
  'addresstype': 'town',
  'name': 'Paris',
  'display_name': "Paris, Lamar County, Texas, Stati Uniti d'America",
  'boundingbox': ['33.6206314', '33.7383126', '-95.6279045', '-95.4354005'],
};

/// Nominatim, searching "Via di Città 12, Siena": a house without a name.
const Map<String, Object?> nominatimHouse = {
  'osm_type': 'node',
  'osm_id': 6964626454,
  'lat': '43.3190622',
  'lon': '11.3310970',
  'category': 'place',
  'type': 'house',
  'place_rank': 30,
  'addresstype': 'place',
  'name': '',
  'display_name':
      '12, Via di Città, Contrada della Civetta, Terzo di San Martino, '
      'Siena, Toscana, 53100, Italia',
  'boundingbox': ['43.3190122', '43.3191122', '11.3310470', '11.3311470'],
};

/// Nominatim, searching "Firenze" in Italian or in English.
Map<String, Object?> nominatimFirenze(String language) => {
  'osm_type': 'relation',
  'osm_id': 42602,
  'lat': '43.7697955',
  'lon': '11.2556404',
  'category': 'boundary',
  'type': 'administrative',
  'place_rank': 16,
  'addresstype': 'city',
  'name': language == 'it' ? 'Firenze' : 'Florence',
  'display_name': language == 'it'
      ? 'Firenze, Toscana, Italia'
      : 'Florence, Tuscany, Italy',
  'boundingbox': ['43.7258716', '43.8354631', '11.1497598', '11.3389044'],
};

/// Answers as Photon for the searches while typing, and as Nominatim for
/// those of the [destinations] and for lookups.
FutureOr<TransportResponse> Function(Uri uri) osmServices({
  Object? search = photonUffizi,
  Object? lookup = nominatimUffizi,
  Object? destinations = const [nominatimKyoto],
}) =>
    (uri) => switch (uri.path) {
      '/api/' || '/api' => jsonAnswer(search),
      '/lookup' => jsonAnswer(lookup),
      '/search' => jsonAnswer(destinations),
      _ => jsonAnswer({'error': 'not found'}, status: 404),
    };
