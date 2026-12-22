// SPDX-License-Identifier: GPL-3.0-or-later

import 'package:flutter_test/flutter_test.dart';
import 'package:itinerea/core/models/route.dart';
import 'package:itinerea/core/models/stop.dart';

void main() {
  Map<String, Object?> routeJson() => {
    'fromStopId': '0193a5b0-0000-7000-8000-000000000001',
    'toStopId': '0193a5b0-0000-7000-8000-000000000002',
    'fromPlace': 'W477279033',
    'toPlace': '43.31880,11.33080',
    'mode': 'motorbike',
    'geometry': '_onnrAo~~mT~moZonqC',
    'durationMin': 71,
    'distanceM': 79754,
    'highwayM': 60225,
    'tollM': 6056,
    'ferryM': 0,
    'unpavedM': 0,
    'provider': 'valhalla-fossgis',
    'profileUsed': {
      'preference': 'fastest',
      'scenicType': 'any',
      'avoidHighways': true,
      'avoidTolls': false,
      'avoidUnpaved': false,
      'avoidFerries': false,
      'fromANewerVersion': 1,
    },
    'computedAt': '2026-12-17T18:16:00.000Z',
    'editedByUser': false,
    'fromANewerVersion': [true],
  };

  test('a route goes through JSON with the unknown keys', () {
    final json = routeJson();

    final route = Route.fromJson(json);

    expect(route.mode, LegMode.motorbike);
    expect(route.durationMin, 71);
    expect(route.distanceM, 79754);
    expect(route.fromPlace, 'W477279033');
    expect(route.profileUsed.avoidHighways, isTrue);
    expect(route.computedAt, DateTime.utc(2026, 12, 17, 18, 16));
    expect(route.toJson(), json);
  });

  test('the points of a route; none if its line cannot be read', () {
    final points = Route.fromJson(routeJson()).points;
    expect(points, hasLength(2));
    expect(points.first.lat, closeTo(43.77, 0.01));
    expect(points.last.lat, closeTo(43.32, 0.01));

    for (final damaged in ['_onnrAo~~mT~m', 'not a line', '']) {
      final route = Route.fromJson({...routeJson(), 'geometry': damaged});
      expect(route.points, isEmpty, reason: damaged);
    }
  });

  test('lengths missing count zero; a profile missing values the default', () {
    final json = routeJson()
      ..remove('highwayM')
      ..remove('tollM')
      ..remove('ferryM')
      ..remove('unpavedM')
      ..['profileUsed'] = <String, Object?>{};

    final route = Route.fromJson(json);

    expect(route.highwayM, 0);
    expect(route.unpavedM, 0);
    expect(route.profileUsed, const RouteProfile());
  });

  test('a route from another device that cannot be right is refused', () {
    for (final change in <void Function(Map<String, Object?>)>[
      (json) => json.remove('mode'),
      (json) => json['mode'] = 'hoverboard',
      (json) => json['durationMin'] = -5,
      (json) => json['distanceM'] = '80 km',
      (json) => json['computedAt'] = 'yesterday',
      (json) => json['profileUsed'] = {'preference': 'boring'},
    ]) {
      final json = routeJson();
      change(json);
      expect(
        () => Route.fromJson(json),
        throwsFormatException,
        reason: '$json',
      );
    }
  });

  test('profiles are equal by their preferences', () {
    expect(
      RouteProfile.fromJson(const {'avoidTolls': true, 'newKey': 1}),
      const RouteProfile(avoidTolls: true),
    );
    expect(
      const RouteProfile(avoidTolls: true),
      isNot(const RouteProfile(avoidFerries: true)),
    );
  });

  group('the options that apply to a means (F1.5)', () {
    const everything = RouteProfile(
      preference: RoutePreference.curvy,
      scenicType: ScenicType.sea,
      avoidHighways: true,
      avoidTolls: true,
      avoidUnpaved: true,
      avoidFerries: true,
    );

    test('by motorbike: curvy and the roads to avoid', () {
      expect(
        everything.appliedTo(LegMode.motorbike),
        const RouteProfile(
          preference: RoutePreference.curvy,
          avoidHighways: true,
          avoidTolls: true,
          avoidFerries: true,
        ),
      );
    });

    test('by car: the roads to avoid, never curvy', () {
      expect(
        everything.appliedTo(LegMode.car),
        const RouteProfile(
          avoidHighways: true,
          avoidTolls: true,
          avoidFerries: true,
        ),
      );
    });

    test('on foot and by bicycle: none', () {
      expect(everything.appliedTo(LegMode.walk), const RouteProfile());
      expect(everything.appliedTo(LegMode.bike), const RouteProfile());
    });

    test('scenic routes and unpaved roads are not applied yet', () {
      const scenic = RouteProfile(
        preference: RoutePreference.scenic,
        avoidUnpaved: true,
      );
      expect(scenic.appliedTo(LegMode.motorbike), const RouteProfile());
    });
  });

  test('a changed profile keeps what it does not change', () {
    final profile = RouteProfile.fromJson(const {
      'scenicType': 'lake',
      'avoidUnpaved': true,
      'fromANewerVersion': 1,
    });

    final changed = profile.copyWith(avoidTolls: true);

    expect(changed.avoidTolls, isTrue);
    expect(changed.scenicType, ScenicType.lake);
    expect(changed.avoidUnpaved, isTrue);
    expect(changed.toJson()['fromANewerVersion'], 1);
  });

  test('a saved profile that cannot be read counts as none', () {
    expect(routeProfileFrom(null), isNull);
    expect(routeProfileFrom('fastest'), isNull);
    expect(routeProfileFrom({'preference': 'boring'}), isNull);
    expect(
      routeProfileFrom({'avoidTolls': true}),
      const RouteProfile(avoidTolls: true),
    );
  });

  group('what a route says about its preferences', () {
    Route route({
      RouteProfile profile = const RouteProfile(),
      int highway = 0,
      int toll = 0,
      int ferry = 0,
      int minutes = 152,
      int? fastest,
    }) => Route.fromJson({
      ...routeJson(),
      'durationMin': minutes,
      'highwayM': highway,
      'tollM': toll,
      'ferryM': ferry,
      'fastestMin': ?fastest,
      'profileUsed': profile.toJson(),
    });

    test('the roads it uses though it avoids them, with their length', () {
      const avoidAll = RouteProfile(
        avoidHighways: true,
        avoidTolls: true,
        avoidFerries: true,
      );
      expect(route(profile: avoidAll).avoidsNotKept, isEmpty);
      expect(route(highway: 3000, toll: 1200, ferry: 0).avoidsNotKept, isEmpty);
      expect(
        route(profile: avoidAll, highway: 3000, ferry: 32000).avoidsNotKept,
        [(RouteAvoid.highways, 3000), (RouteAvoid.ferries, 32000)],
      );
    });

    test('a curvy route found says how much longer it takes', () {
      final curvy = route(
        profile: const RouteProfile(preference: RoutePreference.curvy),
        fastest: 71,
      );

      expect(curvy.curvyMissing, isFalse);
      expect(curvy.curvyExtraMin, 81);
      expect(curvy.toJson()['fastestMin'], 71);
      expect(Route.fromJson(curvy.toJson()).fastestMin, 71);
    });

    test('a curvy route not found is the fastest, and says so', () {
      final fallback = route(
        profile: const RouteProfile(preference: RoutePreference.curvy),
        minutes: 71,
      );

      expect(fallback.curvyMissing, isTrue);
      expect(fallback.curvyExtraMin, isNull);
      expect(fallback.toJson().containsKey('fastestMin'), isFalse);
      expect(route().curvyMissing, isFalse);
    });

    test('a negative duration of the fastest route is refused', () {
      expect(
        () => Route.fromJson({...routeJson(), 'fastestMin': -1}),
        throwsFormatException,
      );
    });
  });
}
