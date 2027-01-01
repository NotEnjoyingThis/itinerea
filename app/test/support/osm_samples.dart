// SPDX-License-Identifier: GPL-3.0-or-later

// Small samples of answers of Photon and Nominatim, shortened from real ones
// (16/11/2026; the searches of Nominatim 24/12/2026; the areas 31/12/2026).
// The data comes from OpenStreetMap: © OpenStreetMap contributors, ODbL.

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

/// Photon, searching each of these names in Italian (31/12/2026): a province
/// before its chief town, one after it, and other wide areas.
const Map<String, List<Object?>> photonAreas = {
  'Siena': [
    {
      'type': 'Feature',
      'properties': {
        'osm_type': 'R',
        'osm_id': 42172,
        'osm_key': 'boundary',
        'osm_value': 'administrative',
        'type': 'county',
        'name': 'Siena',
        'state': 'Toscana',
        'country': 'Italia',
      },
      'geometry': {
        'type': 'Point',
        'coordinates': [11.467561, 43.1672059],
      },
    },
    {
      'type': 'Feature',
      'properties': {
        'osm_type': 'R',
        'osm_id': 42398,
        'osm_key': 'place',
        'osm_value': 'city',
        'type': 'city',
        'name': 'Siena',
        'county': 'Siena',
        'state': 'Toscana',
        'country': 'Italia',
      },
      'geometry': {
        'type': 'Point',
        'coordinates': [11.3316533, 43.3185536],
      },
    },
    {
      'type': 'Feature',
      'properties': {
        'osm_type': 'N',
        'osm_id': 11539665527,
        'osm_key': 'railway',
        'osm_value': 'station',
        'type': 'house',
        'name': 'Siena',
        'street': 'Piazzale Carlo Rosselli',
        'housenumber': '7',
        'city': 'Siena',
        'county': 'Siena',
        'state': 'Toscana',
        'country': 'Italia',
      },
      'geometry': {
        'type': 'Point',
        'coordinates': [11.3229024, 43.3316658],
      },
    },
    {
      'type': 'Feature',
      'properties': {
        'osm_type': 'N',
        'osm_id': 902956008,
        'osm_key': 'place',
        'osm_value': 'village',
        'type': 'city',
        'name': 'Siena',
        'county': 'Yaba',
        'state': 'Boucle du Mouhoun',
        'country': 'Burkina Faso',
      },
      'geometry': {
        'type': 'Point',
        'coordinates': [-2.9725089, 12.8431799],
      },
    },
  ],
  'Pisa': [
    {
      'type': 'Feature',
      'properties': {
        'osm_type': 'R',
        'osm_id': 42527,
        'osm_key': 'place',
        'osm_value': 'city',
        'type': 'city',
        'name': 'Pisa',
        'county': 'Pisa',
        'state': 'Toscana',
        'country': 'Italia',
      },
      'geometry': {
        'type': 'Point',
        'coordinates': [10.4018624, 43.7159395],
      },
    },
    {
      'type': 'Feature',
      'properties': {
        'osm_type': 'R',
        'osm_id': 42338,
        'osm_key': 'boundary',
        'osm_value': 'administrative',
        'type': 'county',
        'name': 'Pisa',
        'state': 'Toscana',
        'country': 'Italia',
      },
      'geometry': {
        'type': 'Point',
        'coordinates': [10.6797912, 43.4714722],
      },
    },
    {
      'type': 'Feature',
      'properties': {
        'osm_type': 'N',
        'osm_id': 29380929,
        'osm_key': 'highway',
        'osm_value': 'motorway_junction',
        'type': 'house',
        'name': 'Pisa',
        'street': 'Strada di Grande Comunicazione Firenze-Pisa-Livorno',
        'city': 'Lavaiano',
        'county': 'Pisa',
        'state': 'Toscana',
        'country': 'Italia',
      },
      'geometry': {
        'type': 'Point',
        'coordinates': [10.5702572, 43.6336768],
      },
    },
  ],
  'Toscana': [
    {
      'type': 'Feature',
      'properties': {
        'osm_type': 'R',
        'osm_id': 41977,
        'osm_key': 'place',
        'osm_value': 'state',
        'type': 'state',
        'name': 'Toscana',
        'country': 'Italia',
      },
      'geometry': {
        'type': 'Point',
        'coordinates': [11.1389204, 43.4586541],
      },
    },
  ],
  "Isola d'Elba": [
    {
      'type': 'Feature',
      'properties': {
        'osm_type': 'R',
        'osm_id': 3259001,
        'osm_key': 'place',
        'osm_value': 'island',
        'type': 'other',
        'name': "Isola d'Elba",
        'county': 'Livorno',
        'state': 'Toscana',
        'country': 'Italia',
      },
      'geometry': {
        'type': 'Point',
        'coordinates': [10.3402239, 42.7902379],
      },
    },
  ],
  'Italia': [
    {
      'type': 'Feature',
      'properties': {
        'osm_type': 'R',
        'osm_id': 365331,
        'osm_key': 'place',
        'osm_value': 'country',
        'type': 'country',
        'name': 'Italia',
        'country': 'Italia',
      },
      'geometry': {
        'type': 'Point',
        'coordinates': [12.674297, 42.6384261],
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

/// Nominatim, searching each of these names in Italian (31/12/2026): the
/// province before its chief town, or the same place more than once.
const Map<String, List<Object?>> nominatimAreas = {
  'Lucca': [
    {
      'osm_type': 'relation',
      'osm_id': 42614,
      'lat': '44.0177639',
      'lon': '10.4544300',
      'category': 'boundary',
      'type': 'administrative',
      'place_rank': 12,
      'addresstype': 'county',
      'name': 'Lucca',
      'display_name': 'Lucca, Toscana, Italia',
      'boundingbox': ['43.7493355', '44.2861712', '10.1433617', '10.7375739'],
    },
    {
      'osm_type': 'relation',
      'osm_id': 42659,
      'lat': '43.8428381',
      'lon': '10.5028760',
      'category': 'boundary',
      'type': 'administrative',
      'place_rank': 16,
      'addresstype': 'city',
      'name': 'Lucca',
      'display_name': 'Lucca, Toscana, Italia',
      'boundingbox': ['43.7582935', '43.9600946', '10.3627442', '10.5737641'],
    },
    {
      'osm_type': 'relation',
      'osm_id': 169923,
      'lat': '47.1281692',
      'lon': '0.9979549',
      'category': 'boundary',
      'type': 'administrative',
      'place_rank': 16,
      'addresstype': 'town',
      'name': 'Loches',
      'display_name': 'Loches, Indre-et-Loire, Centro-Valle della Loira, Francia metropolitana, 37600, Francia',
      'boundingbox': ['47.0839878', '47.1606259', '0.9258825', '1.0230831'],
    },
    {
      'osm_type': 'relation',
      'osm_id': 1664339,
      'lat': '47.2166543',
      'lon': '1.0568329',
      'category': 'boundary',
      'type': 'administrative',
      'place_rank': 14,
      'addresstype': 'municipality',
      'name': 'Loches',
      'display_name': 'Loches, Indre-et-Loire, Centro-Valle della Loira, Francia metropolitana, Francia',
      'boundingbox': ['46.7366610', '47.6961663', '0.5722920', '1.3659439'],
    },
  ],
  'Siena': [
    {
      'osm_type': 'relation',
      'osm_id': 42172,
      'lat': '43.1672059',
      'lon': '11.4675610',
      'category': 'boundary',
      'type': 'administrative',
      'place_rank': 12,
      'addresstype': 'county',
      'name': 'Siena',
      'display_name': 'Siena, Toscana, Italia',
      'boundingbox': ['42.7857809', '43.5484600', '10.9083129', '11.9827957'],
    },
    {
      'osm_type': 'relation',
      'osm_id': 42398,
      'lat': '43.3185536',
      'lon': '11.3316533',
      'category': 'boundary',
      'type': 'administrative',
      'place_rank': 16,
      'addresstype': 'city',
      'name': 'Siena',
      'display_name': 'Siena, Toscana, 53100, Italia',
      'boundingbox': ['43.2498952', '43.3663312', '11.2300025', '11.4285563'],
    },
  ],
  'Verona': [
    {
      'osm_type': 'relation',
      'osm_id': 44107,
      'lat': '45.4424977',
      'lon': '10.9857377',
      'category': 'boundary',
      'type': 'administrative',
      'place_rank': 12,
      'addresstype': 'county',
      'name': 'Verona',
      'display_name': 'Verona, Veneto, Italia',
      'boundingbox': ['45.0530672', '45.8318248', '10.6231032', '11.4913570'],
    },
    {
      'osm_type': 'relation',
      'osm_id': 44830,
      'lat': '45.4384958',
      'lon': '10.9924122',
      'category': 'boundary',
      'type': 'administrative',
      'place_rank': 16,
      'addresstype': 'city',
      'name': 'Verona',
      'display_name': 'Verona, Veneto, 37121-37142, Italia',
      'boundingbox': ['45.3494402', '45.5418375', '10.8768512', '11.1239000'],
    },
    {
      'osm_type': 'relation',
      'osm_id': 442333,
      'lat': '49.9640292',
      'lon': '14.0733907',
      'category': 'boundary',
      'type': 'administrative',
      'place_rank': 14,
      'addresstype': 'town',
      'name': 'Beroun',
      'display_name':
          'Beroun, okres Beroun, Boemia Centrale, 266 01, Repubblica Ceca',
      'boundingbox': ['49.9333782', '50.0035850', '14.0217781', '14.1400800'],
    },
    {
      'osm_type': 'node',
      'osm_id': 153962174,
      'lat': '43.8058478',
      'lon': '-82.8810508',
      'category': 'place',
      'type': 'hamlet',
      'place_rank': 20,
      'addresstype': 'hamlet',
      'name': 'Verona',
      'display_name': "Verona, Sigel Township, Huron County, Michigan, Stati Uniti d'America",
      'boundingbox': ['43.7858478', '43.8258478', '-82.9010508', '-82.8610508'],
    },
    {
      'osm_type': 'relation',
      'osm_id': 80300,
      'lat': '44.7396915',
      'lon': '5.2067494',
      'category': 'boundary',
      'type': 'administrative',
      'place_rank': 18,
      'addresstype': 'city_district',
      'name': 'Véronne',
      'display_name': 'Véronne, Saillans, Die, Drôme, Alvernia-Rodano-Alpi, Francia metropolitana, 26340, Francia',
      'boundingbox': ['44.7088660', '44.7707297', '5.1705943', '5.2347504'],
    },
  ],
  'Parigi': [
    {
      'osm_type': 'relation',
      'osm_id': 7444,
      'lat': '48.8588897',
      'lon': '2.3200410',
      'category': 'boundary',
      'type': 'administrative',
      'place_rank': 15,
      'addresstype': 'suburb',
      'name': 'Parigi',
      'display_name':
          'Parigi, Isola di Francia, Francia metropolitana, Francia',
      'boundingbox': ['48.8155755', '48.9021560', '2.2241220', '2.4697602'],
    },
    {
      'osm_type': 'relation',
      'osm_id': 71525,
      'lat': '48.8534951',
      'lon': '2.3483915',
      'category': 'boundary',
      'type': 'administrative',
      'place_rank': 12,
      'addresstype': 'city',
      'name': 'Parigi',
      'display_name':
          'Parigi, Isola di Francia, Francia metropolitana, Francia',
      'boundingbox': ['48.8155755', '48.9021560', '2.2241220', '2.4697602'],
    },
    {
      'osm_type': 'relation',
      'osm_id': 1641193,
      'lat': '48.8588897',
      'lon': '2.3200410',
      'category': 'boundary',
      'type': 'administrative',
      'place_rank': 14,
      'addresstype': 'city_district',
      'name': 'Parigi',
      'display_name':
          'Parigi, Isola di Francia, Francia metropolitana, Francia',
      'boundingbox': ['48.8155755', '48.9021560', '2.2241220', '2.4697602'],
    },
  ],
  'Sardegna': [
    {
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
    },
    {
      'osm_type': 'relation',
      'osm_id': 6847723,
      'lat': '40.0615028',
      'lon': '9.0975894',
      'category': 'place',
      'type': 'island',
      'place_rank': 17,
      'addresstype': 'island',
      'name': 'Sardegna',
      'display_name': 'Sardegna, Italia',
      'boundingbox': ['38.8640117', '41.2590755', '8.1308446', '9.8288520'],
    },
  ],
  'Toscana': [
    {
      'osm_type': 'relation',
      'osm_id': 41977,
      'lat': '43.4586541',
      'lon': '11.1389204',
      'category': 'boundary',
      'type': 'administrative',
      'place_rank': 8,
      'addresstype': 'state',
      'name': 'Toscana',
      'display_name': 'Toscana, Italia',
      'boundingbox': ['42.2376150', '44.4725419', '9.6867692', '12.3722747'],
    },
  ],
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
