// SPDX-License-Identifier: GPL-3.0-or-later

// The phone, the website and the links of a stop open outside the app
// (F1.12): the whole app on a database in memory.

import 'package:drift/native.dart';
import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/rendering.dart';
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

  testWidgets(
    'a phone and a website just written open as they are written, '
    'also before they are saved',
    (tester) async {
      final trip = await openStop(tester, phone: '+39 055 294883');
      final stops = StopRepository(await EntityStore.open(database));
      Future<PlaceSnapshot> saved() async =>
          (await stops.stopsOfDay(trip.dayId)).single.place!;

      await tester.enterText(find.byKey(const Key('stopPhone')), '055 23885');
      await tester.pump();
      expect((await saved()).phone, '+39 055 294883');
      await tapKey(tester, 'openPhone');
      if (defaultTargetPlatform == TargetPlatform.windows) {
        await tester.tap(find.text('Call 05523885'));
        await tester.pumpAndSettle();
      }

      await tester.enterText(find.byKey(const Key('stopWebsite')), 'uffizi.it');
      await tester.pump();
      expect((await saved()).website, isNull);
      await tapKey(tester, 'openWeb-uffizi.it');

      expect(trip.links.opened, ['tel:05523885', 'https://uffizi.it']);
    },
    variant: const TargetPlatformVariant({
      TargetPlatform.android,
      TargetPlatform.windows,
    }),
  );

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

  // Windows answers that the link was opened also when no app calls.
  testWidgets('on a computer a menu copies a number, or calls it', (
    tester,
  ) async {
    final copied = clipboard(tester);
    final trip = await openStop(tester, phone: '+39 055 294883; 055 23885');
    await tapKey(tester, 'openPhone');
    expect(
      [
        for (final item in tester.widgetList<PopupMenuItem<VoidCallback>>(
          find.byType(PopupMenuItem<VoidCallback>),
        ))
          (item.child! as Text).data,
      ],
      [
        'Copy +39055294883',
        'Call +39055294883',
        'Copy 05523885',
        'Call 05523885',
      ],
    );

    await tester.tap(find.text('Copy +39055294883'));
    await tester.pumpAndSettle();
    expect(copied, ['+39055294883']);
    expect(trip.links.opened, isEmpty);

    await tapKey(tester, 'openPhone');
    await tester.tap(find.text('Call 05523885'));
    await tester.pumpAndSettle();
    expect(trip.links.opened, ['tel:05523885']);
    expect(copied, hasLength(1));

    trip.links.works = false;
    await tapKey(tester, 'openPhone');
    await tester.tap(find.text('Call 05523885'));
    await tester.pumpAndSettle();
    expect(find.text('No app opened 05523885'), findsOneWidget);
  }, variant: TargetPlatformVariant.desktop());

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

  testWidgets('a very long address that does not open: the message is all on '
      'a small screen, and it is copied whole', (tester) async {
    final address = 'https://example.org/${'a' * 7980}';
    final copied = clipboard(tester);
    final trip = await openStop(tester, website: address);
    trip.links.works = false;
    tester.view
      ..physicalSize = const Size(360, 640)
      ..devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpAndSettle();
    await tapKey(tester, 'openWeb-$address');

    final message = find.textContaining('No app opened https://example.org/a');
    // Nothing of it is cut.
    final text = tester.renderObject<RenderParagraph>(
      find.descendant(of: message, matching: find.byType(RichText)),
    );
    expect(
      text.size.height,
      greaterThanOrEqualTo(text.getMaxIntrinsicHeight(text.size.width)),
    );
    expect(message.hitTestable(), findsOneWidget);
    expect(find.byKey(const Key('closeLinkMessage')).hitTestable(), findsOne);
    await tapKey(tester, 'copyLink');
    expect(copied, [address]);
    // Nor does the name of the button fill the screen.
    expect(
      tester
          .widget<IconButton>(find.byKey(Key('openWeb-$address')))
          .tooltip!
          .length,
      lessThan(200),
    );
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
