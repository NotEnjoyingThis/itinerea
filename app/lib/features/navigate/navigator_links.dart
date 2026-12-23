// SPDX-License-Identifier: GPL-3.0-or-later

// Pure rules of F1.12: which navigation apps open what, their links, and how
// a leg or a whole day is divided into parts an app accepts. What each app
// does with its link was tried on 23/12/2026: see PRD 5.6.

import 'dart:math' show max;

import 'package:flutter/foundation.dart' show TargetPlatform;

import '../../core/models/place.dart';
import '../../core/models/stop.dart';
import '../../core/models/trip.dart';
import '../day/day_schedule.dart';
import '../day/leg_repository.dart';
import '../day/stop_repository.dart';
import '../trips/trip_plan.dart';

/// The means of transport for which one navigation app is remembered.
enum TravelKind {
  /// By car, motorbike or taxi.
  road,

  /// On foot.
  walk,

  /// By bicycle.
  bike,

  /// By public transport.
  transit,

  /// Another means, or one to be chosen.
  unknown;

  /// The kind of [mode], null for a means not known. No navigation app
  /// flies: towards the stop after a flight the means is not known.
  static TravelKind of(LegMode? mode) => switch (mode) {
    LegMode.car || LegMode.motorbike || LegMode.taxi => road,
    LegMode.walk => walk,
    LegMode.bike => bike,
    LegMode.bus ||
    LegMode.train ||
    LegMode.metro ||
    LegMode.tram ||
    LegMode.ferry => transit,
    LegMode.plane || LegMode.other || null => unknown,
  };
}

/// A navigation app, in alphabetical order: none comes first for any other
/// reason, and none is recommended.
enum NavigatorApp {
  /// Apple Maps: its web site on Windows and Linux.
  appleMaps,

  /// Google Maps.
  googleMaps,

  /// The web site of OpenStreetMap.
  openStreetMap,

  /// Waze.
  waze,

  /// Any app that opens a `geo:` link, such as OsmAnd or Organic Maps:
  /// Android shows the ones installed.
  other;

  /// The apps to choose from on [platform].
  static List<NavigatorApp> on(TargetPlatform platform) => [
    for (final app in values)
      if (app != (platform == TargetPlatform.android ? appleMaps : other)) app,
  ];

  /// Whether its links open a route for [kind]. An app that ignores the
  /// means and shows the way by car does not.
  bool supports(TravelKind kind) => switch (this) {
    googleMaps || other => true,
    appleMaps || openStreetMap => kind != TravelKind.transit,
    waze => kind == TravelKind.road || kind == TravelKind.unknown,
  };

  /// True if it gets only the destination, never where the route starts.
  bool get destinationOnly => this == waze || this == other;

  /// True if it shows the way by car also by motorbike or when the means is
  /// not known. Of an app chosen on Android nothing is known, Google Maps
  /// chooses a means itself, and Waze has the vehicle in its settings.
  bool carRouteFor({required TravelKind kind, required bool motorbike}) =>
      switch (this) {
        appleMaps || openStreetMap => motorbike || kind == TravelKind.unknown,
        googleMaps => motorbike,
        waze => kind == TravelKind.unknown,
        other => false,
      };

  /// How many stops it accepts between the start and the end of a route.
  int maxBetween(TravelKind kind) => switch (this) {
    // On foot and by bicycle its web site fails with one already.
    appleMaps when kind == TravelKind.road || kind == TravelKind.unknown => 9,
    // With public transport it calculates nothing between three points.
    googleMaps when kind != TravelKind.transit => 9,
    _ => 0,
  };
}

/// The link that navigates from where the user is to [to]: the start is
/// never in it.
Uri navigateLink(NavigatorApp app, TravelKind kind, Coordinates to) =>
    switch (app) {
      NavigatorApp.appleMaps => _apple(kind, ['destination=${_at(to)}']),
      NavigatorApp.googleMaps => _google(kind, [
        'destination=${_encodedAt(to)}',
      ], navigate: true),
      NavigatorApp.openStreetMap => _openStreetMap(
        kind,
        'to=${_at(to)}',
        // With no start the site leaves the map where it was, and on a phone
        // the destination is only in its menu.
        map: '16/${_at(to).replaceFirst(',', '/')}',
      ),
      NavigatorApp.waze => Uri(
        scheme: 'https',
        host: 'waze.com',
        path: '/ul',
        query: 'll=${_encodedAt(to)}&navigate=yes',
      ),
      // The position twice: some apps read only the first one, others show
      // a marker only for the second one.
      NavigatorApp.other => Uri(
        scheme: 'geo',
        path: _at(to),
        query: 'q=${_at(to)}',
      ),
    };

/// The link that opens the route through [points], from the first to the
/// last one. An app that takes only the destination gets the last one.
Uri routeLink(NavigatorApp app, TravelKind kind, List<Coordinates> points) {
  final between = points.sublist(1, points.length - 1);
  assert(
    between.length <= app.maxBetween(kind),
    'Divide the route first: routeSteps',
  );
  return switch (app) {
    NavigatorApp.appleMaps => _apple(kind, [
      'source=${_at(points.first)}',
      for (final point in between) 'waypoint=${_at(point)}',
      'destination=${_at(points.last)}',
    ]),
    NavigatorApp.googleMaps => _google(kind, [
      'origin=${_encodedAt(points.first)}',
      if (between.isNotEmpty)
        'waypoints=${between.map(_encodedAt).join('%7C')}',
      'destination=${_encodedAt(points.last)}',
    ]),
    NavigatorApp.openStreetMap => _openStreetMap(
      kind,
      'route=${_at(points.first)};${_at(points.last)}',
    ),
    NavigatorApp.waze ||
    NavigatorApp.other => navigateLink(app, kind, points.last),
  };
}

Uri _apple(TravelKind kind, List<String> points) => Uri(
  scheme: 'https',
  host: 'maps.apple.com',
  path: '/directions',
  query: [
    ...points,
    switch (kind) {
      TravelKind.walk => 'mode=walking',
      TravelKind.bike => 'mode=cycling',
      // Said also when the means is not known: the sheet promises a car.
      _ => 'mode=driving',
    },
  ].join('&'),
);

Uri _google(TravelKind kind, List<String> points, {bool navigate = false}) =>
    Uri(
      scheme: 'https',
      host: 'www.google.com',
      path: '/maps/dir/',
      query: [
        'api=1',
        ...points,
        ...switch (kind) {
          // Its means for motorbikes does not work in Italy: by car.
          TravelKind.road => const ['travelmode=driving'],
          TravelKind.walk => const ['travelmode=walking'],
          TravelKind.bike => const ['travelmode=bicycling'],
          TravelKind.transit => const ['travelmode=transit'],
          TravelKind.unknown => const <String>[],
        },
        // Starts the guidance instead of showing the route.
        if (navigate) 'dir_action=navigate',
      ].join('&'),
    );

Uri _openStreetMap(TravelKind kind, String points, {String? map}) => Uri(
  scheme: 'https',
  host: 'www.openstreetmap.org',
  path: '/directions',
  query: [
    switch (kind) {
      TravelKind.walk => 'engine=fossgis_valhalla_foot',
      TravelKind.bike => 'engine=fossgis_valhalla_bicycle',
      _ => 'engine=fossgis_valhalla_car',
    },
    points,
  ].join('&'),
  fragment: map == null ? null : 'map=$map',
);

/// A position for a link: 5 decimals, about a metre (PRD 13.1), and nothing
/// else. No name of a stop or of a trip ever goes in a link.
String _at(Coordinates at) => '${_degrees(at.lat)},${_degrees(at.lon)}';

String _encodedAt(Coordinates at) => _at(at).replaceFirst(',', '%2C');

// Rounded first, or a value just below zero would be written "-0.00000".
String _degrees(double value) =>
    ((value * 1e5).round() / 1e5).toStringAsFixed(5);

/// A point of a route to open: a stop, or a waypoint of a route edited by
/// hand (F1.5), which has no name.
class RoutePoint {
  /// Creates the point of the stop called [name].
  const RoutePoint.stop(String this.name, this.at) : waypoint = null;

  /// Creates the point of waypoint number [waypoint] of a leg, from 1.
  const RoutePoint.waypoint(int this.waypoint, this.at) : name = null;

  /// Name of the stop; null for a waypoint.
  final String? name;

  /// Number of the waypoint in its leg; null for a stop.
  final int? waypoint;

  /// Where it is.
  final Coordinates at;
}

/// A piece of what is to open, whatever the app: a way or a flight.
sealed class RouteSection {
  const RouteSection();
}

/// A flight, which no navigation app opens.
class FlightSection extends RouteSection {
  /// Creates a flight.
  const FlightSection();
}

/// The way from one stop to the next one that can be opened.
class WaySection extends RouteSection {
  /// Creates the way from [from] to [to].
  const WaySection({
    required this.from,
    required this.to,
    required this.mode,
    this.waypoints = const [],
    this.alone = false,
  });

  /// Where it starts.
  final RoutePoint from;

  /// Where it ends.
  final RoutePoint to;

  /// The means; null when it is not known.
  final LegMode? mode;

  /// The waypoints of the route edited by hand, while it fits the leg.
  final List<Coordinates> waypoints;

  /// True if it is never joined to the ways before and after it.
  final bool alone;

  /// Kind of the means.
  TravelKind get kind => TravelKind.of(mode);
}

/// What an app shows of a route: a part to open or a flight.
sealed class RouteStep {
  const RouteStep();
}

/// A flight between two parts.
class FlightStep extends RouteStep {
  /// Creates a flight.
  const FlightStep();
}

/// A part of a route, that one link opens.
class RoutePart extends RouteStep {
  /// Creates the part through [points].
  const RoutePart({
    required this.points,
    required this.modes,
    this.lostWaypoints = 0,
  });

  /// The points, from the start to the end.
  final List<RoutePoint> points;

  /// The means it is travelled by, all of one kind; null for one not known.
  final Set<LegMode?> modes;

  /// Waypoints left out because the app accepts none.
  final int lostWaypoints;

  /// Kind of its means.
  TravelKind get kind => TravelKind.of(modes.first);

  /// Number of points between the start and the end.
  int get between => points.length - 2;

  /// The link that opens it in [app].
  Uri link(NavigatorApp app) =>
      routeLink(app, kind, [for (final point in points) point.at]);
}

/// The way of a single leg (S05); null for a leg without both positions or a
/// flight.
WaySection? legToOpen(DayLeg leg, LegMode? mode) {
  final from = _pointOf(leg.from);
  final to = _pointOf(leg.to);
  if (from == null || to == null || mode == LegMode.plane) return null;
  return _wayOf(leg, mode, from: from, to: to);
}

WaySection _wayOf(
  DayLeg leg,
  LegMode? mode, {
  required RoutePoint from,
  required RoutePoint to,
}) {
  final route = leg.route;
  final edited =
      route != null &&
      route.editedByUser &&
      switch (leg.routeFit(mode)) {
        RouteFit.fits || RouteFit.otherPreferences => true,
        RouteFit.none || RouteFit.stale => false,
      };
  return WaySection(
    from: from,
    to: to,
    mode: mode,
    waypoints: edited ? route.waypoints : const [],
  );
}

RoutePoint? _pointOf(DayStop stop) => switch (stop.place?.coordinates) {
  final at? => RoutePoint.stop(stop.name, at),
  null => null,
};

/// Why a day cannot be opened.
enum DayProblem {
  /// Fewer than two stops can be used.
  fewStops,

  /// Every way between the stops is a flight.
  onlyFlights,
}

/// What of a day is to open (F1.12).
class DayToOpen {
  /// Creates what is to open.
  const DayToOpen({
    required this.sections,
    this.withoutPosition = 0,
    this.visited = 0,
    this.problem,
  });

  /// The ways and the flights between the stops used, in order.
  final List<RouteSection> sections;

  /// Stops left out because they have no position.
  final int withoutPosition;

  /// Stops of today left out because already visited.
  final int visited;

  /// Why nothing can be opened; null if something can.
  final DayProblem? problem;
}

/// What to open of the day with this [schedule]; [isToday] if it is today.
///
/// Skipped stops and stops without a position are left out, and today also
/// the visited ones while others are still to be visited. Over stops left
/// out one goes by their means if it is the same all the way; otherwise the
/// means is not known, and that way stays a part of its own. A flight divides
/// the day, whatever is around it.
DayToOpen dayToOpen(List<ScheduledStop> schedule, {required bool isToday}) {
  final stops = [for (final scheduled in schedule) scheduled.stop];
  final onlyToVisit =
      isToday && stops.any((stop) => stop.status == StopStatus.planned);
  final sections = <RouteSection>[];
  var used = 0;
  var withoutPosition = 0;
  var visited = 0;
  // Index of the last stop used.
  int? last;
  for (final (index, stop) in stops.indexed) {
    if (stop.status == StopStatus.skipped) continue;
    if (onlyToVisit && stop.status == StopStatus.visited) {
      visited++;
      continue;
    }
    final to = _pointOf(stop);
    if (to == null) {
      withoutPosition++;
      continue;
    }
    used++;
    if (last != null) {
      final legs = [
        for (final scheduled in schedule.sublist(last + 1, index + 1))
          scheduled.legBefore!,
      ];
      final modes = {for (final leg in legs) leg.mode};
      // From the stops, not from the leg: a stop that just got its position
      // comes before its leg is read again.
      final from = _pointOf(stops[last])!;
      sections.add(
        modes.contains(LegMode.plane)
            ? const FlightSection()
            : legs.length == 1
            ? _wayOf(legs.single.leg, legs.single.mode, from: from, to: to)
            : WaySection(
                from: from,
                to: to,
                mode: modes.length > 1 || _tooFarToSuppose(legs, from, to)
                    ? null
                    : modes.single,
                alone: modes.length > 1,
              ),
      );
    }
    last = index;
  }
  return DayToOpen(
    sections: sections,
    withoutPosition: withoutPosition,
    visited: visited,
    problem: used < 2
        ? DayProblem.fewStops
        : sections.every((section) => section is FlightSection)
        ? DayProblem.onlyFlights
        : null,
  );
}

/// True if [legs] are walked only because a stop between [from] and [to] has
/// no position and nobody chose the means, and it is too far to walk: as for
/// a leg between the two, the means is to be chosen (F1.4).
bool _tooFarToSuppose(
  List<ScheduledLeg> legs,
  RoutePoint from,
  RoutePoint to,
) =>
    from.at.distanceTo(to.at) > DayLeg.walkLimitM &&
    legs.any(
      (scheduled) =>
          scheduled.mode == LegMode.walk &&
          scheduled.leg.chosenMode == null &&
          (scheduled.leg.from.place?.coordinates == null ||
              scheduled.leg.to.place?.coordinates == null),
    );

/// [sections] as [app] opens them: in as few parts as it accepts.
///
/// A new part starts when the kind of means changes, after every way by
/// public transport, and when the app accepts no more points. It starts at a
/// stop; only a way with too many waypoints for the app is divided at one of
/// them. An app that accepts no points between two stops loses the waypoints.
List<RouteStep> routeSteps(NavigatorApp app, List<RouteSection> sections) {
  final steps = <RouteStep>[];
  var points = <RoutePoint>[];
  var modes = <LegMode?>{};
  var lost = 0;
  // True if nothing can be joined to the part being made.
  var closed = true;

  void close() {
    if (points.isNotEmpty) {
      steps.add(RoutePart(points: points, modes: modes, lostWaypoints: lost));
    }
    points = [];
    modes = {};
    lost = 0;
    closed = true;
  }

  for (final section in sections) {
    switch (section) {
      case FlightSection():
        close();
        steps.add(const FlightStep());
      case WaySection(:final from, :final to, :final mode, :final kind):
        final max = app.maxBetween(kind);
        final waypoints = max == 0 ? const <Coordinates>[] : section.waypoints;
        // Joined, the stop between the two ways counts too.
        if (closed ||
            section.alone ||
            TravelKind.of(modes.first) != kind ||
            points.length - 1 + waypoints.length > max) {
          close();
          points.add(from);
        }
        closed = section.alone || kind == TravelKind.transit;
        modes.add(mode);
        lost += section.waypoints.length - waypoints.length;
        for (final (index, at) in waypoints.indexed) {
          final waypoint = RoutePoint.waypoint(index + 1, at);
          points.add(waypoint);
          // The start, as many points as it accepts, and this one: full.
          if (points.length == max + 2) {
            close();
            points.add(waypoint);
            modes.add(mode);
            closed = false;
          }
        }
        points.add(to);
    }
  }
  close();
  return steps;
}

/// How one goes to the stop at [index] of [schedule], for "Navigate": the
/// means of its leg. Over the skipped stops before it, their means if it is
/// the same all the way. To the first stop, skipped or not, the vehicle of a
/// roadtrip in [segment]. Null: not known.
LegMode? modeTo(List<ScheduledStop> schedule, int index, SegmentInfo? segment) {
  final toFirst = segment?.type != SegmentType.roadtrip
      ? null
      : segment?.vehicleKind == VehicleKind.motorbike
      ? LegMode.motorbike
      : LegMode.car;
  // The stop one comes from: the last one before it that is not skipped.
  var start = index - 1;
  while (start >= 0 && schedule[start].stop.status == StopStatus.skipped) {
    start--;
  }
  final legs = [
    for (var i = max(start, 0) + 1; i <= index; i++) schedule[i].legBefore!,
  ];
  final modes = {if (start < 0) toFirst, for (final leg in legs) leg.mode};
  // How far it is, from the last stop before it with a position.
  var placed = start;
  while (placed >= 0 && _pointOf(schedule[placed].stop) == null) {
    placed--;
  }
  final from = placed < 0 ? null : _pointOf(schedule[placed].stop);
  final to = _pointOf(schedule[index].stop);
  return modes.length > 1 ||
          (from != null && to != null && _tooFarToSuppose(legs, from, to))
      ? null
      : modes.single;
}
