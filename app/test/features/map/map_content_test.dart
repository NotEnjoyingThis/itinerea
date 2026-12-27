// SPDX-License-Identifier: GPL-3.0-or-later

import 'dart:math' show cos, pi;

import 'package:flutter_test/flutter_test.dart';
import 'package:itinerea/core/models/ids.dart';
import 'package:itinerea/core/models/place.dart';
import 'package:itinerea/core/models/route.dart';
import 'package:itinerea/core/models/stop.dart';
import 'package:itinerea/core/models/trip.dart';
import 'package:itinerea/core/providers/map_places.dart';
import 'package:itinerea/features/day/leg_repository.dart';
import 'package:itinerea/features/day/stop_repository.dart';
import 'package:itinerea/features/map/map_content.dart';
import 'package:itinerea/features/trips/trip_plan.dart';

const _uffizi = Coordinates(lat: 43.76783, lon: 11.25529);
const _duomo = Coordinates(lat: 43.77311, lon: 11.25598);
const _siena = Coordinates(lat: 43.31822, lon: 11.33064);

/// Florence to Siena, two points that are not the stops.
const _geometry = '_onnrAo~~mT~moZonqC';

/// Another way between two points near Florence.
const _other = '_kh`sAojjiTo~mT~moZ';

const _itinerary = SegmentInfo(
  id: EntityId('segment'),
  type: SegmentType.itinerary,
  startDayIndex: 1,
);

Coordinates _at(double lat, double lon) => Coordinates(lat: lat, lon: lon);

DayStop _stop(String name, [Coordinates? at]) => DayStop(
  slotId: EntityId('slot-$name'),
  stopId: EntityId('stop-$name'),
  orderKey: name,
  name: name,
  kind: StopKind.place,
  durationMin: 60,
  place: at == null ? null : PlaceSnapshot(name: name, coordinates: at),
);

/// The leg from [from] to [to], with a route on foot along [geometry],
/// calculated with [profile], if [routed].
DayLeg _leg(
  DayStop from,
  DayStop to, {
  bool routed = false,
  LegMode? chosen,
  RouteProfile? profile,
  String geometry = _geometry,
  List<DayLeg> alternatives = const [],
}) {
  final leg = DayLeg(from: from, to: to, chosenMode: chosen);
  if (!routed) return leg;
  return DayLeg(
    from: from,
    to: to,
    chosenMode: chosen,
    alternatives: alternatives,
    route: leg.routeOf(
      RouteCalculation(geometry: geometry, durationMin: 12, distanceM: 900),
      mode: LegMode.walk,
      provider: 'valhalla-fossgis',
      now: DateTime.utc(2026, 12, 18, 10),
      profile: profile,
    ),
  );
}

DayOnMap _day(
  int index,
  List<DayStop> stops, {
  List<DayLeg> legs = const [],
  bool open = true,
}) => DayOnMap.of(
  dayId: EntityId('day-$index'),
  dayIndex: index,
  stops: stops,
  legs: legs,
  segment: _itinerary,
  open: open,
);

MapStop _onMap(
  String name,
  Coordinates at, {
  int number = 1,
  int day = 1,
  bool open = true,
}) => MapStop(
  stop: _stop(name, at),
  dayId: EntityId('day-$day'),
  dayIndex: day,
  number: number,
  point: at,
  openDay: open,
);

/// A place [east] and [south] pixels away from the Duomo on a map at zoom
/// 14.
MapPlace _placeAt(
  double east, {
  double south = 0,
  String osmId = 'N1',
  PlaceKind kind = PlaceKind.hotel,
}) {
  const world = 256 * (1 << 14);
  return MapPlace(
    kind: kind,
    osmId: osmId,
    coordinates: Coordinates(
      lat: _duomo.lat - south / (world / 360) * cos(_duomo.lat * pi / 180),
      lon: _duomo.lon + east / (world / 360),
    ),
  );
}

/// The identifiers of the places of each of [groups].
List<List<String?>> _idsOf(List<PlaceGroup> groups) => [
  for (final group in groups) [for (final place in group.places) place.osmId],
];

/// Positions on a screen where a degree is [pixels] wide.
Offset Function(Coordinates) _screen(double pixels) =>
    (point) => Offset(point.lon * pixels, -point.lat * pixels);

List<(double, double)> _latLon(List<Coordinates> points) => [
  for (final point in points) (point.lat, point.lon),
];

/// The badge of [group], as numbers and how many more: "2, 3 +0".
String _badge(MarkerGroup group) {
  final (:numbers, :more) = group.badge;
  return '${numbers.join(', ')} +$more';
}

void main() {
  group('a day', () {
    test('numbers follow the list: a stop without a position leaves its '
        'number, and is counted', () {
      final day = _day(1, [
        _stop('Uffizi', _uffizi),
        _stop('Lunch'),
        _stop('Duomo', _duomo),
      ]);

      expect([for (final stop in day.stops) stop.number], [1, 3]);
      expect(
        [for (final stop in day.stops) stop.stop.name],
        ['Uffizi', 'Duomo'],
      );
      expect(day.unplaced, 1);
    });

    test('a saved route is drawn along the roads', () {
      final uffizi = _stop('Uffizi', _uffizi);
      final duomo = _stop('Duomo', _duomo);
      final day = _day(
        1,
        [uffizi, duomo],
        legs: [_leg(uffizi, duomo, routed: true)],
      );

      final line = day.lines.single;
      expect(line.route, isTrue);
      expect(_latLon(line.points), _latLon(decodePolyline6(_geometry)));
      expect((line.from, line.to), (uffizi.slotId, duomo.slotId));
    });

    test('a saved route that cannot be read is drawn straight', () {
      final uffizi = _stop('Uffizi', _uffizi);
      final duomo = _stop('Duomo', _duomo);
      final day = _day(
        1,
        [uffizi, duomo],
        legs: [_leg(uffizi, duomo, routed: true, geometry: 'damaged')],
      );

      final line = day.lines.single;
      expect(line.route, isFalse);
      expect(_latLon(line.points), _latLon([_uffizi, _duomo]));
    });

    test('a route calculated with other preferences is still drawn', () {
      final uffizi = _stop('Uffizi', _uffizi);
      final duomo = _stop('Duomo', _duomo);
      final leg = _leg(
        uffizi,
        duomo,
        routed: true,
        profile: const RouteProfile(avoidHighways: true),
      );
      expect(leg.routeFit(LegMode.walk), RouteFit.otherPreferences);

      expect(_day(1, [uffizi, duomo], legs: [leg]).lines.single.route, isTrue);
    });

    test('without a route, or with one for another means, the line is '
        'straight', () {
      final uffizi = _stop('Uffizi', _uffizi);
      final duomo = _stop('Duomo', _duomo);
      final siena = _stop('Siena', _siena);
      final day = _day(
        1,
        [uffizi, duomo, siena],
        legs: [
          _leg(uffizi, duomo),
          _leg(duomo, siena, routed: true, chosen: LegMode.train),
        ],
      );

      expect([for (final line in day.lines) line.route], [false, false]);
      expect(_latLon(day.lines.first.points), _latLon([_uffizi, _duomo]));
      expect(_latLon(day.lines.last.points), _latLon([_duomo, _siena]));
    });

    test('the line of a leg carries the routes of its other plans, if they '
        'join the places of now', () {
      final uffizi = _stop('Uffizi', _uffizi);
      final duomo = _stop('Duomo', _duomo);
      final elsewhere = _stop('Duomo', _siena);
      final day = _day(
        1,
        [uffizi, duomo],
        legs: [
          _leg(
            uffizi,
            duomo,
            routed: true,
            alternatives: [
              _leg(uffizi, duomo, routed: true, geometry: _other),
              // Without a route, for another means and for another place.
              _leg(uffizi, duomo),
              _leg(uffizi, duomo, routed: true, chosen: LegMode.car),
              DayLeg(
                from: uffizi,
                to: duomo,
                route: _leg(uffizi, elsewhere, routed: true).route,
              ),
            ],
          ),
        ],
      );

      expect(
        [for (final other in day.lines.single.alternatives) other.geometry],
        [_other],
      );
    });

    test('a leg to a stop without a position has no line', () {
      final uffizi = _stop('Uffizi', _uffizi);
      final lunch = _stop('Lunch');
      final day = _day(1, [uffizi, lunch], legs: [_leg(uffizi, lunch)]);

      expect(day.lines, isEmpty);
    });
  });

  group('framing', () {
    final uffizi = _stop('Uffizi', _uffizi);
    final duomo = _stop('Duomo', _duomo);
    final routed = _day(
      1,
      [uffizi, duomo],
      legs: [_leg(uffizi, duomo, routed: true)],
    );
    final siena = _day(2, [_stop('Siena', _siena)], open: false);

    test('nothing with a position: nothing to frame', () {
      final empty = _day(1, [_stop('Lunch')]);

      expect(pointsToFrame([empty], open: empty), isEmpty);
      expect(pointsToFrame([empty], open: empty, trip: true), isEmpty);
    });

    test('a single stop', () {
      final one = _day(1, [_stop('Uffizi', _uffizi)]);

      expect(_latLon(pointsToFrame([one], open: one)), _latLon([_uffizi]));
    });

    test('the day: its stops and its routes', () {
      expect(
        _latLon(pointsToFrame([routed, siena], open: routed)),
        _latLon([_uffizi, _duomo, ...decodePolyline6(_geometry)]),
      );
    });

    test('the stop or the leg open in the list', () {
      expect(
        _latLon(
          pointsToFrame([routed, siena], open: routed, stop: duomo.slotId),
        ),
        _latLon([_duomo]),
      );
      expect(
        _latLon(
          pointsToFrame(
            [routed, siena],
            open: routed,
            leg: (uffizi.slotId, duomo.slotId),
          ),
        ),
        _latLon(decodePolyline6(_geometry)),
      );
    });

    test('the leg open with the routes of its other plans; the map of the trip '
        'does not show them', () {
      final day = _day(
        1,
        [uffizi, duomo],
        legs: [
          _leg(
            uffizi,
            duomo,
            routed: true,
            alternatives: [_leg(uffizi, duomo, routed: true, geometry: _other)],
          ),
        ],
      );
      final leg = (uffizi.slotId, duomo.slotId);

      expect(
        _latLon(pointsToFrame([day], open: day, leg: leg)),
        _latLon([...decodePolyline6(_geometry), ...decodePolyline6(_other)]),
      );
      expect(
        _latLon(pointsToFrame([day], open: day, leg: leg, trip: true)),
        _latLon(decodePolyline6(_geometry)),
      );
    });

    group('a destination:', () {
      List<Coordinates> framed(double lat, double lon, [int? km]) =>
          destinationToFrame(
            PlaceSnapshot(
              name: 'Somewhere',
              coordinates: Coordinates(lat: lat, lon: lon),
              extentKm: km,
            ),
          );

      test('nothing without a position, its point without an area', () {
        expect(destinationToFrame(const PlaceSnapshot(name: 'Home')), isEmpty);
        expect(_latLon(framed(43.3, 11.3)), _latLon([_at(43.3, 11.3)]));
      });

      test('an area: as far on every side, wider in degrees far from the '
          'equator', () {
        for (final (lat, east) in [(0.0, 1.0), (60.0, 2.0), (-60.0, 2.0)]) {
          final [a, b] = framed(lat, 10, 111);
          expect(a.lat - lat, closeTo(1, 0.01));
          expect(lat - b.lat, closeTo(1, 0.01));
          expect(a.lon - 10, closeTo(east, 0.02));
          expect(10 - b.lon, closeTo(east, 0.02));
        }
      });

      test('at a pole: inside the map, and not wider than it', () {
        for (final lat in [90.0, -90.0, 84.0]) {
          final [a, b] = framed(lat, 0, 500);
          expect(a.lat, inInclusiveRange(-85, 85));
          expect(b.lat, inInclusiveRange(-85, 85));
          expect(a.lon - b.lon, inInclusiveRange(1, 60));
        }
      });

      test('across the 180th meridian it stays whole', () {
        final [a, b] = framed(0, 179, 556);
        expect(a.lon, closeTo(184, 0.1));
        expect(b.lon, closeTo(174, 0.1));
      });
    });

    test('a day without positions frames the other days', () {
      final empty = _day(1, [_stop('Lunch')]);

      expect(
        _latLon(pointsToFrame([empty, siena], open: empty)),
        _latLon([_siena]),
      );
    });

    test('the map of the trip frames every day', () {
      expect(
        _latLon(pointsToFrame([routed, siena], open: routed, trip: true)),
        _latLon([_uffizi, _duomo, ...decodePolyline6(_geometry), _siena]),
      );
    });
  });

  group('markers', () {
    test('stops at the same point are one marker, however close the map', () {
      final stops = [
        _onMap('Uffizi', _uffizi, number: 2),
        _onMap('Vasari Corridor', _uffizi, number: 3),
      ];

      for (final pixels in [10.0, 1e5, 1e9]) {
        final groups = groupMarkers(stops, _screen(pixels));
        expect(groups, hasLength(1), reason: '$pixels');
        expect(_badge(groups.single), '2, 3 +0');
      }
    });

    test('near stops are one marker from far away, and part closer', () {
      final stops = [
        _onMap('Uffizi', _uffizi),
        _onMap('Duomo', _duomo, number: 2),
      ];

      // About 6 km wide on screen: 5 pixels apart.
      expect(groupMarkers(stops, _screen(1000)), hasLength(1));
      // A street on screen: 528 pixels apart.
      final apart = groupMarkers(stops, _screen(1e5));
      expect([for (final group in apart) _badge(group)], ['1 +0', '2 +0']);
    });

    test('markers part when their touch areas of 48 stop overlapping', () {
      Offset pixels(Coordinates point) => Offset(point.lon, point.lat);
      List<MapStop> twoAt(double distance) => [
        _onMap('A', const Coordinates(lat: 0, lon: 0)),
        _onMap('B', Coordinates(lat: 0, lon: distance), number: 2),
      ];

      expect(groupMarkers(twoAt(47.9), pixels), hasLength(1));
      expect(groupMarkers(twoAt(48), pixels), hasLength(2));
      expect(groupMarkers(twoAt(30), pixels, touchSize: 24), hasLength(2));
    });

    test('up to three numbers, then how many more', () {
      final stops = [
        for (final number in [5, 1, 2, 3, 4])
          _onMap('Stop $number', _uffizi, number: number),
      ];

      expect(_badge(groupMarkers(stops, _screen(1e5)).single), '1, 2, 3 +2');
    });

    test('the open day comes first; the other days only count', () {
      final mixed = groupMarkers([
        _onMap('Siena', _uffizi, day: 2, open: false),
        _onMap('Duomo', _uffizi, number: 4),
      ], _screen(1e5)).single;
      expect(mixed.openDay, isTrue);
      expect(mixed.stops.first.stop.name, 'Duomo');
      expect(_badge(mixed), '4 +1');

      final others = groupMarkers([
        _onMap('Pisa', _uffizi, day: 3, open: false),
        _onMap('Lucca', _uffizi, day: 2, number: 2, open: false),
      ], _screen(1e5)).single;
      expect(others.openDay, isFalse);
      expect([for (final stop in others.stops) stop.dayIndex], [2, 3]);
      expect(_badge(others), ' +2');
    });
  });

  group('places of the layers', () {
    test('closer than 56 pixels they are one marker, and part when the map '
        'zooms in', () {
      for (final (east, south) in [(55.0, 0.0), (0.0, 55.0), (-55.0, -55.0)]) {
        final places = [_placeAt(0), _placeAt(east, south: south, osmId: 'N2')];
        expect(groupPlaces(places, zoom: 14), hasLength(1));
        expect(groupPlaces(places, zoom: 15), hasLength(2));
      }
      for (final (east, south) in [(57.0, 0.0), (0.0, 57.0), (-57.0, 10.0)]) {
        final places = [_placeAt(0), _placeAt(east, south: south, osmId: 'N2')];
        expect(groupPlaces(places, zoom: 14), hasLength(2));
      }
    });

    test('the groups do not depend on the order, nor on what else the map '
        'shows', () {
      final row = [
        for (var i = 0; i < 6; i++) _placeAt(i * 40, osmId: 'N${i + 1}'),
      ];
      final groups = _idsOf(groupPlaces(row, zoom: 14));
      expect(groups, [
        ['N1', 'N2'],
        ['N3', 'N4'],
        ['N5', 'N6'],
      ]);
      expect(_idsOf(groupPlaces(row.reversed, zoom: 14)), groups);
      // The map moved: other places come, far away.
      expect(
        _idsOf(groupPlaces([_placeAt(900, osmId: 'N0'), ...row], zoom: 14))
            .skip(1),
        groups,
      );
    });

    test('a place two tiles both have counts once', () {
      expect(
        groupPlaces([_placeAt(0), _placeAt(0)], zoom: 14).single.places,
        hasLength(1),
      );
      // Without an identifier, its position tells it.
      const unknown = MapPlace(kind: PlaceKind.fuel, coordinates: _duomo);
      expect(
        groupPlaces([unknown, unknown], zoom: 14).single.places,
        hasLength(1),
      );
    });

    test('a group has a layer when all its places share it', () {
      PlaceGroup groupOf(List<PlaceKind> kinds) => groupPlaces([
        for (final (index, kind) in kinds.indexed)
          _placeAt(0, osmId: 'N$index', kind: kind),
      ], zoom: 14).single;

      expect(
        groupOf([PlaceKind.hotel, PlaceKind.alpineHut]).layer,
        PoiLayer.hotels,
      );
      expect(groupOf([PlaceKind.hotel, PlaceKind.fuel]).layer, isNull);
    });
  });
}
