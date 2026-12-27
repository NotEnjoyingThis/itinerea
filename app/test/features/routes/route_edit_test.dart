// SPDX-License-Identifier: GPL-3.0-or-later

import 'package:flutter_test/flutter_test.dart';
import 'package:itinerea/core/models/ids.dart';
import 'package:itinerea/core/models/place.dart';
import 'package:itinerea/core/models/route.dart';
import 'package:itinerea/core/models/stop.dart';
import 'package:itinerea/features/routes/route_edit.dart';

Coordinates _at(double lat, double lon) => Coordinates(lat: lat, lon: lon);

/// Within ten metres of [lat], [lon].
Matcher _near(double lat, double lon) => isA<Coordinates>().having(
  (point) => point.distanceTo(_at(lat, lon)),
  'metres from $lat, $lon',
  lessThan(10),
);

Route _route(int minutes) => Route(
  fromStopId: const EntityId('from'),
  toStopId: const EntityId('to'),
  mode: LegMode.car,
  geometry: '',
  durationMin: minutes,
  distanceM: minutes * 800,
  provider: 'valhalla-fossgis',
  profileUsed: const RouteProfile(),
  computedAt: DateTime.utc(2026, 12, 22, 10),
);

void main() {
  group('waypointIndex', () {
    test('a new point goes in the section of the route nearest to it', () {
      // Eastwards, through two points.
      final line = [for (var i = 0; i <= 10; i++) _at(43, 11 + i / 10)];
      final waypoints = [_at(43, 11.3), _at(43, 11.72)];

      expect(waypointIndex(line, waypoints, _at(43.05, 11.1)), 0);
      expect(waypointIndex(line, waypoints, _at(43.05, 11.5)), 1);
      expect(waypointIndex(line, waypoints, _at(42.95, 11.9)), 2);
      // On the same stretch of road as a waypoint, on either side of it.
      expect(waypointIndex(line, waypoints, _at(43, 11.71)), 1);
      expect(waypointIndex(line, waypoints, _at(43, 11.73)), 2);
      expect(waypointIndex(line, const [], _at(43.05, 11.5)), 0);
    });

    test('on a loop, the order is the one along the way', () {
      // North, east, south, and back west to near the start.
      final line = [
        _at(43, 11),
        _at(43.2, 11),
        _at(43.2, 11.2),
        _at(43.01, 11.2),
        _at(43.01, 11.02),
      ];
      final waypoints = [_at(43.2, 11.1)];

      expect(waypointIndex(line, waypoints, _at(43.05, 10.99)), 0);
      expect(waypointIndex(line, waypoints, _at(43.1, 11.21)), 1);
      expect(waypointIndex(line, waypoints, _at(43.01, 11.05)), 1);
    });

    test('a point nearer to the way back, but passed on the way out, keeps '
        'its place in the order', () {
      // East on a carriageway, back west on the other one, thirty metres
      // away. The first point is a little nearer to the second carriageway.
      final line = [
        _at(43, 11),
        _at(43, 11.4),
        _at(43.0003, 11.4),
        _at(43.0003, 11.1),
      ];
      final waypoints = [_at(43.0002, 11.2), _at(43, 11.3)];

      expect(waypointIndex(line, waypoints, _at(42.999, 11.1)), 0);
      expect(waypointIndex(line, waypoints, _at(42.999, 11.25)), 1);
      expect(waypointIndex(line, waypoints, _at(43.001, 11.25)), 2);
    });
  });

  group('sectionMiddles', () {
    test('without waypoints, the middle of the route along the way, not by '
        'the number of its points', () {
      final line = [
        for (var i = 0; i < 5; i++) _at(43, 11 + i / 1000),
        _at(43, 12),
      ];

      expect(sectionMiddles(line, const []), [_near(43, 11.5)]);
    });

    test('one for each section between the stops and the waypoints', () {
      // North, then east.
      final line = [_at(43, 11), _at(43.2, 11), _at(43.2, 12)];

      expect(sectionMiddles(line, [_at(43.1, 11.01), _at(43.21, 11.4)]), [
        _near(43.05, 11),
        // 11.1 km to the north and 32.4 km to the east.
        _near(43.2, 11.1313),
        _near(43.2, 11.7),
      ]);
    });

    test('a route that goes to a point and comes back along the same road', () {
      // East, north to the end of a road and back, then east again.
      final line = [
        _at(43, 11),
        _at(43, 11.5),
        _at(43.2, 11.5),
        _at(43, 11.5),
        _at(43, 12),
      ];
      final end = _at(43.2, 11.5);
      final halfway = _at(43.1, 11.5);

      // Passed on the way out, or on the way back: the order says it.
      final out = sectionMiddles(line, [halfway, end]);
      final back = sectionMiddles(line, [end, halfway]);
      expect(out[1], _near(43.15, 11.5));
      expect(back[1], _near(43.15, 11.5));
      // From the start to halfway: 51.8 km. To the end: 62.9 km.
      expect(out[0], _near(43, 11.3184));
      expect(back[0], _near(43, 11.3867));
      expect(out[2], _near(43, 11.6133));
      expect(back[2], _near(43, 11.6816));
    });

    test('two waypoints in the same place have a middle too', () {
      final line = [_at(43, 11), _at(43, 12)];

      expect(sectionMiddles(line, [_at(43, 11.4), _at(43, 11.4)]), [
        _near(43, 11.2),
        _near(43, 11.4),
        _near(43, 11.7),
      ]);
      // As when both stops are in the same place.
      expect(sectionMiddles([_at(43, 11), _at(43, 11)], const []), [
        _near(43, 11),
      ]);
    });
  });

  group('RouteEdit', () {
    final (a, b, c) = (_at(43.1, 11), _at(43.2, 11), _at(43.3, 11));

    test('adds, moves and removes a waypoint, in the order of the route', () {
      var edit = RouteEdit.from(RouteStep(waypoints: [a]));

      edit = edit.add(1, c).add(1, b);
      expect(edit.current.waypoints, [a, b, c]);
      edit = edit.move(1, _at(43.25, 11));
      expect(edit.current.waypoints, [a, _near(43.25, 11), c]);
      edit = edit.remove(0);
      expect(edit.current.waypoints, [_near(43.25, 11), c]);
    });

    test('takes at most ten waypoints', () {
      var edit = RouteEdit.from(const RouteStep());
      for (var i = 0; i < maxWaypoints; i++) {
        expect(edit.canAdd, isTrue);
        edit = edit.add(i, _at(43 + i / 100, 11));
      }

      expect(maxWaypoints, 10);
      expect(edit.canAdd, isFalse);
      expect(edit.add(0, b), same(edit));
      // Those there can still move and go.
      expect(edit.move(0, b).current.waypoints.first, b);
      expect(edit.remove(0).canAdd, isTrue);
    });

    test('a point where a waypoint already is changes nothing', () {
      final edit = RouteEdit.from(const RouteStep()).add(0, _at(43.5, 11.5));

      expect(edit.add(1, _at(43.5, 11.5)), same(edit));
      expect(edit.add(1, _at(43.5, 11.51)).current.waypoints, hasLength(2));
    });

    test('nothing to undo when it opens', () {
      final edit = RouteEdit.from(RouteStep(waypoints: [a]));

      expect(edit.changed, isFalse);
      expect(edit.undo(), same(edit));
    });

    test('undoes one change at a time, each with its own route', () {
      final first = RouteStep(waypoints: [a], route: _route(60));
      var edit = RouteEdit.from(first);
      edit = edit.add(1, b);
      edit = edit.withRoute(edit.current, _route(70));
      edit = edit.move(0, c);
      edit = edit.withRoute(edit.current, _route(80));
      const curvy = RouteProfile(preference: RoutePreference.curvy);
      edit = edit.withProfile(curvy);
      expect(edit.current.route, isNull);
      expect(edit.current.profile, curvy);

      edit = edit.undo();
      expect(edit.current.waypoints, [c, b]);
      expect(edit.current.profile, isNull);
      expect(edit.current.route!.durationMin, 80);
      edit = edit.undo();
      expect(edit.current.waypoints, [a, b]);
      expect(edit.current.route!.durationMin, 70);
      edit = edit.undo();
      expect(edit.current, same(first));
      expect(edit.changed, isFalse);
    });

    test('the proposed route is a change like the others: it is undone', () {
      final first = RouteStep(waypoints: [a, b], route: _route(60));
      final edit = RouteEdit.from(first).clear();

      expect(edit.current.waypoints, isEmpty);
      expect(edit.current.route, isNull);
      expect(edit.undo().current, same(first));
      // With no waypoint there is nothing to take away.
      expect(edit.clear(), same(edit));
    });

    test('the same preferences are not a change', () {
      final edit = RouteEdit.from(
        const RouteStep(profile: RouteProfile(avoidTolls: true)),
      );

      expect(
        edit.withProfile(const RouteProfile(avoidTolls: true)),
        same(edit),
      );
      expect(edit.withProfile(null).changed, isTrue);
    });

    test('differs from the start until the changes lead back to it', () {
      final first = RouteStep(waypoints: [a, b], route: _route(60));
      final start = RouteEdit.from(first);
      expect(start.differs, isFalse);
      // A route is not a choice of the user.
      expect(start.withRoute(first, _route(70)).differs, isFalse);

      // Also with changes that can be undone.
      final moved = start.move(0, c);
      expect(moved.differs, isTrue);
      expect(moved.undo().differs, isFalse);
      expect(moved.move(0, a).changed, isTrue);
      expect(moved.move(0, a).differs, isFalse);

      expect(start.add(2, c).differs, isTrue);
      expect(start.remove(1).differs, isTrue);
      expect(start.remove(1).add(1, b).differs, isFalse);
      // The order is a choice too.
      expect(start.remove(0).add(1, a).differs, isTrue);

      final curvy = start.withProfile(
        const RouteProfile(preference: RoutePreference.curvy),
      );
      expect(curvy.differs, isTrue);
      expect(curvy.withProfile(null).differs, isFalse);
    });

    test('the changes of another time are resumed, and undone, as one', () {
      final first = RouteStep(waypoints: [a], route: _route(60));
      const curvy = RouteProfile(preference: RoutePreference.curvy);
      var edit = RouteEdit.from(first)
          .resume(RouteStep(waypoints: [a, b, c], profile: curvy));

      expect(edit.current.resumed, isTrue);
      expect(edit.current.waypoints, [a, b, c]);
      expect(edit.current.profile, curvy);
      // Also once their route is calculated, or after a change undone.
      edit = edit.withRoute(edit.current, _route(90));
      expect(edit.current.resumed, isTrue);
      expect(edit.current.route!.durationMin, 90);
      expect(edit.remove(0).current.resumed, isFalse);
      expect(edit.remove(0).undo().current, same(edit.current));

      expect(edit.undo().current, same(first));
      expect(edit.undo().changed, isFalse);
    });

    test('a route that comes for a change undone meanwhile changes nothing, '
        'and one for an earlier change is kept for it', () {
      final first = RouteStep(waypoints: [a], route: _route(60));
      final added = RouteEdit.from(first).add(1, b);
      final undone = added.undo().withRoute(added.current, _route(70));
      expect(undone.current, same(first));
      expect(undone.changed, isFalse);

      final moved = added.move(0, c).withRoute(added.current, _route(70));
      expect(moved.current.route, isNull);
      expect(moved.undo().current.route!.durationMin, 70);
    });
  });
}
