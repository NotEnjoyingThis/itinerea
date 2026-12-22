// SPDX-License-Identifier: GPL-3.0-or-later

import 'dart:async';
import 'dart:convert';

import '../models/place.dart';
import '../models/route.dart';
import '../models/stop.dart';
import '../net/app_info.dart';
import '../net/http_transport.dart';
import '../net/throttle.dart';
import 'providers.dart';
import 'service_provider.dart';

/// Routes calculated by Valhalla (PRD 4.6, 5.2), on the public instance run
/// by FOSSGIS.
///
/// Its rules (PRD 5.6): at most one request per second, one connection, the
/// app named in X-Client-Id. Requests go one at a time, a little more than a
/// second apart, and the last answers are kept in memory: the same leg is
/// not asked twice.
///
/// The "avoid" options become use_highways, use_tolls and use_ferry at 0;
/// "Curvy", by motorbike only, the use_curvature of Valhalla 3.9.2 (F1.5).
class ValhallaRouting implements RoutingProvider {
  /// Creates the routing on the instance at [baseUrl].
  ValhallaRouting({required this._transport, Uri? baseUrl, Throttle? throttle})
    : baseUrl = baseUrl ?? defaultBaseUrl,
      _throttle = throttle ?? Throttle(minimumInterval);

  /// The public instance run by FOSSGIS.
  static final Uri defaultBaseUrl = Uri.parse(
    'https://valhalla1.openstreetmap.de/',
  );

  /// Shortest time between the start of two requests: a margin on "1 call
  /// per user per second".
  static const Duration minimumInterval = Duration(milliseconds: 1100);

  /// The app as the public instance asks to name it: its repository, never
  /// the user.
  static final String clientId = repositoryUrl.replaceFirst(
    RegExp('^https?://'),
    '',
  );

  /// Answers kept in memory.
  static const int memorySize = 20;

  final HttpTransport _transport;
  final Throttle _throttle;
  // The last answers, oldest first, by request.
  final _recent = <String, RouteCalculation>{};
  // The requests under way: the day and the screen that edits a route may
  // ask for the same leg at the same time.
  final _asking = <String, Future<RouteCalculation>>{};

  @override
  final Uri baseUrl;

  @override
  String get id => 'valhalla-fossgis';

  @override
  ServiceCategory get category => ServiceCategory.routing;

  @override
  Future<RouteCalculation> route({
    required Coordinates from,
    required Coordinates to,
    required LegMode mode,
    RouteProfile profile = const RouteProfile(),
    List<Coordinates> waypoints = const [],
  }) async {
    final costing = switch (mode) {
      LegMode.walk => 'pedestrian',
      LegMode.car => 'auto',
      LegMode.motorbike => 'motorcycle',
      LegMode.bike => 'bicycle',
      _ => throw ArgumentError.value(mode, 'mode', 'Not a means on roads'),
    };
    // Only what applies to the means: a car never gets "Curvy".
    final applied = profile.appliedTo(mode);
    final options = {
      if (applied.avoidHighways) 'use_highways': 0,
      if (applied.avoidTolls) 'use_tolls': 0,
      if (applied.avoidFerries) 'use_ferry': 0,
    };
    // A "via" point is passed through, turning round if need be, and adds
    // no leg to the answer; a "through" one forbids turning round, and a
    // point on a dead end, or on the other carriageway, would give no route.
    final locations = [
      _location(from, 'break'),
      for (final point in waypoints) _location(point, 'via'),
      _location(to, 'break'),
    ];
    final fastest = await _ask(locations, costing, options);
    if (applied.preference != RoutePreference.curvy) return fastest;

    // The fastest route first, to say what the bends cost. An instance
    // without use_curvature gives the same route again: like a failed
    // request, the fastest one is kept, and the leg says so.
    final RouteCalculation curvy;
    try {
      curvy = await _ask(locations, costing, {...options, 'use_curvature': 1});
    } on Exception {
      return fastest;
    }
    if (curvy.geometry == fastest.geometry) return fastest;
    return RouteCalculation(
      geometry: curvy.geometry,
      durationMin: curvy.durationMin,
      distanceM: curvy.distanceM,
      highwayM: curvy.highwayM,
      tollM: curvy.tollM,
      ferryM: curvy.ferryM,
      unpavedM: curvy.unpavedM,
      fastestMin: fastest.durationMin,
    );
  }

  /// One request to Valhalla, or its answer kept in memory.
  Future<RouteCalculation> _ask(
    List<Map<String, Object?>> locations,
    String costing,
    Map<String, Object> options,
  ) async {
    final request = jsonEncode({
      'locations': locations,
      'costing': costing,
      if (options.isNotEmpty) 'costing_options': {costing: options},
      'directions_type': 'maneuvers',
      'units': 'kilometers',
    });
    final known = _recent.remove(request);
    if (known != null) return _recent[request] = known;
    return _asking[request] ??= _send(request).whenComplete(() {
      unawaited(_asking.remove(request));
    });
  }

  /// Sends [request] when its turn comes, and keeps its answer.
  Future<RouteCalculation> _send(String request) async {
    final uri = baseUrl
        .resolve('route')
        .replace(queryParameters: {'json': request});
    final response = await _throttle.run(
      () => _transport.get(uri, headers: {'X-Client-Id': clientId}),
    );
    // Valhalla says why it found no route with HTTP 400 (PRD 7.7).
    if (response.status == 400) throw _failureOf(response.body);
    final route = parse(response.json());
    _recent[request] = route;
    if (_recent.length > memorySize) _recent.remove(_recent.keys.first);
    return route;
  }

  /// Reads the route of an answer of Valhalla: one leg, with its way, its
  /// duration and its length. The answer comes from outside: anything else
  /// is a bad answer.
  static RouteCalculation parse(Object? json) {
    if (json case {
      'trip':
          {
            'legs': [
              {
                    'shape': final String shape,
                    'summary': {
                      'time': final num seconds,
                      'length': final num km,
                    },
                  } &&
                  final Map<String, Object?> leg,
            ],
          } &&
          final Map<String, Object?> trip,
    }) {
      if (trip['units'] case final Object units when units != 'kilometers') {
        _bad('units $units');
      }
      // A route longer than a month or than the Earth is no route.
      if (!_plausible(seconds, 30 * 24 * 3600) || !_plausible(km, 40075)) {
        _bad('summary');
      }
      try {
        if (decodePolyline6(shape).length < 2) _bad('shape');
      } on FormatException {
        _bad('shape');
      }
      final flagged = {'highway': 0.0, 'toll': 0.0, 'ferry': 0.0, 'rough': 0.0};
      if (leg['maneuvers'] case final List<Object?> maneuvers) {
        for (final maneuver in maneuvers) {
          if (maneuver case {'length': final num length}
              when _plausible(length, 40075)) {
            for (final flag in flagged.keys) {
              if (maneuver[flag] == true) {
                flagged[flag] = flagged[flag]! + length;
              }
            }
          }
        }
      }
      int metres(num km) => (km * 1000).round();
      return RouteCalculation(
        geometry: shape,
        durationMin: (seconds / 60).round(),
        distanceM: metres(km),
        highwayM: metres(flagged['highway']!),
        tollM: metres(flagged['toll']!),
        ferryM: metres(flagged['ferry']!),
        unpavedM: metres(flagged['rough']!),
      );
    }
    _bad('not a route with one leg');
  }

  /// The failure an answer with HTTP 400 stands for: the codes are those of
  /// Valhalla 3.9 (src/exceptions.cc), checked on 17/12/2026.
  static Exception _failureOf(String body) {
    final code = switch (_decoded(body)) {
      {'error_code': final int code} => code,
      _ => null,
    };
    final kind = switch (code) {
      // The leg is longer than the limit of the instance for the means.
      154 => RouteFailureKind.tooLong,
      // The stops are in areas the roads do not connect.
      170 => RouteFailureKind.unconnected,
      // No road for the means near one of the stops.
      171 => RouteFailureKind.noRoadNearby,
      // No way found between the stops.
      442 => RouteFailureKind.noRoute,
      _ => null,
    };
    return kind == null
        ? ServiceFailure(ServiceFailureKind.badResponse, 'Valhalla $code')
        : RouteFailure(kind, 'Valhalla $code');
  }

  static Object? _decoded(String body) {
    try {
      return jsonDecode(body);
    } on FormatException {
      return null;
    }
  }

  static Map<String, Object?> _location(Coordinates at, String type) => {
    // About a metre: enough to start on the right road (PRD 13.1).
    'lat': (at.lat * 1e5).round() / 1e5,
    'lon': (at.lon * 1e5).round() / 1e5,
    'type': type,
  };

  static bool _plausible(num value, num limit) =>
      value.isFinite && value >= 0 && value <= limit;

  static Never _bad(String detail) =>
      throw ServiceFailure(ServiceFailureKind.badResponse, detail);
}
