// SPDX-License-Identifier: GPL-3.0-or-later

import 'dart:async';

import 'package:itinerea/core/models/place.dart';
import 'package:itinerea/core/models/route.dart';
import 'package:itinerea/core/models/stop.dart';
import 'package:itinerea/core/providers/providers.dart';
import 'package:itinerea/core/providers/service_provider.dart';

import 'valhalla_samples.dart';

/// A routing service that never reaches the network: it answers when the
/// test completes its requests, and remembers them.
class FakeRouting implements RoutingProvider {
  /// Every request, in order, with the answer still to give.
  final List<
    ({
      Coordinates from,
      Coordinates to,
      LegMode mode,
      RouteProfile profile,
      List<Coordinates> waypoints,
      Completer<RouteCalculation> answer,
    })
  >
  calls = [];

  @override
  String get id => 'valhalla-fossgis';

  @override
  ServiceCategory get category => ServiceCategory.routing;

  @override
  Uri get baseUrl => Uri.parse('https://valhalla.test/');

  @override
  Future<RouteCalculation> route({
    required Coordinates from,
    required Coordinates to,
    required LegMode mode,
    RouteProfile profile = const RouteProfile(),
    List<Coordinates> waypoints = const [],
  }) {
    final answer = Completer<RouteCalculation>();
    calls.add((
      from: from,
      to: to,
      mode: mode,
      profile: profile,
      waypoints: waypoints,
      answer: answer,
    ));
    return answer.future;
  }

  /// Answers the last request, or the one of index [call], with a route of
  /// [minutes] and [metres], of which [unpaved] metres on unpaved roads and
  /// [highway] on motorways; [fastest] is the duration of the fastest route,
  /// for a curvy one.
  void answer(
    int minutes, {
    int? call,
    int? metres,
    int unpaved = 0,
    int highway = 0,
    int? fastest,
    String geometry = florenceSienaLine,
  }) => calls[call ?? calls.length - 1].answer.complete(
    RouteCalculation(
      geometry: geometry,
      durationMin: minutes,
      distanceM: metres ?? minutes * 80,
      unpavedM: unpaved,
      highwayM: highway,
      fastestMin: fastest,
    ),
  );

  /// Answers the last request with [error].
  void fail(Object error) => calls.last.answer.completeError(error);
}
