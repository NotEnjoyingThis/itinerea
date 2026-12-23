// SPDX-License-Identifier: GPL-3.0-or-later

// The phone, the website and the links of a stop open outside the app
// (F1.12): the whole app on a database in memory.

import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:itinerea/core/database/data_database.dart';
import 'package:itinerea/core/database/entity_store.dart';
import 'package:itinerea/core/models/place.dart';
import 'package:itinerea/features/day/stop_repository.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/navigate_trip.dart';
import '../../support/test_app.dart';

void main() {
  late DataDatabase database;

  setUp(() => database = DataDatabase(NativeDatabase.memory()));
  tearDown(() => database.close());

  /// Opens the details of a stop with these contacts.
  Future<NavigateTrip> openStop(
    WidgetTester tester, {
    String? phone,
    String? website,
    List<Uri> links = const [],
  }) async {
    final trip = await NavigateTrip.create(database, [planStop('Uffizi')]);
    final stops = StopRepository(await EntityStore.open(database));
    final stop = (await stops.stopsOfDay(trip.dayId)).single;
    if (phone != null) await stops.setPhone(stop.stopId, phone);
    if (website != null) {
      // As it comes from OpenStreetMap or from a file: not checked.
      await stops.setPlace(
        stop.stopId,
        PlaceSnapshot(
          name: 'Uffizi',
          coordinates: positionOf(0),
          phone: phone,
          website: website,
        ),
      );
    }
    if (links.isNotEmpty) await stops.setLinks(stop.stopId, links);
    await trip.openDay(tester);
    await trip.openStop(tester, 'Uffizi');
    return trip;
  }

  /// The texts copied by the app.
  List<Object?> clipboard(WidgetTester tester) {
    final copied = <Object?>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied.add((call.arguments as Map<Object?, Object?>)['text']);
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    return copied;
  }

  testWidgets('each one opens with its button', (tester) async {
    final trip = await openStop(
      tester,
      phone: '+39 055 294883',
      website: 'www.uffizi.it',
      links: [Uri.parse('https://example.org/tickets')],
    );
    expect(
      tester.widget<IconButton>(find.byKey(const Key('openPhone'))).tooltip,
      'Open in the phone app: +39055294883',
    );
    await tapKey(tester, 'openPhone');
    await tapKey(tester, 'openWeb-www.uffizi.it');
    await tapKey(tester, 'openWeb-https://example.org/tickets');

    expect(trip.links.opened, [
      'tel:+39055294883',
      'https://www.uffizi.it',
      'https://example.org/tickets',
    ]);
  });

  testWidgets('without contacts, or with a phone that is not a number, no '
      'button', (tester) async {
    await openStop(tester, phone: 'ask the hotel');

    expect(find.byKey(const Key('openPhone')), findsNothing);
    expect(find.byKey(const Key('openWeb-')), findsNothing);
  });

  testWidgets('more than one number: it asks which', (tester) async {
    final trip = await openStop(tester, phone: '055 294883; 055 23885');
    await tapKey(tester, 'openPhone');
    expect(trip.links.opened, isEmpty);
    await tester.tap(find.text('05523885'));
    await tester.pumpAndSettle();

    expect(trip.links.opened, ['tel:05523885']);
  });

  testWidgets('one that does not open can be copied', (tester) async {
    final copied = clipboard(tester);
    final trip = await openStop(tester, phone: '055 294883');
    trip.links.works = false;
    await tapKey(tester, 'openPhone');
    expect(find.text('No app opened 055294883'), findsOneWidget);
    await tapKey(tester, 'copyLink');

    expect(copied, ['055294883']);
    expect(find.byType(AlertDialog), findsNothing);
  });

  testWidgets('a kind of link that could be dangerous is refused', (
    tester,
  ) async {
    final trip = await openStop(tester, website: 'file:///C:/Windows');
    await tapKey(tester, 'openWeb-file:///C:/Windows');

    expect(
      find.text('This link does not open: only web pages (http and https) do.'),
      findsOneWidget,
    );
    expect(find.byKey(const Key('copyLink')), findsNothing);
    await tapKey(tester, 'closeLinkMessage');
    expect(trip.links.opened, isEmpty);
  });
}
