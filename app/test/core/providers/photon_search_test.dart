// SPDX-License-Identifier: GPL-3.0-or-later

import 'package:flutter_test/flutter_test.dart';
import 'package:itinerea/core/models/place.dart';
import 'package:itinerea/core/net/http_transport.dart';
import 'package:itinerea/core/net/throttle.dart';
import 'package:itinerea/core/providers/photon_search.dart';

import '../../support/fake_transport.dart';
import '../../support/osm_samples.dart';

Matcher _failure(ServiceFailureKind kind) => throwsA(
  isA<ServiceFailure>().having((failure) => failure.kind, 'kind', kind),
);

void main() {
  late FakeTransport transport;

  setUp(() => transport = FakeTransport(osmServices()));

  PhotonPlaceSearch photon({Uri? baseUrl}) => PhotonPlaceSearch(
    transport: transport,
    baseUrl: baseUrl,
    throttle: Throttle(Duration.zero),
  );

  test('reads names, addresses, positions, identifiers and kinds', () async {
    final places = await photon().search('Uffizi', language: 'en');

    expect(places, hasLength(3));
    final museum = places.first;
    expect(museum.place.name, 'Galleria degli Uffizi');
    expect(museum.place.address, 'Via dei Girolami, Firenze, Italia');
    expect(museum.place.osmId, 'W477279033');
    expect(museum.place.coordinates!.lat, 43.7683129);
    expect(museum.place.coordinates!.lon, 11.2558009);
    expect(museum.category, 'tourism:museum');
    expect(places[1].place.address, 'Via della Ninna 5, Firenze, Italia');
    expect(places[2].place.osmId, 'W23298781');
  });

  test(
    'asks the public instance with the text, a limit and the language',
    () async {
      await photon().search('  Uffizi  ', language: 'en');

      final uri = transport.requests.single;
      expect(uri.origin, 'https://photon.komoot.io');
      expect(uri.path, '/api/');
      expect(uri.queryParameters, {'q': 'Uffizi', 'limit': '6', 'lang': 'en'});
    },
  );

  test('a language the public instance refuses asks for local names', () async {
    final search = photon();

    await search.search('Uffizi', language: 'it');
    await search.search('Uffizi', language: 'fr');

    expect(transport.requests.map((uri) => uri.queryParameters['lang']), [
      'default',
      'fr',
    ]);
  });

  test('prefers places near the day, giving only a rounded position', () async {
    await photon().search(
      'Duomo',
      language: 'en',
      near: const PlaceSnapshot(
        name: 'Hotel',
        coordinates: Coordinates(lat: 43.771234, lon: 11.256789),
      ),
    );

    final query = transport.requests.single.queryParameters;
    expect(query['lat'], '43.77');
    expect(query['lon'], '11.26');
    expect(query['location_bias_scale'], '0.1');
    expect(query, isNot(contains('zoom')));
  });

  test('around a place over 50 km wide it looks farther away', () async {
    final search = photon();
    PlaceSnapshot area(int? km) => PlaceSnapshot(
      name: 'Sardegna',
      coordinates: const Coordinates(lat: 40.0912813, lon: 9.0305773),
      extentKm: km,
    );

    for (final km in [null, 50, 51, 500]) {
      await search.search('Museo', language: 'en', near: area(km));
    }

    // Two requests, not four: the width in kilometres is not sent.
    expect(
      [for (final uri in transport.requests) uri.queryParameters['zoom']],
      [null, '8'],
    );
    final wide = transport.requests.last.queryParameters;
    expect(wide['lat'], '40.09');
    expect(wide['lon'], '9.03');
    expect(wide['location_bias_scale'], '0.1');
  });

  test('a start without a position is no start', () async {
    await photon().search(
      'Museo',
      language: 'en',
      near: const PlaceSnapshot(name: 'Casa di Aiko', extentKm: 500),
    );

    expect(transport.requests.single.queryParameters.keys, [
      'q',
      'limit',
      'lang',
    ]);
  });

  test('fewer than three letters are not searched', () async {
    expect(await photon().search(' Uf ', language: 'en'), isEmpty);
    expect(transport.requests, isEmpty);
  });

  test('the same text is not asked twice', () async {
    final search = photon();

    await search.search('Uffizi', language: 'en');
    final again = await search.search('  uffizi ', language: 'en');

    expect(again, hasLength(3));
    expect(transport.requests, hasLength(1));
    await search.search('Uffizi', language: 'fr');
    expect(transport.requests, hasLength(2), reason: 'another language');
  });

  test('a failure is not kept: the same text is asked again', () async {
    final search = photon();
    transport.goOffline();

    await expectLater(
      search.search('Uffizi', language: 'en'),
      _failure(ServiceFailureKind.noConnection),
    );
    transport.handler = osmServices();

    expect(await search.search('Uffizi', language: 'en'), hasLength(3));
    expect(transport.requests, hasLength(2));
  });

  test('a service that asks to slow down is busy', () async {
    transport.handler = (_) =>
        jsonAnswer({'message': 'slow down'}, status: 429);

    await expectLater(
      photon().search('Uffizi', language: 'en'),
      _failure(ServiceFailureKind.busy),
    );
  });

  test('an own instance keeps its path', () async {
    transport.handler = (_) => jsonAnswer(photonUffizi);

    await photon(baseUrl: Uri.parse('https://geo.example.org/photon/'))
        .search('Uffizi', language: 'en');

    final uri = transport.requests.single;
    expect('${uri.origin}${uri.path}', 'https://geo.example.org/photon/api/');
  });

  group('reading the answer', () {
    Map<String, Object?> feature(
      Map<String, Object?> properties, [
      List<Object?> coordinates = const [11.33, 43.32],
    ]) => {
      'type': 'Feature',
      'properties': properties,
      'geometry': {'type': 'Point', 'coordinates': coordinates},
    };

    List<PlaceSuggestion> parse(List<Object?> features) =>
        PhotonPlaceSearch.parse({
          'type': 'FeatureCollection',
          'features': features,
        });

    test('an address without a name is named after its street', () {
      final places = parse([
        feature({
          'osm_type': 'N',
          'osm_id': 1,
          'street': 'Via di Città',
          'housenumber': '12',
          'city': 'Siena',
          'country': 'Italia',
        }),
      ]);

      expect(places.single.place.name, 'Via di Città 12');
      expect(places.single.place.address, 'Siena, Italia');
    });

    test('places without a name or a valid position are left out', () {
      final places = parse([
        feature({'osm_type': 'N', 'osm_id': 1}),
        feature({'name': 'Nowhere'}, [11.0, 95.0]),
        feature({'name': 'Nowhere either'}, ['x', 'y']),
        {
          'type': 'Feature',
          'properties': {'name': 'No geometry'},
        },
        'not a feature',
        feature({'name': 'Piazza del Campo'}),
      ]);

      expect(places.map((place) => place.place.name), ['Piazza del Campo']);
      expect(places.single.place.osmId, isNull);
      expect(places.single.category, isNull);
    });

    test('the same place is offered once', () {
      final places = parse([
        feature({'osm_type': 'R', 'osm_id': 42, 'name': 'Siena'}),
        feature({'osm_type': 'R', 'osm_id': 42, 'name': 'Siena'}),
      ]);

      expect(places, hasLength(1));
      expect(places.single.place.osmId, 'R42');
    });

    List<(String?, WideArea?)> read(List<Object?> features) => [
      for (final PlaceSuggestion(:place, :area) in parse(features))
        (place.osmId, area),
    ];

    test('a town goes before the province of its name, the rest stays', () {
      // The service gives the province first, then a station and a village in
      // Burkina Faso.
      expect(read(photonAreas['Siena']!), [
        ('R42398', null),
        ('R42172', WideArea.county),
        ('N11539665527', null),
        ('N902956008', null),
      ]);
      // Already in order, then a motorway exit.
      expect(read(photonAreas['Pisa']!), [
        ('R42527', null),
        ('R42338', WideArea.county),
        ('N29380929', null),
      ]);
    });

    test('only the town of that province goes before it', () {
      final [province, town as Map<String, Object?>, station, village] =
          photonAreas['Siena']!;
      final properties = town['properties']! as Map<String, Object?>;
      for (final (what, other) in [
        ('a station', station),
        ('a village in another country', village),
        for (final (what, change) in [
          ('a town of its name in another country', {'country': 'Mali'}),
          ('a town of its name in another region', {'state': 'Umbria'}),
          ('a town of its name in another province', {'county': 'Pisa'}),
          ('a town of which it does not say the province', {'county': null}),
          ('another town of the province', {'name': 'Pienza'}),
          ('a district of its name', {'type': 'district'}),
        ])
          (
            what,
            {
              ...town,
              'properties': {...properties, 'osm_id': 1, ...change},
            },
          ),
      ]) {
        expect(read([province, other]).first, (
          'R42172',
          WideArea.county,
        ), reason: what);
      }
    });

    test('the town goes just before its province, wherever that is', () {
      final [province, town as Map<String, Object?>, station, village] =
          photonAreas['Siena']!;
      expect(read([station, province, village, town]), [
        ('N11539665527', null),
        ('R42398', null),
        ('R42172', WideArea.county),
        ('N902956008', null),
      ]);

      // Not before another province, nor before what is not a province.
      final pisa = photonAreas['Pisa']![1];
      expect(read([pisa, town]).first, ('R42338', WideArea.county));
      final other = {
        ...town,
        'properties': {
          ...town['properties']! as Map<String, Object?>,
          'osm_id': 1,
          'type': 'other',
        },
      };
      expect(read([other, town]).first, ('R1', null));
    });

    test('says which places are wide areas', () {
      expect(read(photonAreas['Toscana']!), [('R41977', WideArea.state)]);
      expect(read(photonAreas["Isola d'Elba"]!), [
        ('R3259001', WideArea.island),
      ]);
      expect(read(photonAreas['Italia']!), [('R365331', WideArea.country)]);
      final uffizi = PhotonPlaceSearch.parse(photonUffizi);
      expect(uffizi, hasLength(3));
      expect(uffizi.map((found) => found.area), everyElement(isNull));
    });

    test('a kind missing or unknown is no wide area', () {
      for (final type in [null, 'other', 'province', '', 3]) {
        expect(
          parse([
            feature({'name': 'Siena', 'type': ?type}),
          ]).single.area,
          isNull,
          reason: '$type',
        );
      }
      const archipelago = {
        'name': 'Arcipelago Toscano',
        'type': 'other',
        'osm_key': 'place',
        'osm_value': 'archipelago',
      };
      expect(parse([feature(archipelago)]).single.area, isNull);
    });

    test('texts from outside are cut to a sensible length', () {
      final places = parse([
        feature({'name': 'a' * 300, 'city': 'b' * 300}),
      ]);

      expect(places.single.place.name, hasLength(200));
      expect(places.single.place.address, hasLength(200));
    });

    test('an answer that is not a list of places is a bad answer', () {
      for (final json in [
        <String, Object?>{},
        <Object?>[],
        'text',
        {'features': 'none'},
      ]) {
        expect(
          () => PhotonPlaceSearch.parse(json),
          _failure(ServiceFailureKind.badResponse),
          reason: '$json',
        );
      }
    });
  });
}
