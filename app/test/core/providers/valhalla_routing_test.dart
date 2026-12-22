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
    RouteProfile profile = const RouteProfile(),
    List<Coordinates> waypoints = const [],
  }) => routing.route(
    from: _florence,
    to: _siena,
    mode: mode,
    profile: profile,
    waypoints: waypoints,
  );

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

  group('waypoints (F1.5)', () {
    const greve = Coordinates(lat: 43.58391234, lon: 11.31761234);
    const radda = Coordinates(lat: 43.4867, lon: 11.3745);

    test('go between the stops in their order, passed through without a stop, '
        'to about a metre', () async {
      await florenceSiena(valhalla(), waypoints: const [greve, radda]);

      expect(request(transport.requests.single)['locations'], [
        {'lat': 43.7696, 'lon': 11.2558, 'type': 'break'},
        {'lat': 43.58391, 'lon': 11.31761, 'type': 'via'},
        {'lat': 43.4867, 'lon': 11.3745, 'type': 'via'},
        {'lat': 43.3188, 'lon': 11.3308, 'type': 'break'},
      ]);
    });

    test('a leg through other points is asked, through the same ones it is '
        'not', () async {
      final routing = valhalla();

      await florenceSiena(routing);
      await florenceSiena(routing, waypoints: const [greve]);
      await florenceSiena(routing, waypoints: const [greve, radda]);
      await florenceSiena(routing, waypoints: const [radda, greve]);
      expect(transport.requests, hasLength(4));

      // As when the user undoes: every answer is still in memory.
      await florenceSiena(routing, waypoints: const [greve]);
      await florenceSiena(routing);
      expect(transport.requests, hasLength(4));
    });

    test('a curvy route passes through them in both requests', () async {
      await florenceSiena(
        valhalla(),
        profile: const RouteProfile(preference: RoutePreference.curvy),
        waypoints: const [greve],
      );

      expect(transport.requests, hasLength(2));
      for (final uri in transport.requests) {
        expect(
          (request(uri)['locations']! as List<Object?>)
              .cast<Map<String, Object?>>()
              .map((location) => location['type']),
          ['break', 'via', 'break'],
        );
      }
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

  test('the same leg asked again before the answer is not a second request; '
      'a failure reaches both', () async {
    // As the open day and the screen that edits the route.
    final routing = valhalla();

    final both = [florenceSiena(routing), florenceSiena(routing)];
    for (final route in await Future.wait(both)) {
      expect(route.durationMin, 71);
    }
    expect(transport.requests, hasLength(1));

    transport.goOffline();
    await Future.wait([
      for (var i = 0; i < 2; i++)
        expectLater(
          florenceSiena(routing, mode: LegMode.bike),
          _failure(ServiceFailureKind.noConnection),
        ),
    ]);
    expect(transport.requests, hasLength(2));

    transport.handler = (uri) => valhallaAnswer();
    await florenceSiena(routing, mode: LegMode.bike);
    expect(transport.requests, hasLength(3));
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

  group('preferences (F1.5)', () {
    const avoidAll = RouteProfile(
      avoidHighways: true,
      avoidTolls: true,
      avoidFerries: true,
    );
    const curvy = RouteProfile(preference: RoutePreference.curvy);

    test('the roads to avoid are asked by car and by motorbike only', () async {
      final routing = valhalla();
      for (final (mode, costing) in [
        (LegMode.car, 'auto'),
        (LegMode.motorbike, 'motorcycle'),
      ]) {
        await florenceSiena(routing, mode: mode, profile: avoidAll);
        expect(request(transport.requests.last)['costing_options'], {
          costing: {'use_highways': 0, 'use_tolls': 0, 'use_ferry': 0},
        });
      }
      for (final mode in [LegMode.walk, LegMode.bike]) {
        await florenceSiena(routing, mode: mode, profile: avoidAll);
        expect(
          request(transport.requests.last),
          isNot(contains('costing_options')),
        );
      }
      expect(transport.requests, hasLength(4));
    });

    test('a car never asks for bends, nor as a motorbike', () async {
      await florenceSiena(valhalla(), mode: LegMode.car, profile: curvy);

      final asked = request(transport.requests.single);
      expect(asked['costing'], 'auto');
      expect(asked, isNot(contains('costing_options')));
    });

    test('a curvy route by motorbike: the fastest one, then the curvy one, '
        'which says how much longer it takes', () async {
      transport.handler = (uri) => TransportResponse(
        200,
        valhallaRecorded(
          uri.queryParameters['json']!.contains('use_curvature')
              ? 'moto_curvy'
              : 'moto_fastest',
        ),
      );

      final route = await florenceSiena(
        valhalla(),
        profile: curvy.copyWith(avoidFerries: true),
      );

      expect(
        transport.requests
            .map(request)
            .map((asked) => asked['costing_options']),
        [
          {
            'motorcycle': {'use_ferry': 0},
          },
          {
            'motorcycle': {'use_ferry': 0, 'use_curvature': 1},
          },
        ],
      );
      // The recorded routes: 2 h 32 and 90.9 km, against 1 h 11.
      expect(route.durationMin, 152);
      expect(route.distanceM, 90927);
      expect(route.fastestMin, 71);
      expect(route.durationMin - route.fastestMin!, 81);
    });

    test('an instance without curvy routes gives the fastest one, without '
        'error', () async {
      // The answer recorded without bends, to both requests: as an instance
      // that does not know use_curvature, which it ignores.
      final route = await florenceSiena(valhalla(), profile: curvy);

      expect(transport.requests, hasLength(2));
      expect(route.durationMin, 71);
      expect(route.distanceM, 79754);
      expect(route.fastestMin, isNull);
    });

    test(
      'a curvy request that fails gives the fastest one, without error',
      () async {
        for (final failure in <TransportResponse Function()>[
          () => throw const ServiceFailure(ServiceFailureKind.noConnection),
          () => const TransportResponse(429, ''),
          () => valhallaError(442),
          () => const TransportResponse(500, ''),
        ]) {
          transport.handler = (uri) =>
              uri.queryParameters['json']!.contains('use_curvature')
              ? failure()
              : TransportResponse(200, valhallaRecorded('moto_fastest'));

          final route = await florenceSiena(valhalla(), profile: curvy);

          expect(route.durationMin, 71);
          expect(route.fastestMin, isNull);
        }
      },
    );

    test('the fastest route is not asked again for the curvy one', () async {
      final routing = valhalla();

      await florenceSiena(routing);
      await florenceSiena(routing, profile: curvy);

      expect(transport.requests, hasLength(2));
      expect(request(transport.requests.last)['costing_options'], {
        'motorcycle': {'use_curvature': 1},
      });
    });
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
