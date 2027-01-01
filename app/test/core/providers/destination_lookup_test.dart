// SPDX-License-Identifier: GPL-3.0-or-later

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:itinerea/core/database/cache_database.dart';
import 'package:itinerea/core/database/cache_store.dart';
import 'package:itinerea/core/models/place.dart';
import 'package:itinerea/core/net/http_transport.dart';
import 'package:itinerea/core/net/throttle.dart';
import 'package:itinerea/core/providers/destination_lookup.dart';
import 'package:itinerea/core/providers/nominatim_search.dart';

import '../../support/fake_transport.dart';
import '../../support/osm_samples.dart';

void main() {
  late DateTime clock;
  late CacheDatabase db;
  late FakeTransport transport;

  setUp(() {
    clock = DateTime.utc(2026, 12, 24, 10);
    db = CacheDatabase(NativeDatabase.memory());
    transport = FakeTransport(osmServices());
  });
  tearDown(() => db.close());

  /// The searches as the app has them after a start: only the cache on the
  /// disk is kept from one to the next.
  DestinationLookup lookup() => DestinationLookup(
    NominatimDestinationSearch(
      transport: transport,
      throttle: Throttle(Duration.zero),
    ),
    CacheStore(db),
    now: () => clock,
  );

  test('the same search is asked once, also after a restart', () async {
    final first = await lookup().search('Kyoto', language: 'it');
    final again = await lookup().search('  kyoTO ', language: 'it');

    expect(transport.requests, hasLength(1));
    expect(again.single.place.toJson(), first.single.place.toJson());
    expect(again.single.place.extentKm, 34);
    expect(again.single.category, 'boundary:administrative');
  });

  test('what is a wide area is known also after a restart', () async {
    transport.handler = osmServices(destinations: nominatimAreas['Lucca']);

    for (final _ in ['asked', 'kept']) {
      final found = await lookup().search('Lucca', language: 'it');
      expect(found.map((place) => place.area), [null, WideArea.county, null]);
    }
    expect(transport.requests, hasLength(1));
  });

  test(
    'an answer kept when towns and provinces were one is not used',
    () async {
      final wrong = {'name': 'Lucca', 'osmId': 'R42614'};
      await CacheStore(db).write('destinationSearch', 'it|lucca', [
        {'place': wrong},
      ], fetchedAt: clock);
      transport.handler = osmServices(destinations: nominatimAreas['Lucca']);

      final found = await lookup().search('Lucca', language: 'it');

      expect(found.first.place.osmId, 'R42659');
    },
  );

  for (final (what, damage) in [
    (
      'written',
      'CREATE TRIGGER full BEFORE INSERT ON cache_rows '
          "BEGIN SELECT RAISE(ABORT, 'disk full'); END",
    ),
    ('read', 'DROP TABLE cache_rows'),
  ]) {
    test('a cache that cannot be $what stops no search, and the same one is '
        'still asked once', () async {
      await db.customStatement(damage);
      final open = lookup();

      final first = await open.search('Kyoto', language: 'it');
      final again = await open.search('Kyoto', language: 'it');

      expect(again.single.place.toJson(), first.single.place.toJson());
      expect(transport.requests, hasLength(1));
    });
  }

  test('spaces inside the text do not make another search', () async {
    await lookup().search('Cinque Terre', language: 'it');
    await lookup().search('cinque   terre', language: 'it');

    expect(transport.requests.single.queryParameters['q'], 'Cinque Terre');
  });

  test('each language has its own search, with its own names', () async {
    transport.handler = (uri) =>
        jsonAnswer([nominatimFirenze(uri.queryParameters['accept-language']!)]);

    String name(List<PlaceSuggestion> found) => found.single.place.name;
    expect(name(await lookup().search('Firenze', language: 'it')), 'Firenze');
    expect(name(await lookup().search('Firenze', language: 'en')), 'Florence');
    expect(name(await lookup().search('Firenze', language: 'it')), 'Firenze');

    expect(
      transport.requests.map((uri) => uri.queryParameters['accept-language']),
      ['it', 'en'],
    );
  });

  test('for 30 days it works offline too, then it asks again', () async {
    await lookup().search('Kyoto', language: 'it');
    transport.goOffline();

    clock = clock.add(const Duration(days: 29));
    expect(await lookup().search('Kyoto', language: 'it'), hasLength(1));

    // An old answer is not shown as if it were new.
    clock = clock.add(const Duration(days: 2));
    await expectLater(
      lookup().search('Kyoto', language: 'it'),
      throwsA(isA<ServiceFailure>()),
    );
    expect(transport.requests, hasLength(2));
  });

  test('"nothing found" is kept too, a failure never is', () async {
    transport.goOffline();
    await expectLater(
      lookup().search('Uffiz', language: 'it'),
      throwsA(isA<ServiceFailure>()),
    );
    transport.handler = osmServices(destinations: const <Object?>[]);
    expect(await lookup().search('Uffiz', language: 'it'), isEmpty);
    expect(await lookup().search('Uffiz', language: 'it'), isEmpty);

    expect(transport.requests, hasLength(2));
  });

  test('two equal searches at the same time send one request', () async {
    final searches = lookup();

    final answers = await Future.wait([
      searches.search('Kyoto', language: 'it'),
      searches.search('kyoto', language: 'it'),
    ]);

    expect(transport.requests, hasLength(1));
    expect(answers.last, hasLength(1));
  });

  test('a blank text is never sent', () async {
    expect(await lookup().search('  ', language: 'it'), isEmpty);
    expect(transport.requests, isEmpty);
  });

  test('a value in the cache that cannot be read is asked again', () async {
    for (final value in [
      {'not': 'a list'},
      [
        {
          'place': {'name': 3},
        },
      ],
      [3],
    ]) {
      await CacheStore(
        db,
      ).write(DestinationLookup.cacheKind, 'it|kyoto', value, fetchedAt: clock);
      transport.requests.clear();

      expect(await lookup().search('Kyoto', language: 'it'), hasLength(1));
      expect(transport.requests, hasLength(1), reason: '$value');
    }
  });

  test('an answer dated in the future counts as old', () async {
    await lookup().search('Kyoto', language: 'it');
    // A few minutes are not a wrong clock.
    clock = clock.subtract(const Duration(minutes: 5));
    await lookup().search('Kyoto', language: 'it');
    expect(transport.requests, hasLength(1));
    clock = clock.subtract(const Duration(days: 2));

    await lookup().search('Kyoto', language: 'it');

    expect(transport.requests, hasLength(2));
  });
}
