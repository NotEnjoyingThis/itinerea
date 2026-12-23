// SPDX-License-Identifier: GPL-3.0-or-later

// Acceptance test of F1.12 (PRD 6): the whole app, with a fake system that
// opens the links. What each app does with its link was tried by hand: see
// PRD 5.6.

import 'package:drift/native.dart';
import 'package:flutter/foundation.dart' show TargetPlatform;
import 'package:flutter_test/flutter_test.dart';
import 'package:itinerea/core/database/data_database.dart';
import 'package:itinerea/core/models/stop.dart';
import 'package:url_launcher/url_launcher.dart' show LaunchMode;

import '../support/navigate_trip.dart';
import '../support/test_app.dart';

void main() {
  late DataDatabase database;

  setUp(() => database = DataDatabase(NativeDatabase.memory()));
  tearDown(() => database.close());

  /// Opens the leg from the Uffizi to Siena in each of [apps], one after the
  /// other, and returns the links the system got.
  Future<List<String>> openLegIn(WidgetTester tester, List<String> apps) async {
    final trip = await NavigateTrip.create(database, [
      planStop('Uffizi'),
      planStop('Siena', by: LegMode.car),
    ]);
    await trip.openDay(tester);
    final from = (await trip.slot('Uffizi')).value;
    final to = (await trip.slot('Siena')).value;
    await tapKey(tester, 'leg-$from-$to');
    for (final app in apps) {
      await tapKey(tester, 'legOpenInNavigator');
      await tapKey(tester, 'navigator-$app');
    }
    expect(trip.links.modes, everyElement(LaunchMode.externalApplication));
    return trip.links.opened;
  }

  const google =
      'https://www.google.com/maps/dir/?api=1&origin=43.70000%2C11.25000'
      '&destination=43.70400%2C11.25000&travelmode=driving';
  const openStreetMap =
      'https://www.openstreetmap.org/directions?engine=fossgis_valhalla_car'
      '&route=43.70000,11.25000;43.70400,11.25000';
  const waze = 'https://waze.com/ul?ll=43.70400%2C11.25000&navigate=yes';

  group('F1.12 Open in the navigator', () {
    testWidgets('on Android the chosen app opens with the route', (
      tester,
    ) async {
      expect(
        await openLegIn(tester, [
          'googleMaps',
          'openStreetMap',
          'waze',
          'other',
        ]),
        [
          google,
          openStreetMap,
          waze,
          'geo:43.70400,11.25000?q=43.70400,11.25000',
        ],
      );
    }, variant: TargetPlatformVariant.only(TargetPlatform.android));

    testWidgets(
      'on desktop the web version opens',
      (tester) async {
        expect(
          await openLegIn(tester, [
            'appleMaps',
            'googleMaps',
            'openStreetMap',
            'waze',
          ]),
          [
            'https://maps.apple.com/directions?source=43.70000,11.25000&destination=43.70400,11.25000&mode=driving',
            google,
            openStreetMap,
            waze,
          ],
        );
      },
      variant: const TargetPlatformVariant({
        TargetPlatform.windows,
        TargetPlatform.macOS,
        TargetPlatform.linux,
      }),
    );
  });
}
