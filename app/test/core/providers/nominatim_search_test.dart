// SPDX-License-Identifier: GPL-3.0-or-later

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:itinerea/core/models/place.dart';
import 'package:itinerea/core/net/http_transport.dart';
import 'package:itinerea/core/net/throttle.dart';
import 'package:itinerea/core/providers/nominatim_search.dart';
import 'package:itinerea/core/providers/service_providers.dart';

import '../../support/fake_transport.dart';
import '../../support/osm_samples.dart';

Matcher _failure(ServiceFailureKind kind) => throwsA(
  isA<ServiceFailure>().having((failure) => failure.kind, 'kind', kind),
);

void main() {
  late FakeTransport transport;

  setUp(() => transport = FakeTransport(osmServices()));

  NominatimDestinationSearch nominatim() => NominatimDestinationSearch(
    transport: transport,
    throttle: Throttle(Duration.zero),
  );

  test('asks once for the text, in the language of the app', () async {
    await nominatim().search('Paris, Texas', language: 'it');

    final uri = transport.requests.single;
    expect(uri.origin, 'https://nominatim.openstreetmap.org');
    expect(uri.path, '/search');
    expect(uri.queryParameters, {
      'q': 'Paris, Texas',
      'format': 'jsonv2',
      'accept-language': 'it',
      'limit': '5',
    });
  });

  test('reads name, address, position, identifier, kind and extent', () async {
    final found = await nominatim().search('kyoto', language: 'it');

    expect(found.single.place.toJson(), {
      'name': 'Kyoto',
      'coordinates': {'lat': 35.0115754, 'lon': 135.7681441},
      'address': 'Prefettura di Kyoto, Giappone',
      'osmId': 'R357794',
      'extentKm': 34,
    });
    expect(found.single.category, 'boundary:administrative');
  });

  test('without network, busy or blocked it says so', () async {
    for (final (status, kind) in [
      (429, ServiceFailureKind.busy),
      (503, ServiceFailureKind.busy),
      (403, ServiceFailureKind.badResponse),
    ]) {
      transport.handler = (_) => jsonAnswer(null, status: status);
      await expectLater(
        nominatim().search('Kyoto', language: 'en'),
        _failure(kind),
        reason: '$status',
      );
    }
    transport.goOffline();
    await expectLater(
      nominatim().search('Kyoto', language: 'en'),
      _failure(ServiceFailureKind.noConnection),
    );
  });

  // Time moves only with pump: the second request must wait for it.
  testWidgets('a search and a lookup share one limit, over a second apart', (
    tester,
  ) async {
    final container = ProviderContainer(
      overrides: [httpTransportProvider.overrideWithValue(transport)],
    );
    addTearDown(container.dispose);

    unawaited(
      container.read(destinationSearchProvider).search('Kyoto', language: 'en'),
    );
    unawaited(
      container
          .read(placeDetailsProvider)
          .details('W477279033', language: 'en'),
    );
    await tester.pump(const Duration(milliseconds: 1000));
    expect(transport.requests.map((uri) => uri.path), ['/search']);

    await tester.pump(const Duration(milliseconds: 100));
    expect(transport.requests.map((uri) => uri.path), ['/search', '/lookup']);
  });

  group('reading the answer', () {
    List<PlaceSuggestion> parse(List<Object?> places) =>
        NominatimDestinationSearch.parse(places);

    test('an address without a name is named after its street', () {
      final place = parse([nominatimHouse]).single.place;

      expect(place.name, '12, Via di Città');
      expect(
        place.address,
        'Contrada della Civetta, Terzo di San Martino, Siena, Toscana, '
        '53100, Italia',
      );
      expect(place.osmId, 'N6964626454');
    });

    test('a longer name that starts the same is not cut', () {
      final place = parse([
        {...nominatimKyoto, 'display_name': 'Kyoto-shi, Kinki, Giappone'},
      ]).single.place;

      expect(place.name, 'Kyoto');
      expect(place.address, 'Kyoto-shi, Kinki, Giappone');
    });

    test('a country has no address: only its name', () {
      expect(parse([nominatimFrancia]).single.place.address, isNull);
    });

    test('places without a name or a valid position are left out', () {
      final places = parse([
        {...nominatimKyoto, 'name': null, 'display_name': ' '},
        {...nominatimKyoto, 'lat': '95'},
        {...nominatimKyoto, 'lon': '181'},
        {...nominatimKyoto, 'lat': 'NaN'},
        {...nominatimKyoto, 'lat': 35.01},
        {...nominatimKyoto}..remove('lon'),
        'not a place',
        nominatimSardegna,
      ]);

      expect(places.map((found) => found.place.name), ['Sardegna']);
    });

    List<(String, String?, WideArea?)> read(String name) => [
      for (final PlaceSuggestion(:place, :area) in parse(nominatimAreas[name]!))
        (place.name, place.osmId, area),
    ];

    test('a town and its province are two, the town first', () {
      // The service gives the province first. An address with a postcode is
      // the same as without: "Loches" is one place.
      expect(read('Lucca'), [
        ('Lucca', 'R42659', null),
        ('Lucca', 'R42614', WideArea.county),
        ('Loches', 'R169923', null),
      ]);
      expect(read('Siena'), [
        ('Siena', 'R42398', null),
        ('Siena', 'R42172', WideArea.county),
      ]);
      // The village in Michigan stays where it was: it is another Verona.
      expect(read('Verona'), [
        ('Verona', 'R44830', null),
        ('Verona', 'R44107', WideArea.county),
        ('Beroun', 'R442333', null),
        ('Verona', 'N153962174', null),
        ('Véronne', 'R80300', null),
      ]);
    });

    test('places nobody could tell apart are one, the first', () {
      // A city, a district and an arrondissement; a region and its island.
      expect(read('Parigi'), [('Parigi', 'R7444', null)]);
      expect(read('Sardegna'), [('Sardegna', 'R7361997', WideArea.state)]);
      expect(read('Toscana'), [('Toscana', 'R41977', WideArea.state)]);
    });

    test('a town goes first also when its address says more', () {
      final [province as Map<String, Object?>, town as Map<String, Object?>] =
          nominatimAreas['Siena']!;
      final places = parse([
        province,
        // Not a town, though it is in the province and has its name.
        {
          ...town,
          'osm_id': 1,
          'addresstype': 'railway',
          'display_name': 'Siena, Viale Mazzini, Siena, Toscana, 53100, Italia',
        },
        {
          ...town,
          'display_name': 'Siena, Terre di Siena, Siena, Toscana, Italia',
        },
      ]);

      expect(places.map((found) => found.place.osmId), [
        'R42398',
        'R42172',
        'R1',
      ]);
    });

    test('every kind of town goes before its province', () {
      final [province as Map<String, Object?>, town as Map<String, Object?>] =
          nominatimAreas['Siena']!;
      for (final type in ['city', 'town', 'village']) {
        expect(
          parse([
            province,
            {...town, 'addresstype': type},
          ]).map((found) => found.place.osmId),
          ['R42398', 'R42172'],
          reason: type,
        );
      }
    });

    test('only the town of the province goes before it', () {
      final [province as Map<String, Object?>, town as Map<String, Object?>] =
          nominatimAreas['Siena']!;
      for (final (name, address) in [
        // The same name, elsewhere.
        ('Siena', 'Siena, Yaba, Boucle du Mouhoun, Burkina Faso'),
        // In the province, with another name.
        ('Pienza', 'Pienza, Siena, Toscana, 53026, Italia'),
      ]) {
        expect(
          parse([
            province,
            {...town, 'name': name, 'display_name': address},
          ]).map((found) => found.place.osmId),
          ['R42172', 'R42398'],
          reason: address,
        );
      }
    });

    test('says which places are wide areas', () {
      for (final (type, area) in [
        ('country', WideArea.country),
        ('state', WideArea.state),
        ('region', WideArea.state),
        ('province', WideArea.county),
        ('state_district', WideArea.county),
        ('county', WideArea.county),
        ('island', WideArea.island),
        ('city', null),
        ('municipality', null),
        (null, null),
        (3, null),
      ]) {
        expect(
          parse([
            {...nominatimKyoto, 'addresstype': type},
          ]).single.area,
          area,
          reason: '$type',
        );
      }
      // Five villages that somebody calls a region: a point, no borders.
      expect(parse([nominatimCinqueTerre]).single.area, isNull);
    });

    test('same name, other place: both', () {
      final places = parse([
        nominatimParisTexas,
        {
          ...nominatimParisTexas,
          'osm_id': 1,
          'display_name':
              "Paris, Henry County, Tennessee, Stati Uniti d'America",
        },
      ]);

      expect(places, hasLength(2));
    });

    test('never more places than asked for', () {
      final places = parse([
        for (var id = 1; id <= 9; id++)
          {...nominatimKyoto, 'osm_id': id, 'display_name': 'Kyoto, $id'},
      ]);

      expect(places, hasLength(5));
    });

    test('an identifier of another kind is dropped, the place stays', () {
      for (final wrong in [
        {'osm_type': 'planet'},
        {'osm_id': '357794'},
        {'osm_id': -3},
      ]) {
        final place = parse([
          {...nominatimKyoto, ...wrong},
        ]).single.place;

        expect(place.osmId, isNull, reason: '$wrong');
        expect(place.name, 'Kyoto');
      }
    });

    test('texts from outside are cut to a sensible length', () {
      final place = parse([
        {
          ...nominatimKyoto,
          'name': 'a' * 300,
          'display_name': '${'a' * 300}, ${'b' * 300}',
        },
      ]).single.place;

      expect(place.name, hasLength(200));
      expect(place.address, 'b' * 200);
    });

    test('an answer that is not a list is a bad answer', () {
      for (final json in [
        {'error': 'x'},
        'text',
        null,
      ]) {
        expect(
          () => NominatimDestinationSearch.parse(json),
          _failure(ServiceFailureKind.badResponse),
          reason: '$json',
        );
      }
    });
  });

  group('how far a place extends', () {
    int? extent(double lat, double lon, Object? box) =>
        NominatimDestinationSearch.extentKm(
          Coordinates(lat: lat, lon: lon),
          box,
        );

    test('from the centre to the farthest side, at most 500 km', () {
      for (final (place, km) in [
        (nominatimSardegna, 137),
        (nominatimHonolulu, 21),
        // 13,785 km with the lands overseas: 500 means "500 or more".
        (nominatimFrancia, 500),
      ]) {
        expect(
          NominatimDestinationSearch.parse([place]).single.place.extentKm,
          km,
          reason: '${place['name']}',
        );
      }
    });

    test('a single point has none: its box is made up', () {
      final place = NominatimDestinationSearch.parse([nominatimCinqueTerre])
          .single
          .place;

      expect(place.name, 'Cinque Terre');
      expect(place.extentKm, isNull);
    });

    // As Nominatim gives them (24/12/2026): boxes as wide as the globe.
    test('places across the 180th meridian', () {
      expect(
        extent(-16.8261493, -179.9354607, [
          '-17.0118282',
          '-16.6857287',
          '-180.0000000',
          '180.0000000',
        ]),
        21,
        reason: 'Taveuni, a small island',
      );
      expect(
        extent(-18.1239696, 179.0122737, [
          '-21.9434274',
          '-12.2613866',
          '-180.0000000',
          '180.0000000',
        ]),
        500,
        reason: 'Fiji',
      );
      expect(
        extent(-41.5000831, 172.8344077, [
          '-52.8213687',
          '-29.0303303',
          '-179.0591530',
          '179.3643594',
        ]),
        500,
        reason: 'New Zealand',
      );
      // An island that ends 0.3° beyond the meridian, not 359.7° away.
      expect(extent(0, 179.9, ['-0.1', '0.1', '179.7', '-179.8']), 33);
    });

    test('the order of the sides does not matter', () {
      expect(
        extent(40.0912813, 9.0305773, [
          '41.3131122',
          '38.8590846',
          '9.8293196',
          '8.1308446',
        ]),
        137,
      );
    });

    test('without a box that can be read there is none', () {
      for (final box in [
        null,
        'box',
        <Object?>[],
        ['38.8', '41.3', '8.1'],
        ['38.8', '41.3', '8.1', 'x'],
        ['38.8', '41.3', '8.1', null],
        ['38.8', '41.3', 'NaN', '9.8'],
        ['38.8', '91', '8.1', '9.8'],
        ['38.8', '41.3', '8.1', '200'],
      ]) {
        expect(extent(40.09, 9.03, box), isNull, reason: '$box');
      }
    });

    test('under one kilometre there is none', () {
      expect(extent(43.3, 11.3, ['43.295', '43.305', '11.3', '11.3']), isNull);
      expect(extent(43.3, 11.3, ['43.29', '43.31', '11.3', '11.3']), 1);
    });
  });
}
