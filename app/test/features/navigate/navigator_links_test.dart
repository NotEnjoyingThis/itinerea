// SPDX-License-Identifier: GPL-3.0-or-later

import 'package:flutter/foundation.dart' show TargetPlatform;
import 'package:flutter_test/flutter_test.dart';
import 'package:itinerea/core/models/ids.dart';
import 'package:itinerea/core/models/place.dart';
import 'package:itinerea/core/models/route.dart';
import 'package:itinerea/core/models/stop.dart';
import 'package:itinerea/core/models/trip.dart';
import 'package:itinerea/features/day/day_schedule.dart';
import 'package:itinerea/features/day/leg_repository.dart';
import 'package:itinerea/features/day/stop_repository.dart';
import 'package:itinerea/features/navigate/navigator_links.dart';
import 'package:itinerea/features/trips/trip_plan.dart';

const _from = Coordinates(lat: 43.77647, lon: 11.24790);
const _to = Coordinates(lat: 43.76780, lon: 11.25320);

const _itinerary = SegmentInfo(
  id: EntityId('segment'),
  type: SegmentType.itinerary,
  startDayIndex: 1,
);
const _byMotorbike = SegmentInfo(
  id: EntityId('segment'),
  type: SegmentType.roadtrip,
  startDayIndex: 1,
  vehicleKind: VehicleKind.motorbike,
);
const _byCar = SegmentInfo(
  id: EntityId('segment'),
  type: SegmentType.roadtrip,
  startDayIndex: 1,
  vehicleKind: VehicleKind.car,
);

/// Points one after the other, about 1 km apart.
Coordinates _point(int index) =>
    Coordinates(lat: 43 + index / 100, lon: 11 + index / 100);

/// A stop of a test day: its name, how one gets there from the one before,
/// whether it has a position, its status and the waypoints of its leg.
typedef _Stop = ({
  String name,
  LegMode? by,
  bool placed,
  StopStatus status,
  int waypoints,
});

_Stop _stop(
  String name, {
  LegMode? by = LegMode.car,
  bool placed = true,
  StopStatus status = StopStatus.planned,
  int waypoints = 0,
}) =>
    (name: name, by: by, placed: placed, status: status, waypoints: waypoints);

const _skipped = StopStatus.skipped;
const _visited = StopStatus.visited;

DayStop _dayStop(_Stop stop, int index) => DayStop(
  slotId: EntityId('slot-$index'),
  stopId: EntityId('stop-$index'),
  orderKey: 'a$index',
  name: stop.name,
  kind: StopKind.place,
  durationMin: 60,
  status: stop.status,
  place: stop.placed
      ? PlaceSnapshot(name: stop.name, coordinates: _point(index))
      : null,
);

DayLeg _legBetween(
  DayStop from,
  DayStop to,
  LegMode? mode, {
  int waypoints = 0,
}) {
  final leg = DayLeg(from: from, to: to, chosenMode: mode);
  if (waypoints == 0) return leg;
  return DayLeg(
    from: from,
    to: to,
    chosenMode: mode,
    route: leg.routeOf(
      const RouteCalculation(geometry: '', durationMin: 10, distanceM: 1000),
      mode: mode!,
      provider: 'test',
      now: DateTime.utc(2026, 12, 23),
      waypoints: [for (var i = 1; i <= waypoints; i++) _point(100 + i)],
    ),
  );
}

List<ScheduledStop> _schedule(
  List<_Stop> stops, {
  SegmentInfo segment = _itinerary,
}) {
  final day = [
    for (final (index, stop) in stops.indexed) _dayStop(stop, index),
  ];
  return scheduleDay(
    stops: day,
    date: null,
    segment: segment,
    legs: [
      for (var i = 1; i < day.length; i++)
        _legBetween(
          day[i - 1],
          day[i],
          stops[i].by,
          waypoints: stops[i].waypoints,
        ),
    ],
  );
}

String _name(RoutePoint point) => point.name ?? '#${point.waypoint}';

/// The parts of a day in [app], in short: "A-B-C car", "flight".
List<String> _parts(
  List<_Stop> stops, {
  NavigatorApp app = NavigatorApp.googleMaps,
  bool isToday = false,
}) => [
  for (final step in routeSteps(
    app,
    dayToOpen(_schedule(stops), isToday: isToday).sections,
  ))
    switch (step) {
      FlightStep() => 'flight',
      RoutePart(:final points, :final kind) =>
        '${points.map(_name).join('-')} ${kind.name}',
    },
];

void main() {
  group('the links', () {
    test('"Navigate": only the destination, as each app wants it', () {
      Map<String, String> links(NavigatorApp app) => {
        for (final kind in TravelKind.values)
          if (app.supports(kind))
            kind.name: navigateLink(app, kind, _to).toString(),
      };

      expect(links(NavigatorApp.appleMaps), {
        'road':
            'https://maps.apple.com/directions'
            '?destination=43.76780,11.25320&mode=driving',
        'walk':
            'https://maps.apple.com/directions'
            '?destination=43.76780,11.25320&mode=walking',
        'bike':
            'https://maps.apple.com/directions'
            '?destination=43.76780,11.25320&mode=cycling',
        'unknown':
            'https://maps.apple.com/directions'
            '?destination=43.76780,11.25320&mode=driving',
      });
      expect(links(NavigatorApp.googleMaps), {
        'road':
            'https://www.google.com/maps/dir/?api=1'
            '&destination=43.76780%2C11.25320&travelmode=driving'
            '&dir_action=navigate',
        'walk':
            'https://www.google.com/maps/dir/?api=1'
            '&destination=43.76780%2C11.25320&travelmode=walking'
            '&dir_action=navigate',
        'bike':
            'https://www.google.com/maps/dir/?api=1'
            '&destination=43.76780%2C11.25320&travelmode=bicycling'
            '&dir_action=navigate',
        'transit':
            'https://www.google.com/maps/dir/?api=1'
            '&destination=43.76780%2C11.25320&travelmode=transit'
            '&dir_action=navigate',
        'unknown':
            'https://www.google.com/maps/dir/?api=1'
            '&destination=43.76780%2C11.25320&dir_action=navigate',
      });
      // With the map on the destination: on the screen of a phone the site
      // hides the rest in its menu.
      expect(links(NavigatorApp.openStreetMap), {
        'road':
            'https://www.openstreetmap.org/directions'
            '?engine=fossgis_valhalla_car&to=43.76780,11.25320'
            '#map=16/43.76780/11.25320',
        'walk':
            'https://www.openstreetmap.org/directions'
            '?engine=fossgis_valhalla_foot&to=43.76780,11.25320'
            '#map=16/43.76780/11.25320',
        'bike':
            'https://www.openstreetmap.org/directions'
            '?engine=fossgis_valhalla_bicycle&to=43.76780,11.25320'
            '#map=16/43.76780/11.25320',
        'unknown':
            'https://www.openstreetmap.org/directions'
            '?engine=fossgis_valhalla_car&to=43.76780,11.25320'
            '#map=16/43.76780/11.25320',
      });
      const waze = 'https://waze.com/ul?ll=43.76780%2C11.25320&navigate=yes';
      expect(links(NavigatorApp.waze), {'road': waze, 'unknown': waze});
      expect(links(NavigatorApp.other).values.toSet(), {
        'geo:43.76780,11.25320?q=43.76780,11.25320',
      });
    });

    test('a route: start, stops and end, without starting the guidance', () {
      const between = Coordinates(lat: 43.77312, lon: 11.25600);
      const other = Coordinates(lat: 43.76956, lon: 11.25581);
      String link(
        NavigatorApp app,
        TravelKind kind,
        List<Coordinates> points,
      ) => routeLink(app, kind, points).toString();

      expect(
        link(NavigatorApp.appleMaps, TravelKind.road, [
          _from,
          between,
          other,
          _to,
        ]),
        'https://maps.apple.com/directions?source=43.77647,11.24790'
        '&waypoint=43.77312,11.25600&waypoint=43.76956,11.25581'
        '&destination=43.76780,11.25320&mode=driving',
      );
      expect(
        link(NavigatorApp.googleMaps, TravelKind.walk, [
          _from,
          between,
          other,
          _to,
        ]),
        'https://www.google.com/maps/dir/?api=1&origin=43.77647%2C11.24790'
        '&waypoints=43.77312%2C11.25600%7C43.76956%2C11.25581'
        '&destination=43.76780%2C11.25320&travelmode=walking',
      );
      expect(
        link(NavigatorApp.googleMaps, TravelKind.transit, [_from, _to]),
        'https://www.google.com/maps/dir/?api=1&origin=43.77647%2C11.24790'
        '&destination=43.76780%2C11.25320&travelmode=transit',
      );
      expect(
        link(NavigatorApp.openStreetMap, TravelKind.bike, [_from, _to]),
        'https://www.openstreetmap.org/directions'
        '?engine=fossgis_valhalla_bicycle'
        '&route=43.77647,11.24790;43.76780,11.25320',
      );
      for (final app in [NavigatorApp.waze, NavigatorApp.other]) {
        expect(
          routeLink(app, TravelKind.road, [_from, _to]),
          navigateLink(app, TravelKind.road, _to),
        );
      }
    });

    test('positions have 5 decimals, also below and near zero', () {
      String at(double lat, double lon) => navigateLink(
        NavigatorApp.other,
        TravelKind.road,
        Coordinates(lat: lat, lon: lon),
      ).path;

      expect(at(-33.856784, -70.1), '-33.85678,-70.10000');
      expect(at(0.0000004, -0.0000004), '0.00000,0.00000');
      expect(at(1e-5, -1e-5), '0.00001,-0.00001');
      expect(at(43.123456789, 11), '43.12346,11.00000');
    });

    test('no name and no tracking code in any link', () {
      final names = RegExp(
        'secret|home|clinic|bar|itinerea',
        caseSensitive: false,
      );
      final sections = dayToOpen(
        _schedule([
          _stop('Secret home'),
          _stop('Clinic', waypoints: 2),
          _stop('Bar', by: LegMode.walk),
        ]),
        isToday: false,
      ).sections;
      for (final app in NavigatorApp.values) {
        final links = [
          for (final step in routeSteps(app, sections))
            if (step is RoutePart) step.link(app).toString(),
        ];
        expect(links, isNotEmpty);
        for (final link in links) {
          expect(link, isNot(contains('utm')));
          expect(link, isNot(matches(names)));
        }
      }
    });
  });

  group('the apps', () {
    test('in alphabetical order, the unnamed one last', () {
      const web = [
        NavigatorApp.appleMaps,
        NavigatorApp.googleMaps,
        NavigatorApp.openStreetMap,
        NavigatorApp.waze,
      ];
      expect(NavigatorApp.on(TargetPlatform.windows), web);
      expect(NavigatorApp.on(TargetPlatform.linux), web);
      expect(NavigatorApp.on(TargetPlatform.macOS), web);
      expect(NavigatorApp.on(TargetPlatform.android), [
        NavigatorApp.googleMaps,
        NavigatorApp.openStreetMap,
        NavigatorApp.waze,
        NavigatorApp.other,
      ]);
    });

    test('for each kind of means, the ones that respect it', () {
      Set<NavigatorApp> off(TravelKind kind) => {
        for (final app in NavigatorApp.values)
          if (!app.supports(kind)) app,
      };

      expect(off(TravelKind.road), isEmpty);
      expect(off(TravelKind.walk), {NavigatorApp.waze});
      expect(off(TravelKind.bike), {NavigatorApp.waze});
      expect(off(TravelKind.transit), {
        NavigatorApp.appleMaps,
        NavigatorApp.openStreetMap,
        NavigatorApp.waze,
      });
      expect(off(TravelKind.unknown), isEmpty);
    });

    test('the kind of every means', () {
      expect(
        {for (final mode in LegMode.values) mode.name: TravelKind.of(mode)},
        {
          'walk': TravelKind.walk,
          'car': TravelKind.road,
          'motorbike': TravelKind.road,
          'bike': TravelKind.bike,
          'bus': TravelKind.transit,
          'train': TravelKind.transit,
          'metro': TravelKind.transit,
          'tram': TravelKind.transit,
          'ferry': TravelKind.transit,
          'plane': TravelKind.unknown,
          'taxi': TravelKind.road,
          'other': TravelKind.unknown,
        },
      );
      expect(TravelKind.of(null), TravelKind.unknown);
    });

    test('who shows the way by car when it is not by car', () {
      Set<NavigatorApp> byCar(TravelKind kind, {bool motorbike = false}) => {
        for (final app in NavigatorApp.values)
          if (app.carRouteFor(kind: kind, motorbike: motorbike)) app,
      };

      expect(byCar(TravelKind.road), isEmpty);
      expect(byCar(TravelKind.walk), isEmpty);
      expect(byCar(TravelKind.road, motorbike: true), {
        NavigatorApp.appleMaps,
        NavigatorApp.googleMaps,
        NavigatorApp.openStreetMap,
      });
      expect(byCar(TravelKind.unknown), {
        NavigatorApp.appleMaps,
        NavigatorApp.openStreetMap,
        NavigatorApp.waze,
      });
    });
  });

  group('the means of "Navigate"', () {
    test('the first stop: the vehicle of a roadtrip, else not known', () {
      final day = _schedule([_stop('A'), _stop('B')]);

      expect(modeTo(day, 0, _byCar), LegMode.car);
      expect(modeTo(day, 0, _byMotorbike), LegMode.motorbike);
      expect(modeTo(day, 0, _itinerary), isNull);
      expect(modeTo(day, 0, null), isNull);
    });

    test('the other stops: the means of their leg', () {
      final day = _schedule([
        _stop('A'),
        _stop('B', by: LegMode.train),
        _stop('C', by: LegMode.plane),
      ]);

      expect(modeTo(day, 1, _itinerary), LegMode.train);
      // Towards the stop after a flight the means is not known.
      expect(TravelKind.of(modeTo(day, 2, _itinerary)), TravelKind.unknown);
    });

    test('a leg to be chosen: not known', () {
      // More than 3 km apart in an itinerary, nobody chose the means.
      final stops = [_dayStop(_stop('A'), 0), _dayStop(_stop('B'), 50)];
      final day = scheduleDay(stops: stops, date: null, segment: _itinerary);
      expect(modeTo(day, 1, _itinerary), isNull);
    });

    test('over skipped stops: their means only if always the same', () {
      LegMode? toLast(List<LegMode> modes) {
        final day = _schedule([
          _stop('A'),
          for (final (index, mode) in modes.indexed)
            _stop(
              '$index',
              by: mode,
              status: index == modes.length - 1 ? StopStatus.planned : _skipped,
            ),
        ]);
        return modeTo(day, day.length - 1, _itinerary);
      }

      expect(toLast([LegMode.walk, LegMode.walk]), LegMode.walk);
      expect(toLast([LegMode.walk, LegMode.car]), isNull);
      expect(toLast([LegMode.car, LegMode.car, LegMode.car]), LegMode.car);
      expect(toLast([LegMode.walk, LegMode.car, LegMode.car]), isNull);
      expect(
        TravelKind.of(toLast([LegMode.plane, LegMode.car])),
        TravelKind.unknown,
      );
    });

    test('over a skipped first stop, how one gets there counts too', () {
      List<ScheduledStop> day(LegMode mode) => _schedule([
        _stop('Car park', status: _skipped),
        _stop('Duomo', by: mode),
      ]);

      // By car to the car park: it may be too far to walk.
      expect(modeTo(day(LegMode.walk), 1, _byCar), isNull);
      expect(modeTo(day(LegMode.car), 1, _byCar), LegMode.car);
      expect(modeTo(day(LegMode.walk), 1, _itinerary), isNull);
    });
  });

  group('a whole day', () {
    test('1. leaves out skipped stops and stops without a position', () {
      final day = dayToOpen(
        _schedule([
          _stop('A'),
          _stop('B', status: _skipped),
          _stop('C'),
          _stop('D', placed: false),
          _stop('E'),
          _stop('F', placed: false, status: _skipped),
        ]),
        isToday: false,
      );

      expect(day.withoutPosition, 1);
      expect(day.visited, 0);
      expect(
        [
          for (final step in routeSteps(NavigatorApp.googleMaps, day.sections))
            (step as RoutePart).points.map(_name).join(),
        ],
        ['ACE'],
      );
    });

    test('2. today leaves out the visited stops, unless all are', () {
      final stops = [_stop('A', status: _visited), _stop('B'), _stop('C')];
      expect(_parts(stops, isToday: true), ['B-C road']);
      expect(_parts(stops), ['A-B-C road']);
      expect(dayToOpen(_schedule(stops), isToday: true).visited, 1);
      expect(dayToOpen(_schedule(stops), isToday: false).visited, 0);

      final over = [
        _stop('A', status: _visited),
        _stop('B', status: _skipped),
        _stop('C', status: _visited),
      ];
      expect(_parts(over, isToday: true), ['A-C road']);
      expect(dayToOpen(_schedule(over), isToday: true).visited, 0);
    });

    test('3. over stops left out: the same means all the way', () {
      expect(
        _parts([
          _stop('A'),
          _stop('B', by: LegMode.walk, status: _skipped),
          _stop('C', by: LegMode.walk),
          _stop('D', by: LegMode.walk),
        ]),
        ['A-C-D walk'],
      );
      // Three in a row.
      expect(
        _parts([
          _stop('A'),
          _stop('B', status: _skipped),
          _stop('C', placed: false),
          _stop('D', status: _skipped),
          _stop('E'),
        ]),
        ['A-E road'],
      );
    });

    test('3. a walk only supposed, and too far: not known', () {
      List<String> parts(int last, {LegMode? chosen}) {
        final stops = [
          _dayStop(_stop('A'), 0),
          _dayStop(_stop('B', placed: false), 1),
          _dayStop(_stop('C'), last),
        ];
        final day = scheduleDay(
          stops: stops,
          date: null,
          segment: _itinerary,
          legs: [
            _legBetween(stops[0], stops[1], chosen),
            _legBetween(stops[1], stops[2], chosen),
          ],
        );
        // On foot, because nobody knows how far B is.
        expect(day.last.legBefore!.mode, LegMode.walk);
        // "Navigate" says the same, whether B is skipped or not.
        final skipped = scheduleDay(
          stops: [
            stops[0],
            _dayStop(_stop('B', placed: false, status: _skipped), 1),
            stops[2],
          ],
          date: null,
          segment: _itinerary,
          legs: [for (final stop in day.skip(1)) stop.legBefore!.leg],
        );
        for (final schedule in [day, skipped]) {
          expect(
            TravelKind.of(modeTo(schedule, 2, _itinerary)),
            (dayToOpen(day, isToday: false).sections.single as WaySection).kind,
          );
        }
        return [
          for (final step in routeSteps(
            NavigatorApp.googleMaps,
            dayToOpen(day, isToday: false).sections,
          ))
            (step as RoutePart).kind.name,
        ];
      }

      expect(parts(2), ['walk']);
      expect(parts(50), ['unknown']);
      // Who chose to walk walks.
      expect(parts(50, chosen: LegMode.walk), ['walk']);
    });

    test('a stop that just got its position, before its legs are read', () {
      for (final late in [0, 1]) {
        final now = [_dayStop(_stop('A'), 0), _dayStop(_stop('B'), 1)];
        final before = [...now]
          ..[late] = _dayStop(_stop('AB'[late], placed: false), late);
        final day = dayToOpen(
          scheduleDay(
            stops: now,
            date: null,
            segment: _itinerary,
            legs: [_legBetween(before[0], before[1], LegMode.car)],
          ),
          isToday: false,
        );

        final way = day.sections.single as WaySection;
        expect(way.from.at.lat, _point(0).lat);
        expect(way.to.at.lat, _point(1).lat);
        expect(way.mode, LegMode.car);
      }
    });

    test('3. over stops left out: different means, a part of its own', () {
      expect(
        _parts([
          _stop('A'),
          _stop('B'),
          _stop('C', status: _skipped),
          _stop('D', by: LegMode.walk),
          _stop('E', by: LegMode.walk),
        ]),
        ['A-B road', 'B-D unknown', 'D-E walk'],
      );
      // Of its own also next to another way of a means not known.
      expect(
        _parts([
          _stop('A'),
          _stop('B', by: LegMode.other),
          _stop('C', status: _skipped),
          _stop('D', placed: false, by: LegMode.car),
          _stop('E', by: LegMode.walk),
          _stop('F', by: LegMode.other),
        ]),
        ['A-B unknown', 'B-E unknown', 'E-F unknown'],
      );
    });

    test('3. over stops left out: their waypoints do not count', () {
      expect(
        _parts([
          _stop('A'),
          _stop('B', waypoints: 2, status: _skipped),
          _stop('C', waypoints: 1),
          _stop('D', waypoints: 1),
        ]),
        ['A-C-#1-D road'],
      );
    });

    test('4. each part starts where the one before ends', () {
      expect(
        _parts([
          _stop('A'),
          _stop('B'),
          _stop('C', by: LegMode.walk),
          _stop('D', by: LegMode.motorbike),
          _stop('E', by: LegMode.taxi),
        ]),
        ['A-B road', 'B-C walk', 'C-D-E road'],
      );
    });

    test('5. a flight divides the day, and is not opened', () {
      expect(
        _parts([
          _stop('A'),
          _stop('B'),
          _stop('C', by: LegMode.plane),
          _stop('D'),
        ]),
        ['A-B road', 'flight', 'C-D road'],
      );
      // The stop of arrival is left out: from the first one after it.
      expect(
        _parts([
          _stop('A'),
          _stop('B'),
          _stop('C', by: LegMode.plane, placed: false),
          _stop('D'),
          _stop('E'),
        ]),
        ['A-B road', 'flight', 'D-E road'],
      );
      // Two and three stops left out in a row, with a flight among them.
      expect(
        _parts([
          _stop('A'),
          _stop('B', status: _skipped),
          _stop('C', by: LegMode.plane, status: _skipped),
          _stop('D'),
          _stop('E'),
        ]),
        ['flight', 'D-E road'],
      );
      expect(
        _parts([
          _stop('A'),
          _stop('B'),
          _stop('C', status: _skipped),
          _stop('D', by: LegMode.plane, placed: false),
          _stop('E', status: _skipped),
          _stop('F'),
        ]),
        ['A-B road', 'flight'],
      );
    });

    test('6. nothing to open: fewer than two stops, or only flights', () {
      DayProblem? problem(List<_Stop> stops, {bool isToday = false}) =>
          dayToOpen(_schedule(stops), isToday: isToday).problem;

      expect(problem([]), DayProblem.fewStops);
      expect(problem([_stop('A')]), DayProblem.fewStops);
      expect(
        problem([_stop('A'), _stop('B', placed: false)]),
        DayProblem.fewStops,
      );
      expect(
        problem([_stop('A', status: _visited), _stop('B')], isToday: true),
        DayProblem.fewStops,
      );
      expect(
        problem([_stop('A'), _stop('B', by: LegMode.plane)]),
        DayProblem.onlyFlights,
      );
      expect(problem([_stop('A'), _stop('B')]), isNull);
      expect(
        problem([_stop('A'), _stop('B', by: LegMode.plane), _stop('C')]),
        isNull,
      );
    });
  });

  group('the parts', () {
    List<_Stop> drive(int stops) => [
      for (var i = 0; i < stops; i++) _stop('S$i'),
    ];

    test('up to 9 stops between, then a new part from a stop', () {
      for (final app in [NavigatorApp.googleMaps, NavigatorApp.appleMaps]) {
        expect(_parts(drive(11), app: app), [
          'S0-S1-S2-S3-S4-S5-S6-S7-S8-S9-S10 road',
        ]);
        expect(_parts(drive(12), app: app), [
          'S0-S1-S2-S3-S4-S5-S6-S7-S8-S9-S10 road',
          'S10-S11 road',
        ]);
      }
    });

    test('an app that takes no stops between: a part for each leg', () {
      for (final app in [
        NavigatorApp.openStreetMap,
        NavigatorApp.waze,
        NavigatorApp.other,
      ]) {
        expect(_parts(drive(3), app: app), ['S0-S1 road', 'S1-S2 road']);
      }
    });

    test('Apple Maps on foot and by bicycle: a part for each leg', () {
      for (final mode in [LegMode.walk, LegMode.bike]) {
        final stops = [_stop('A'), _stop('B', by: mode), _stop('C', by: mode)];

        expect(_parts(stops, app: NavigatorApp.appleMaps), [
          'A-B ${mode.name}',
          'B-C ${mode.name}',
        ]);
        expect(_parts(stops), ['A-B-C ${mode.name}']);
      }
    });

    test('public transport: a part for each leg, also of the same line', () {
      expect(
        _parts([
          _stop('A'),
          _stop('B', by: LegMode.bus),
          _stop('C', by: LegMode.bus),
          _stop('D', by: LegMode.train),
          _stop('E', by: LegMode.walk),
        ]),
        ['A-B transit', 'B-C transit', 'C-D transit', 'D-E walk'],
      );
    });

    test('a leg with 9 waypoints is one part, with 10 it is divided', () {
      expect(_parts([_stop('A'), _stop('B', waypoints: 9)]), [
        'A-#1-#2-#3-#4-#5-#6-#7-#8-#9-B road',
      ]);
      expect(_parts([_stop('A'), _stop('B', waypoints: 10)]), [
        'A-#1-#2-#3-#4-#5-#6-#7-#8-#9-#10 road',
        '#10-B road',
      ]);
    });

    test('it is divided at a stop rather than at a waypoint', () {
      expect(
        _parts([
          _stop('A'),
          _stop('B', waypoints: 3),
          _stop('C', waypoints: 6),
          _stop('D'),
        ]),
        ['A-#1-#2-#3-B road', 'B-#1-#2-#3-#4-#5-#6-C-D road'],
      );
      // Exactly full: 4 waypoints, the stop and 4 more.
      expect(
        _parts([
          _stop('A'),
          _stop('B', waypoints: 4),
          _stop('C', waypoints: 4),
          _stop('D'),
        ]),
        ['A-#1-#2-#3-#4-B-#1-#2-#3-#4-C road', 'C-D road'],
      );
      // What is left of a divided leg goes on with the next one.
      expect(_parts([_stop('A'), _stop('B', waypoints: 10), _stop('C')]), [
        'A-#1-#2-#3-#4-#5-#6-#7-#8-#9-#10 road',
        '#10-B-C road',
      ]);
    });

    test('an app that takes no waypoints loses them, and counts them', () {
      final sections = dayToOpen(
        _schedule([_stop('A'), _stop('B', waypoints: 3), _stop('C')]),
        isToday: false,
      ).sections;
      List<int> lost(NavigatorApp app) => [
        for (final step in routeSteps(app, sections))
          (step as RoutePart).lostWaypoints,
      ];

      expect(lost(NavigatorApp.waze), [3, 0]);
      expect(lost(NavigatorApp.openStreetMap), [3, 0]);
      expect(lost(NavigatorApp.googleMaps), [0]);
    });
  });

  group('the waypoints of a leg', () {
    test('count only while the route edited by hand fits the leg', () {
      final stops = [
        _dayStop(_stop('A'), 0),
        _dayStop(_stop('B'), 1),
        _dayStop(_stop('C'), 2),
      ];
      final leg = _legBetween(stops[0], stops[1], LegMode.car, waypoints: 2);
      expect(legToOpen(leg, LegMode.car)!.waypoints, hasLength(2));
      // Another means, then another place.
      expect(legToOpen(leg, LegMode.walk)!.waypoints, isEmpty);
      final moved = DayLeg(
        from: stops[0],
        to: stops[2],
        chosenMode: LegMode.car,
        route: leg.route,
      );
      expect(legToOpen(moved, LegMode.car)!.waypoints, isEmpty);
      // Other preferences: the user still goes through those points.
      final preferences = DayLeg(
        from: stops[0],
        to: stops[1],
        chosenMode: LegMode.car,
        route: leg.route,
        routeProfile: const RouteProfile(avoidHighways: true),
      );
      expect(preferences.routeFit(LegMode.car), RouteFit.otherPreferences);
      expect(legToOpen(preferences, LegMode.car)!.waypoints, hasLength(2));
    });

    test('a flight, or a stop without a position: nothing to open', () {
      final a = _dayStop(_stop('A'), 0);
      final b = _dayStop(_stop('B'), 1);
      final nowhere = _dayStop(_stop('C', placed: false), 2);

      expect(legToOpen(DayLeg(from: a, to: b), LegMode.plane), isNull);
      expect(legToOpen(DayLeg(from: a, to: nowhere), LegMode.car), isNull);
      expect(legToOpen(DayLeg(from: nowhere, to: b), LegMode.car), isNull);
      expect(legToOpen(DayLeg(from: a, to: b), null), isNotNull);
    });
  });
}
