// SPDX-License-Identifier: GPL-3.0-or-later

import 'dart:math' show cos, min, pi, sqrt;

import 'package:flutter/foundation.dart';

import '../../core/models/place.dart';
import '../../core/models/route.dart';

/// Most points a route can be made to pass through (F1.5): by default
/// Valhalla takes 20 places in a request by car, the two stops included.
const int maxWaypoints = 10;

/// One step of the editing of a route (S07): what the user chose, and the
/// route calculated for it once known.
@immutable
class RouteStep {
  /// Creates a step.
  const RouteStep({
    this.waypoints = const [],
    this.profile,
    this.route,
    this.resumed = false,
  });

  /// The points the route passes through, in their order along it.
  final List<Coordinates> waypoints;

  /// Preferences of the leg only; null: those of the trip.
  final RouteProfile? profile;

  /// The route through [waypoints] with [profile]; null until calculated.
  final Route? route;

  /// True for the changes of another time ([RouteEdit.resume]).
  final bool resumed;
}

/// The editing of a route (S07, F1.5). Every change is a step, and "Undo the
/// last change" goes back one step at a time, down to the route the screen
/// opened with. A step keeps its route: going back to it asks nothing.
@immutable
class RouteEdit {
  const RouteEdit._(this._steps);

  /// Starts from [first], the route as the screen opens with it.
  RouteEdit.from(RouteStep first) : _steps = [first];

  final List<RouteStep> _steps;

  /// The step the user sees.
  RouteStep get current => _steps.last;

  /// True if there is a change to undo.
  bool get changed => _steps.length > 1;

  /// True if the user chose something else than at the first step. Not after
  /// changes that lead back to it, or once they are undone.
  bool get differs {
    final (first, last) = (_steps.first, current);
    return last.profile != first.profile ||
        last.waypoints.length != first.waypoints.length ||
        first.waypoints.indexed.any((one) {
          final (index, point) = one;
          final other = last.waypoints[index];
          return other.lat != point.lat || other.lon != point.lon;
        });
  }

  /// True while another point can be added ([maxWaypoints]).
  bool get canAdd => current.waypoints.length < maxWaypoints;

  /// Passes through [point] too, as the waypoint of index [index]
  /// ([waypointIndex]). Nothing changes past [maxWaypoints], nor where a
  /// waypoint already is: a button pressed twice adds one point.
  RouteEdit add(int index, Coordinates point) =>
      canAdd &&
          !current.waypoints.any(
            (other) => other.lat == point.lat && other.lon == point.lon,
          )
      ? _through([...current.waypoints]..insert(index, point))
      : this;

  /// Moves the waypoint of index [index] to [point].
  RouteEdit move(int index, Coordinates point) =>
      _through([...current.waypoints]..[index] = point);

  /// Removes the waypoint of index [index].
  RouteEdit remove(int index) =>
      _through([...current.waypoints]..removeAt(index));

  /// Removes every waypoint: the route is again the one the service
  /// proposes.
  RouteEdit clear() => current.waypoints.isEmpty ? this : _through(const []);

  /// Uses [profile] for the leg only, or with null the preferences of the
  /// trip again.
  RouteEdit withProfile(RouteProfile? profile) => profile == current.profile
      ? this
      : _then(RouteStep(waypoints: current.waypoints, profile: profile));

  /// Takes up again the changes that led to [step] another time, as one: they
  /// are undone together.
  RouteEdit resume(RouteStep step) => _then(
    RouteStep(
      waypoints: step.waypoints,
      profile: step.profile,
      route: step.route,
      resumed: true,
    ),
  );

  /// The same changes, made to [first]: the saved route is now another.
  RouteEdit startingFrom(RouteStep first) =>
      RouteEdit._([first, ..._steps.skip(1)]);

  /// Undoes the last change; nothing at the first step.
  RouteEdit undo() =>
      changed ? RouteEdit._(_steps.sublist(0, _steps.length - 1)) : this;

  /// Keeps [route], calculated for [step]. Nothing changes if [step] was
  /// undone meanwhile.
  RouteEdit withRoute(RouteStep step, Route route) => RouteEdit._([
    for (final other in _steps)
      identical(other, step)
          ? RouteStep(
              waypoints: step.waypoints,
              profile: step.profile,
              route: route,
              resumed: step.resumed,
            )
          : other,
  ]);

  RouteEdit _through(List<Coordinates> waypoints) =>
      _then(RouteStep(waypoints: waypoints, profile: current.profile));

  RouteEdit _then(RouteStep step) => RouteEdit._([..._steps, step]);
}

/// Where a new waypoint at [point] goes among [waypoints], for a route along
/// [line]: in the section of the route nearest to it, between the stops and
/// the waypoints around it.
int waypointIndex(
  List<Coordinates> line,
  List<Coordinates> waypoints,
  Coordinates point,
) {
  final at = _positions(line, [point]).single;
  return _positions(line, waypoints).where((other) => other < at).length;
}

/// The middle of each section of a route along [line], between the stops and
/// [waypoints], measured along the way: one more than the waypoints.
/// Dragging one bends its section.
List<Coordinates> sectionMiddles(
  List<Coordinates> line,
  List<Coordinates> waypoints,
) {
  final ends = [0.0, ..._positions(line, waypoints), line.length - 1.0];
  return [
    for (var i = 0; i + 1 < ends.length; i++)
      _middle([
        _pointAt(line, ends[i]),
        for (var j = ends[i].floor() + 1; j < ends[i + 1]; j++) line[j],
        _pointAt(line, ends[i + 1]),
      ]),
  ];
}

/// The point halfway along [line].
Coordinates _middle(List<Coordinates> line) {
  final lengths = [
    for (var i = 0; i + 1 < line.length; i++) line[i].distanceTo(line[i + 1]),
  ];
  var left = lengths.reduce((a, b) => a + b) / 2;
  var i = 0;
  while (i < lengths.length - 1 && lengths[i] < left) {
    left -= lengths[i++];
  }
  return _pointAt(line, i + (lengths[i] == 0 ? 0 : left / lengths[i]));
}

/// The point of [line] at [position]: a segment, and how far along it.
Coordinates _pointAt(List<Coordinates> line, double position) {
  final i = min(position.floor(), line.length - 2);
  final (a, b, part) = (line[i], line[i + 1], position - i);
  return Coordinates(
    lat: a.lat + (b.lat - a.lat) * part,
    lon: a.lon + (b.lon - a.lon) * part,
  );
}

/// A place on a line for a waypoint, after the one of the waypoint before.
class _Place {
  const _Place(this.position, this.total, [this.before]);

  /// The segment of the line, and how far along it ([_pointAt]).
  final double position;

  /// Distance from the line of this waypoint and of those before.
  final double total;

  final _Place? before;
}

/// The position on [line] of each of [waypoints], in their order: of all the
/// places that keep it, those with the least distance in all. The nearest
/// place of each waypoint alone could break the order: a route that goes to
/// a point and comes back passes twice along the same road.
List<double> _positions(List<Coordinates> line, List<Coordinates> waypoints) {
  // The best place on each segment for the last waypoint placed.
  var places = [
    for (var i = 0; i + 1 < line.length; i++) _Place(i.toDouble(), 0),
  ];
  for (final waypoint in waypoints) {
    final next = <_Place>[];
    _Place? earlier;
    for (final (i, same) in places.indexed) {
      _Place after(_Place before, double from) {
        final (part, distance) = _nearest(line[i], line[i + 1], waypoint, from);
        return _Place(i + part, before.total + distance, before);
      }

      // The waypoint before is on this segment too, or on an earlier one.
      var best = after(same, same.position - i);
      if (earlier != null) {
        final other = after(earlier, 0);
        if (other.total < best.total) best = other;
      }
      next.add(best);
      if (earlier == null || same.total < earlier.total) earlier = same;
    }
    places = next;
  }
  final last = places.reduce((a, b) => b.total < a.total ? b : a);
  final positions = <double>[];
  for (var place = last; place.before != null; place = place.before!) {
    positions.insert(0, place.position);
  }
  return positions;
}

/// The point of the segment from [a] to [b] nearest to [point], from the
/// part [from] of the segment on: how far along the segment, and its
/// distance on a plane around [point], good to compare and not to measure.
(double, double) _nearest(
  Coordinates a,
  Coordinates b,
  Coordinates point,
  double from,
) {
  final scale = cos(point.lat * pi / 180);
  final (ax, ay) = ((a.lon - point.lon) * scale, a.lat - point.lat);
  final (dx, dy) = ((b.lon - a.lon) * scale, b.lat - a.lat);
  final length = dx * dx + dy * dy;
  final part = length == 0
      ? from
      : (-(ax * dx + ay * dy) / length).clamp(from, 1.0);
  final (x, y) = (ax + part * dx, ay + part * dy);
  return (part, sqrt(x * x + y * y));
}
