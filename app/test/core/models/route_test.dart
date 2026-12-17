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
}
