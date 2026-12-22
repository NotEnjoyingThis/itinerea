// SPDX-License-Identifier: GPL-3.0-or-later

import 'dart:ui' show Offset;

import '../../core/models/ids.dart';
import '../../core/models/place.dart';
import '../../core/models/route.dart';
import '../day/leg_repository.dart';
import '../day/stop_repository.dart';
import '../trips/trip_plan.dart';

/// A stop on the map (F1.7).
class MapStop {
  /// Creates the stop [stop], number [number] of day [dayIndex].
  const MapStop({
    required this.stop,
    required this.dayId,
    required this.dayIndex,
    required this.number,
    required this.point,
    required this.openDay,
  });

  /// The stop, as the day shows it.
  final DayStop stop;

  /// Day of the stop.
  final EntityId dayId;

  /// Number of the day of the stop, from 1.
  final int dayIndex;

  /// Place of the stop in the list of its day, from 1: its number on the map.
  final int number;

  /// Where the stop is.
  final Coordinates point;

  /// True for the stops of the day open in the list.
  final bool openDay;
}

/// A line between two stops on the map (F1.7).
class MapLine {
  /// Creates the line of the leg from [from] to [to].
  const MapLine({
    required this.from,
    required this.to,
    required this.points,
    required this.route,
    required this.openDay,
    this.alternatives = const [],
  });

  /// Position the leg starts from.
  final EntityId from;

  /// Position the leg ends at.
  final EntityId to;

  /// The points of the line.
  final List<Coordinates> points;

  /// True for a route along the roads, saved for the leg. False for a
  /// straight line between the stops: public transport, a route still to be
  /// calculated or one for other places or another means. The map draws it
  /// dashed, so that it does not look like a road (T4).
  final bool route;

  /// True for the legs of the day open in the list.
  final bool openDay;

  /// The routes saved for the other plans of the leg (F1.6): the map of the
  /// day shows them while the leg is open.
  final List<Route> alternatives;
}

/// What the map shows of one day (F1.7): it calculates nothing, it shows the
/// routes saved (decision of 05/12/2026).
class DayOnMap {
  const DayOnMap._(this.stops, this.lines, this.unplaced);

  /// The stops and the legs of day [dayIndex] (its [stops] and [legs] in
  /// order, in [segment]); [open] for the day open in the list.
  factory DayOnMap.of({
    required EntityId dayId,
    required int dayIndex,
    required List<DayStop> stops,
    required List<DayLeg> legs,
    required SegmentInfo segment,
    required bool open,
  }) {
    final onMap = [
      for (final (index, stop) in stops.indexed)
        if (stop.place?.coordinates case final point?)
          MapStop(
            stop: stop,
            dayId: dayId,
            dayIndex: dayIndex,
            number: index + 1,
            point: point,
            openDay: open,
          ),
    ];
    final lines = <MapLine>[];
    for (final leg in legs) {
      final mode = leg.modeIn(segment);
      final route = leg.route;
      final points = switch (leg.routeFit(mode)) {
        RouteFit.fits || RouteFit.otherPreferences => route!.points,
        RouteFit.none || RouteFit.stale => const <Coordinates>[],
      };
      final a = leg.from.place?.coordinates;
      final b = leg.to.place?.coordinates;
      if (points.length < 2 && (a == null || b == null)) continue;
      lines.add(
        MapLine(
          from: leg.from.slotId,
          to: leg.to.slotId,
          points: points.length >= 2 ? points : [a!, b!],
          route: points.length >= 2,
          openDay: open,
          alternatives: leg.alternativeRoutes(segment),
        ),
      );
    }
    return DayOnMap._(onMap, lines, stops.length - onMap.length);
  }

  /// The stops with a position, in the order of the day.
  final List<MapStop> stops;

  /// The lines of the legs, in the order of the day.
  final List<MapLine> lines;

  /// How many stops of the day have no position: they are not on the map.
  final int unplaced;
}

/// What the map frames: the stop or the leg open in the list, this one with
/// its [MapLine.alternatives] if they show, otherwise the [open] day (every
/// day in [days] for the map of the [trip]), otherwise every day in [days].
/// Empty when nothing has a position.
List<Coordinates> pointsToFrame(
  List<DayOnMap> days, {
  required DayOnMap open,
  bool trip = false,
  EntityId? stop,
  (EntityId, EntityId)? leg,
}) {
  if (stop != null) {
    final selected = open.stops.where((onMap) => onMap.stop.slotId == stop);
    if (selected.isNotEmpty) return [selected.first.point];
  }
  if (leg != null) {
    final selected = open.lines.where((line) => (line.from, line.to) == leg);
    if (selected.isNotEmpty) {
      return [
        ...selected.first.points,
        if (!trip)
          for (final other in selected.first.alternatives) ...other.points,
      ];
    }
  }
  List<Coordinates> pointsOf(Iterable<DayOnMap> shown) => [
    for (final day in shown) ...[
      for (final onMap in day.stops) onMap.point,
      for (final line in day.lines) ...line.points,
    ],
  ];
  if (!trip) {
    final ofDay = pointsOf([open]);
    if (ofDay.isNotEmpty) return ofDay;
  }
  return pointsOf(days);
}

/// Stops shown as one marker, because their touch areas overlap on screen
/// (F1.7): tapping the marker asks which one.
class MarkerGroup {
  MarkerGroup._(this.at, this.stops);

  /// Position on screen of the first stop.
  final Offset at;

  /// The stops: those of the open day first, in order, then the others by
  /// day.
  final List<MapStop> stops;

  /// True when the group has a stop of the day open in the list.
  bool get openDay => stops.first.openDay;

  /// The numbers to show: up to three of the open day, and how many stops
  /// more ("2, 3, 5 +2"). Without stops of the open day: no numbers, and
  /// how many stops.
  ({List<int> numbers, int more}) get badge {
    final numbers = [
      for (final onMap in stops)
        if (onMap.openDay) onMap.number,
    ].take(3).toList();
    return (numbers: numbers, more: stops.length - numbers.length);
  }
}

/// [stops] as markers: those whose touch areas, squares of [touchSize]
/// around their position on screen given by [toScreen], overlap are shown
/// as one. Stops at the same point are always together; the others part
/// when the map zooms in.
List<MarkerGroup> groupMarkers(
  Iterable<MapStop> stops,
  Offset Function(Coordinates point) toScreen, {
  double touchSize = 48,
}) {
  final ordered = [...stops]
    ..sort(
      (a, b) => a.openDay != b.openDay
          ? (a.openDay ? -1 : 1)
          : a.dayIndex != b.dayIndex
          ? a.dayIndex.compareTo(b.dayIndex)
          : a.number.compareTo(b.number),
    );
  final groups = <MarkerGroup>[];
  for (final stop in ordered) {
    final at = toScreen(stop.point);
    final near = groups.where(
      (group) =>
          (group.at.dx - at.dx).abs() < touchSize &&
          (group.at.dy - at.dy).abs() < touchSize,
    );
    if (near.isEmpty) {
      groups.add(MarkerGroup._(at, [stop]));
    } else {
      near.first.stops.add(stop);
    }
  }
  return groups;
}
