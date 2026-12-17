// SPDX-License-Identifier: GPL-3.0-or-later

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:itinerea/core/models/place.dart';
import 'package:itinerea/core/models/route.dart';
import 'package:itinerea/core/models/stop.dart';
import 'package:itinerea/core/net/http_transport.dart';
import 'package:itinerea/core/net/throttle.dart';
import 'package:itinerea/core/providers/providers.dart';
import 'package:itinerea/core/providers/valhalla_routing.dart';

import '../../support/fake_transport.dart';
import '../../support/valhalla_samples.dart';

Matcher _failure(ServiceFailureKind kind) => throwsA(
  isA<ServiceFailure>().having((failure) => failure.kind, 'kind', kind),
);

Matcher _noRoute(RouteFailureKind kind) => throwsA(
  isA<RouteFailure>().having((failure) => failure.kind, 'kind', kind),
);

const Coordinates _florence = Coordinates(lat: 43.7696, lon: 11.2558);
const Coordinates _siena = Coordinates(lat: 43.3188, lon: 11.3308);

void main() {
  late FakeTransport transport;

  setUp(
    () => transport = FakeTransport(
      (uri) => TransportResponse(200, valhallaRecorded('moto_fastest')),
    ),
  );

  ValhallaRouting valhalla({Throttle? throttle}) => ValhallaRouting(
    transport: transport,
    throttle: throttle ?? Throttle(Duration.zero),
  );

  Future<RouteCalculation> florenceSiena(
    ValhallaRouting routing, {
    LegMode mode = LegMode.motorbike,
  }) => routing.route(from: _florence, to: _siena, mode: mode);

  Map<String, Object?> request(Uri uri) =>
      jsonDecode(uri.queryParameters['json']!) as Map<String, Object?>;

  test(
    'asks the public instance once, with the means and the app named',
    () async {
      await florenceSiena(valhalla());

      final uri = transport.requests.single;
      expect(uri.origin, 'https://valhalla1.openstreetmap.de');
      expect(uri.path, '/route');
      expect(request(uri), {
        'locations': [
          {'lat': 43.7696, 'lon': 11.2558, 'type': 'break'},
          {'lat': 43.3188, 'lon': 11.3308, 'type': 'break'},
        ],
        'costing': 'motorcycle',
        'directions_type': 'maneuvers',
        'units': 'kilometers',
      });
      expect(transport.headers.single, {
        'X-Client-Id': 'github.com/NotEnjoyingThis/itinerea',
      });
    },
  );

  test(
    'each means on roads has its costing; other means are refused',
    () async {
      final routing = valhalla();
      for (final (mode, costing) in [
        (LegMode.walk, 'pedestrian'),
        (LegMode.car, 'auto'),
        (LegMode.bike, 'bicycle'),
      ]) {
        await florenceSiena(routing, mode: mode);
        expect(request(transport.requests.last)['costing'], costing);
      }

      expect(
        () => florenceSiena(routing, mode: LegMode.train),
        throwsArgumentError,
      );
      expect(transport.requests, hasLength(3));
    },
  );

  test('positions are sent to about a metre', () async {
    await valhalla().route(
      from: const Coordinates(lat: 43.76961234, lon: 11.25581234),
      to: _siena,
      mode: LegMode.car,
    );

    final locations = request(transport.requests.single)['locations']!;
    expect((locations as List<Object?>).first, {
      'lat': 43.76961,
      'lon': 11.25581,
      'type': 'break',
    });
  });

  test(
    'reads the recorded route from Florence to Siena by motorbike',
    () async {
      final route = await florenceSiena(valhalla());

      expect(route.durationMin, 71);
      expect(route.distanceM, 79754);
      expect(route.highwayM, 60225);
      expect(route.tollM, 6056);
      expect(route.ferryM, 0);
      expect(route.unpavedM, 0);
      final points = decodePolyline6(route.geometry);
      expect(points.first.distanceTo(_florence), lessThan(200));
      expect(points.last.distanceTo(_siena), lessThan(200));
    },
  );

  test('the same leg is asked once; another leg is asked', () async {
    final routing = valhalla();

    await florenceSiena(routing);
    await florenceSiena(routing);
    await florenceSiena(routing, mode: LegMode.car);

    expect(transport.requests, hasLength(2));
  });

  test('a failure is not kept: the same leg is asked again', () async {
    final routing = valhalla();
    transport.goOffline();
    await expectLater(
      florenceSiena(routing),
      _failure(ServiceFailureKind.noConnection),
    );

    transport.handler = (uri) => valhallaAnswer();
    expect((await florenceSiena(routing)).durationMin, 10);
    expect(transport.requests, hasLength(2));
  });

  test('two requests start at least 1.1 seconds apart', () async {
    var now = DateTime.utc(2026, 12, 17, 10);
    final waits = <Duration>[];
    final routing = valhalla(
      throttle: Throttle(
        ValhallaRouting.minimumInterval,
        now: () => now,
        wait: (duration) async {
          waits.add(duration);
          now = now.add(duration);
        },
      ),
    );

    await florenceSiena(routing);
    await florenceSiena(routing, mode: LegMode.car);

    expect(ValhallaRouting.minimumInterval, const Duration(milliseconds: 1100));
    expect(waits, [const Duration(milliseconds: 1100)]);
  });

  group('when Valhalla finds no route', () {
    // The codes of Valhalla 3.9 (src/exceptions.cc), one test each.
    for (final (code, kind, meaning) in [
      (154, RouteFailureKind.tooLong, 'the leg is longer than its limit'),
      (170, RouteFailureKind.unconnected, 'the stops are not connected'),
      (171, RouteFailureKind.noRoadNearby, 'no road near a stop'),
      (442, RouteFailureKind.noRoute, 'no way between the stops'),
    ]) {
      test('$code: $meaning', () async {
        transport.handler = (uri) => valhallaError(code);

        await expectLater(florenceSiena(valhalla()), _noRoute(kind));
      });
    }

    test('other codes and other errors are bad answers', () async {
      for (final answer in [
        // "Location is unreachable": a code of the matrix, not of /route.
        valhallaError(441),
        const TransportResponse(400, 'Bad Request'),
        const TransportResponse(500, '{"error_code": 442}'),
      ]) {
        transport.handler = (uri) => answer;
        await expectLater(
          florenceSiena(valhalla()),
          _failure(ServiceFailureKind.badResponse),
        );
      }
    });

    test('a service that asks to slow down is busy', () async {
      transport.handler = (uri) => const TransportResponse(429, '');

      await expectLater(
        florenceSiena(valhalla()),
        _failure(ServiceFailureKind.busy),
      );
    });
  });

  group('ValhallaRouting.parse', () {
    Map<String, Object?> answer({
      num seconds = 600,
      num km = 5,
      String shape = florenceSienaLine,
    }) =>
        jsonDecode(valhallaAnswer(seconds: seconds, km: km, shape: shape).body)
            as Map<String, Object?>;

    test('adds up the manoeuvres on motorways, tolls, ferries, dirt', () {
      final json = answer(km: 30);
      final leg = ((json['trip']! as Map)['legs'] as List).single as Map;
      leg['maneuvers'] = [
        {'length': 10.5, 'highway': true, 'toll': true},
        {'length': 2, 'ferry': true},
        {'length': 1.25, 'rough': true},
        {'length': 4, 'highway': false},
        {'length': -3, 'rough': true},
        'not a manoeuvre',
      ];

      final route = ValhallaRouting.parse(json);

      expect(route.highwayM, 10500);
      expect(route.tollM, 10500);
      expect(route.ferryM, 2000);
      expect(route.unpavedM, 1250);
    });

    test('an answer that is not one plausible leg is a bad answer', () {
      final twoLegs = answer();
      final legs = (twoLegs['trip']! as Map)['legs'] as List;
      legs.add(legs.single);
      final miles = answer();
      (miles['trip']! as Map)['units'] = 'miles';

      for (final json in [
        null,
        'Florence',
        {'trip': <String, Object?>{}},
        twoLegs,
        miles,
        answer(seconds: -1),
        answer(km: 50000),
        answer(shape: ''),
        answer(shape: '_onnrA'),
        answer(shape: 'not a polyline!'),
      ]) {
        expect(
          () => ValhallaRouting.parse(json),
          throwsA(
            isA<ServiceFailure>().having(
              (failure) => failure.kind,
              'kind',
              ServiceFailureKind.badResponse,
            ),
          ),
          reason: '$json',
        );
      }
    });
  });

  group('decodePolyline6', () {
    test('gives the points of a polyline of Valhalla', () {
      final points = decodePolyline6(florenceSienaLine);

      expect(points.map((point) => (point.lat, point.lon)), [
        (43.7696, 11.2558),
        (43.3188, 11.3308),
      ]);
    });

    test('refuses cut text, other characters and points off the Earth', () {
      // Cut after a latitude; a space; a latitude of 91 degrees.
      for (final text in ['_onnrAo~~mT~moZ', '_onnrA o~~mT', '_keqlD?']) {
        expect(
          () => decodePolyline6(text),
          throwsFormatException,
          reason: text,
        );
      }
    });
  });
}
