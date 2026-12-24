// SPDX-License-Identifier: GPL-3.0-or-later

// Where the search of a stop starts from (F1.2), and the destinations of a
// trip while they change (F1.1). On a database in memory.

import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:itinerea/core/database/data_database.dart';
import 'package:itinerea/core/database/database_providers.dart';
import 'package:itinerea/core/models/ids.dart';
import 'package:itinerea/core/models/place.dart';
import 'package:itinerea/core/models/trip.dart';
import 'package:itinerea/features/trips/trip_list.dart';
import 'package:itinerea/features/trips/trip_plan.dart';
import 'package:itinerea/features/trips/trip_providers.dart';

PlaceSnapshot _at(String name, double lat, {int? extentKm}) => PlaceSnapshot(
  name: name,
  coordinates: Coordinates(lat: lat, lon: 135),
  extentKm: extentKm,
);

void main() {
  late ProviderContainer container;

  setUp(() {
    final database = DataDatabase(NativeDatabase.memory());
    container = ProviderContainer(
      overrides: [dataDatabaseProvider.overrideWith((ref) => database)],
    );
    addTearDown(database.close);
    addTearDown(container.dispose);
  });

  /// A trip of three days to [destinations].
  Future<(EntityId, List<EntityId>)> trip(
    List<PlaceSnapshot> destinations,
  ) async {
    final trips = await container.read(tripRepositoryProvider.future);
    final id = await trips.createTrip(
      TripDraft(
        type: SegmentType.itinerary,
        name: 'Giappone',
        destinations: destinations,
        dayCount: 3,
        timezone: 'Asia/Tokyo',
        currency: 'JPY',
      ),
    );
    return (id, [for (final day in await trips.days(id)) day.id]);
  }

  Future<void> addStop(EntityId trip, EntityId day, PlaceSnapshot? at) async {
    final stops = await container.read(stopRepositoryProvider.future);
    await stops.addStop(
      tripId: trip,
      dayId: day,
      name: at?.name ?? 'Pranzo',
      place: at,
    );
    container.invalidate(dayStopsProvider(day));
  }

  Future<String?> start(EntityId trip, EntityId day) async =>
      (await container.read(
        stopSearchStartProvider((tripId: trip, dayId: day)).future,
      ))?.name;

  Future<void> change(EntityId trip, DestinationsEdit edit) async {
    final provider = tripDestinationsProvider(trip);
    await container.read(provider.future);
    await container.read(provider.notifier).change(edit);
  }

  group('the search of a stop starts from', () {
    test('the day, then the days before, then the destination', () async {
      final (id, days) = await trip([_at('Tokyo', 35.6), _at('Osaka', 34.6)]);
      expect(await start(id, days[1]), 'Tokyo');

      // A stop of a later day says nothing about this one.
      await addStop(id, days[2], _at('Nara', 34.7));
      expect(await start(id, days[1]), 'Tokyo');

      await addStop(id, days[0], _at('Kinkaku-ji', 35));
      await addStop(id, days[0], _at('Gion', 35.01));
      await addStop(id, days[0], null);
      expect(await start(id, days[1]), 'Gion');

      await addStop(id, days[1], _at('Himeji', 34.8));
      expect(await start(id, days[1]), 'Himeji');
      expect(await start(id, days[0]), 'Gion');
    });

    test(
      'nowhere, in a trip without destinations or with names only',
      () async {
        final (id, days) = await trip(const []);
        expect(await start(id, days.first), isNull);

        await change(id, (_) => const [PlaceSnapshot(name: 'Casa di Aiko')]);
        expect(await start(id, days.first), isNull);
      },
    );

    test('the first destination with a position, whatever changes', () async {
      final tokyo = _at('Tokyo', 35.6, extentKm: 500);
      final kyoto = _at('Kyoto', 35, extentKm: 34);
      const home = PlaceSnapshot(name: 'Casa di Aiko');
      final (id, days) = await trip([home, tokyo, kyoto]);
      expect(await start(id, days.first), 'Tokyo', reason: 'a name is skipped');

      await change(id, (list) => [list[2], list[0], list[1]]);
      expect(await start(id, days.first), 'Kyoto', reason: 'order changed');

      await change(id, (list) => list.sublist(1));
      expect(await start(id, days.first), 'Tokyo', reason: 'first removed');

      await change(id, (_) => const []);
      expect(await start(id, days.first), isNull);
    });

    test('an area, when the destination is one', () async {
      final (id, days) = await trip([_at('Sardegna', 40.09, extentKm: 137)]);

      final from = await container.read(
        stopSearchStartProvider((tripId: id, dayId: days.first)).future,
      );

      expect(from!.extentKm, 137);
      expect(from.coordinates!.lat, 40.09);
    });
  });

  group('the destinations of a trip', () {
    List<String> names(List<PlaceSnapshot> places) => [
      for (final place in places) place.name,
    ];

    test('show a change at once, and keep every change', () async {
      final (id, _) = await trip([_at('Tokyo', 35.6)]);
      final provider = tripDestinationsProvider(id);
      await container.read(provider.future);
      final destinations = container.read(provider.notifier);

      // Two changes before the first is saved.
      final saved = Future.wait([
        destinations.change((list) => [...list, _at('Kyoto', 35)]),
        destinations.change((list) => [...list, _at('Osaka', 34.6)]),
      ]);
      expect(names(container.read(provider).requireValue), [
        'Tokyo',
        'Kyoto',
        'Osaka',
      ]);
      await saved;

      final stored = await container.read(tripProvider(id).future);
      expect(names(stored!.destinations), ['Tokyo', 'Kyoto', 'Osaka']);
    });

    test('undo the changes that cannot be saved, not the others', () async {
      final (id, _) = await trip([_at('Tokyo', 35.6), _at('Osaka', 34.6)]);
      final provider = tripDestinationsProvider(id);
      await container.read(provider.future);
      final destinations = container.read(provider.notifier);
      // Only a list without Kyoto cannot be saved.
      final database = await container.read(dataDatabaseProvider.future);
      await database.customStatement(
        'CREATE TRIGGER broken BEFORE INSERT ON operation_rows '
        "WHEN NEW.fields NOT LIKE '%Kyoto%' "
        "BEGIN SELECT RAISE(ABORT, 'disk full'); END",
      );

      final saved = await Future.wait([
        for (final change in <DestinationsEdit>[
          (list) => list.sublist(1),
          (list) => [...list, _at('Kyoto', 35)],
          (list) => const [],
          (list) => list.take(1).toList(),
          (list) => [...list, _at('Nara', 34.7)],
        ])
          destinations.change(change).onError((_, _) => false),
      ]);

      expect(saved, [false, true, false, false, true]);
      const expected = ['Tokyo', 'Osaka', 'Kyoto', 'Nara'];
      expect(names(container.read(provider).requireValue), expected);
      final stored = await container.read(tripProvider(id).future);
      expect(names(stored!.destinations), expected);
    });

    test('write nothing when there is nothing left to change', () async {
      final (id, _) = await trip([_at('Tokyo', 35.6)]);
      final provider = tripDestinationsProvider(id);
      await container.read(provider.future);
      final database = await container.read(dataDatabaseProvider.future);
      Future<int> operations() async =>
          (await database.select(database.operationRows).get()).length;
      final before = await operations();

      expect(
        await container.read(provider.notifier).change((list) => list),
        isFalse,
      );

      expect(await operations(), before);
    });
  });
}
