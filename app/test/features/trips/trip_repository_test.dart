// SPDX-License-Identifier: GPL-3.0-or-later

import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:itinerea/core/database/data_database.dart';
import 'package:itinerea/core/database/entity_store.dart';
import 'package:itinerea/core/models/entity_kinds.dart';
import 'package:itinerea/core/models/ids.dart';
import 'package:itinerea/core/models/place.dart';
import 'package:itinerea/core/models/route.dart';
import 'package:itinerea/core/models/time.dart';
import 'package:itinerea/core/models/trip.dart';
import 'package:itinerea/core/sync/fractional_index.dart';
import 'package:itinerea/features/day/day_schedule.dart';
import 'package:itinerea/features/day/stop_repository.dart';
import 'package:itinerea/features/trips/trip_plan.dart';
import 'package:itinerea/features/trips/trip_repository.dart';
import 'package:itinerea/features/trips/trip_today.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

void main() {
  late DataDatabase db;
  late EntityStore store;
  late TripRepository repository;

  final start = LocalDate(2026, 3, 12);

  setUp(() async {
    db = DataDatabase(NativeDatabase.memory());
    store = await EntityStore.open(db);
    repository = TripRepository(store);
  });

  tearDown(() => db.close());

  TripDraft draft({
    String name = 'Toscana in moto',
    int dayCount = 4,
    LocalDate? startDate,
    SegmentType type = SegmentType.itinerary,
    VehicleKind? vehicleKind,
  }) => TripDraft(
    type: type,
    vehicleKind: vehicleKind,
    name: name,
    destinations: const [
      PlaceSnapshot(
        name: 'Firenze',
        coordinates: Coordinates(lat: 43.7697955, lon: 11.2556404),
        extentKm: 9,
      ),
      PlaceSnapshot(name: 'Siena'),
    ],
    dayCount: dayCount,
    startDate: startDate,
    departure: 'Milano',
    timezone: 'Europe/Rome',
    currency: 'EUR',
  );

  /// Adds a stop to [day] at the end and returns the identifier of its slot.
  Future<EntityId> addStop(EntityId tripId, DaySummary day, String name) async {
    final existing = await store.list(EntityKinds.stopSlot, parentId: day.id);
    final keys = [
      for (final slot in existing) slot.fields['orderKey']! as String,
    ]..sort();
    final slot = EntityId.generate();
    await store.create(
      entity: EntityKinds.stopSlot,
      id: slot,
      tripId: tripId,
      fields: {
        'dayId': day.id.value,
        'orderKey': FractionalIndex.between(keys.lastOrNull, null),
      },
    );
    await store.create(
      entity: EntityKinds.stop,
      id: EntityId.generate(),
      tripId: tripId,
      fields: {'slotId': slot.value, 'name': name},
    );
    return slot;
  }

  Future<List<String>> stopNames(DaySummary day) async {
    final slots = await store.list(EntityKinds.stopSlot, parentId: day.id);
    slots.sort(
      (a, b) => FractionalIndex.compare(
        a.fields['orderKey']! as String,
        a.id.value,
        b.fields['orderKey']! as String,
        b.id.value,
      ),
    );
    return [
      for (final slot in slots)
        for (final stop in await store.list(
          EntityKinds.stop,
          parentId: slot.id,
        ))
          stop.fields['name']! as String,
    ];
  }

  group('destinations (F1.1)', () {
    // As the app wrote them before they came from a search.
    Future<EntityId> oldTrip(List<Object?> destinations) async {
      final id = await repository.createTrip(draft());
      await store.set(id, {'destinations': destinations});
      return id;
    }

    test('of a trip made before this change stay names, in order', () async {
      final id = await oldTrip([
        {'name': 'Firenze'},
        {'name': 'Siena'},
      ]);

      final places = (await repository.trip(id))!.destinations;

      expect(places.map((place) => place.toJson()), [
        {'name': 'Firenze'},
        {'name': 'Siena'},
      ]);
    });

    test('one that cannot be read shows its name and loses nothing', () async {
      const strange = {
        'name': 'Kyoto',
        'coordinates': 'somewhere',
        'extentKm': 'wide',
      };
      final id = await oldTrip([
        strange,
        {'coordinates': <String, Object?>{}},
        'text',
        {'name': 'Siena'},
      ]);

      final places = (await repository.trip(id))!.destinations;

      expect(places.map((place) => place.name), ['Kyoto', 'Siena']);
      expect(places.first.coordinates, isNull);
      expect(places.first.toJson(), strange, reason: 'written back as it was');
      expect((await repository.trips()).single.name, 'Toscana in moto');
    });

    test('changing them keeps what cannot even be shown', () async {
      const nameless = {
        'coordinates': {'lat': 35.0, 'lon': 135.7},
      };
      final id = await oldTrip([
        nameless,
        {'name': 'Firenze'},
        'text',
      ]);

      await repository.setDestinations(id, const [
        PlaceSnapshot(name: 'Siena'),
      ]);

      expect((await repository.trip(id))!.destinations.single.name, 'Siena');
      expect((await store.read(id))!.fields['destinations'], [
        {'name': 'Siena'},
        nameless,
        'text',
      ]);
    });

    test('changing them writes that field and nothing else', () async {
      final id = await repository.createTrip(
        draft(startDate: start, type: SegmentType.itinerary),
      );
      final day = (await repository.days(id)).first;
      await addStop(id, day, 'Uffizi');
      Future<Map<String, Object?>> everything() async => {
        for (final kind in const [
          EntityKinds.trip,
          EntityKinds.participant,
          EntityKinds.segment,
          EntityKinds.day,
          EntityKinds.stopSlot,
          EntityKinds.stop,
          EntityKinds.legSlot,
          EntityKinds.leg,
          EntityKinds.profile,
        ])
          for (final entity in await store.list(kind))
            entity.id.value: {...entity.fields}
              ..removeWhere(
                (field, _) => entity.id == id && field == 'destinations',
              ),
      };
      final before = await everything();
      final sent = (await store.pendingOperations()).length;

      await repository.setDestinations(id, const [
        PlaceSnapshot(name: 'Sardegna', extentKm: 137),
      ]);

      expect(await everything(), before);
      final trip = (await repository.trip(id))!;
      expect(trip.destinations.single.toJson(), {
        'name': 'Sardegna',
        'extentKm': 137,
      });
      expect(await store.pendingOperations(), hasLength(sent + 1));

      await repository.setDestinations(id, const []);
      expect((await repository.trip(id))!.destinations, isEmpty);
    });
  });

  group('creating a trip (F1.1)', () {
    test('creates the trip with its days, one segment and its owner', () async {
      final id = await repository.createTrip(
        draft(
          startDate: start,
          type: SegmentType.roadtrip,
          vehicleKind: VehicleKind.motorbike,
        ),
      );

      final trip = (await repository.trip(id))!;
      final days = await repository.days(id);
      final segments = await repository.segments(id);
      final owners = await store.list(EntityKinds.participant, tripId: id);

      expect(trip.name, 'Toscana in moto');
      expect(trip.destinations.map((place) => place.name), [
        'Firenze',
        'Siena',
      ]);
      expect(trip.destinations.first.coordinates!.lat, 43.7697955);
      expect(trip.destinations.first.extentKm, 9);
      expect(trip.destinations.last.coordinates, isNull);
      expect(trip.startDate, start);
      expect(trip.endDate, LocalDate(2026, 3, 15));
      expect(days.map((day) => (day.index, day.date)), [
        (1, LocalDate(2026, 3, 12)),
        (2, LocalDate(2026, 3, 13)),
        (3, LocalDate(2026, 3, 14)),
        (4, LocalDate(2026, 3, 15)),
      ]);
      expect(segments.single.type, SegmentType.roadtrip);
      expect(segments.single.vehicleKind, VehicleKind.motorbike);
      expect(segments.single.startDayIndex, 1);
      expect(owners.single.fields['role'], 'owner');
    });

    test('a trip without dates has numbered days without dates', () async {
      final id = await repository.createTrip(draft(dayCount: 3));

      final trip = (await repository.trip(id))!;
      final days = await repository.days(id);

      expect(trip.startDate, isNull);
      expect(trip.endDate, isNull);
      expect(days.map((day) => day.index), [1, 2, 3]);
      expect(days.every((day) => day.date == null), isTrue);
    });

    test(
      'stores the time zone of the device together with its origin',
      () async {
        final id = await repository.createTrip(draft());

        final trip = (await repository.trip(id))!;
        final days = await repository.days(id);

        expect(trip.timezone, 'Europe/Rome');
        expect(trip.timezoneSource, TimezoneSource.device);
        expect(days.every((day) => day.timezone == 'Europe/Rome'), isTrue);
        expect(
          days.every((day) => day.timezoneSource == TimezoneSource.device),
          isTrue,
        );
      },
    );

    test('refuses a trip without a name and writes nothing', () async {
      expect(
        () => repository.createTrip(draft(name: ' ')),
        throwsArgumentError,
      );

      expect(await repository.trips(), isEmpty);
      expect(await store.pendingOperations(), isEmpty);
    });

    test('uses one local profile for every trip, with no account', () async {
      final first = await repository.createTrip(draft(name: 'A'));
      final second = await repository.createTrip(draft(name: 'B'));

      final profiles = await store.list(EntityKinds.profile);
      final owners = [
        ...await store.list(EntityKinds.participant, tripId: first),
        ...await store.list(EntityKinds.participant, tripId: second),
      ];

      expect(profiles, hasLength(1));
      expect(profiles.single.tripId, isNull, reason: 'personal data');
      expect(owners.map((owner) => owner.fields['profileId']).toSet(), {
        profiles.single.id.value,
      });
    });

    test('lists trips by name', () async {
      await repository.createTrip(draft(name: 'toscana'));
      await repository.createTrip(draft(name: 'Giappone'));

      expect((await repository.trips()).map((trip) => trip.name), [
        'Giappone',
        'toscana',
      ]);
    });

    test(
      'every operation of a trip belongs to the space of that trip',
      () async {
        final id = await repository.createTrip(draft(dayCount: 2));

        final ofTrip = await store.pendingOperations(space: id.value);
        final personal = await store.pendingOperations(
          space: EntityStore.personalSpace,
        );

        // Trip, owner, segment and two days; the profile is personal data.
        expect(ofTrip, hasLength(5));
        expect(personal.map((operation) => operation.entity), ['Profile']);
      },
    );
  });

  group('changing the dates (F1.1)', () {
    test('giving dates to a trip keeps every stop in its day', () async {
      final id = await repository.createTrip(draft(dayCount: 3));
      var days = await repository.days(id);
      await addStop(id, days[0], 'Uffizi');
      await addStop(id, days[2], 'Siena');

      await repository.changeDates(id, startDate: start, dayCount: 3);

      days = await repository.days(id);
      expect(days.map((day) => day.date), [
        LocalDate(2026, 3, 12),
        LocalDate(2026, 3, 13),
        LocalDate(2026, 3, 14),
      ]);
      expect(await stopNames(days[0]), ['Uffizi']);
      expect(await stopNames(days[2]), ['Siena']);
      expect((await repository.trip(id))!.endDate, LocalDate(2026, 3, 14));
    });

    test('a longer trip gets new empty days at the end', () async {
      final id = await repository.createTrip(
        draft(startDate: start, dayCount: 2),
      );

      await repository.changeDates(id, startDate: start, dayCount: 4);

      final days = await repository.days(id);
      expect(days.map((day) => day.index), [1, 2, 3, 4]);
      expect(days.last.date, LocalDate(2026, 3, 15));
      expect(days.last.timezone, 'Europe/Rome');
      expect((await repository.trip(id))!.dayCount, 4);
    });

    test(
      'removing days with stops is refused until the user chooses',
      () async {
        final id = await repository.createTrip(
          draft(startDate: start, dayCount: 3),
        );
        final days = await repository.days(id);
        await addStop(id, days[2], 'Siena');

        final plan = await repository.planDateChange(
          id,
          startDate: start,
          dayCount: 2,
        );
        expect(plan.needsDecision, isTrue);
        expect(plan.stopsInRemovedDays, 1);
        await expectLater(
          repository.changeDates(id, startDate: start, dayCount: 2),
          throwsStateError,
        );

        // Nothing changed.
        expect(await repository.days(id), hasLength(3));
        expect((await repository.trip(id))!.dayCount, 3);
      },
    );

    test(
      '"move": the stops of removed days go to the end of the last day',
      () async {
        final id = await repository.createTrip(
          draft(startDate: start, dayCount: 4),
        );
        var days = await repository.days(id);
        await addStop(id, days[1], 'Duomo');
        await addStop(id, days[2], 'San Gimignano');
        await addStop(id, days[2], 'Volterra');
        await addStop(id, days[3], 'Siena');

        await repository.changeDates(
          id,
          startDate: start,
          dayCount: 2,
          removedStops: RemovedStopsChoice.moveToLastDay,
        );

        days = await repository.days(id);
        expect(days, hasLength(2));
        expect(await stopNames(days[1]), [
          'Duomo',
          'San Gimignano',
          'Volterra',
          'Siena',
        ]);
      },
    );

    test('"delete": the stops of removed days go with their days', () async {
      final id = await repository.createTrip(
        draft(startDate: start, dayCount: 3),
      );
      var days = await repository.days(id);
      await addStop(id, days[0], 'Uffizi');
      final removedSlot = await addStop(id, days[2], 'Siena');

      await repository.changeDates(
        id,
        startDate: start,
        dayCount: 2,
        removedStops: RemovedStopsChoice.delete,
      );

      days = await repository.days(id);
      expect(days, hasLength(2));
      expect(await stopNames(days[0]), ['Uffizi']);
      expect((await store.read(removedSlot))!.isDeleted, isTrue);
      expect(await store.list(EntityKinds.stop, tripId: id), hasLength(1));
    });

    test('a segment that started in a removed day is removed too', () async {
      final id = await repository.createTrip(
        draft(startDate: start, dayCount: 5),
      );
      await repository.changeTypeFromDay(
        id,
        dayIndex: 4,
        type: SegmentType.roadtrip,
        vehicleKind: VehicleKind.car,
      );

      await repository.changeDates(id, startDate: start, dayCount: 3);

      expect((await repository.segments(id)).map((s) => s.startDayIndex), [1]);
    });

    // The dates are written out: the code that counts them cannot be both the
    // thing tested and the answer.
    for (final (name, dates) in [
      (
        '29 February of a leap year',
        '2028-02-27 2028-02-28 2028-02-29 2028-03-01 2028-03-02',
      ),
      (
        '28 February of another year',
        '2027-02-26 2027-02-27 2027-02-28 2027-03-01 2027-03-02',
      ),
      (
        'the start of summer time in Italy',
        '2027-03-26 2027-03-27 2027-03-28 2027-03-29 2027-03-30',
      ),
      (
        'the end of summer time in Italy',
        '2027-10-29 2027-10-30 2027-10-31 2027-11-01 2027-11-02',
      ),
      ('New Year', '2026-12-30 2026-12-31 2027-01-01 2027-01-02 2027-01-03'),
    ]) {
      test('no day twice or missing across $name', () async {
        final expected = dates.split(' ');
        final [first, _, _, _, last] = [
          for (final date in expected) LocalDate.parse(date),
        ];
        // As the two dates chosen in the calendar give it.
        final count = TripDays.countBetween(first, last);
        expect(count, 5);
        Future<void> expectDays(EntityId id) async {
          final days = await repository.days(id);
          expect([for (final day in days) day.date!.toIso()], expected);
          expect([for (final day in days) day.index], [1, 2, 3, 4, 5]);
          expect((await repository.trip(id))!.endDate, last);
          expect((await store.read(id))!.fields['endDate'], expected.last);
          // As the app writes them, through a local midnight.
          for (final day in days) {
            expect(LocalDate.of(day.date!.toDateTime()), day.date);
          }
        }

        final created = await repository.createTrip(
          draft(startDate: first, dayCount: count),
        );
        await expectDays(created);

        final moved = await repository.createTrip(
          draft(startDate: LocalDate(2027, 6, 1), dayCount: count),
        );
        await repository.changeDates(moved, startDate: first, dayCount: count);
        await expectDays(moved);

        // Shorter, then longer again: the end crosses the day in question.
        await repository.changeDates(moved, startDate: first, dayCount: 2);
        await repository.changeDates(moved, startDate: first, dayCount: count);
        await expectDays(moved);

        final dated = await repository.createTrip(draft(dayCount: count));
        await repository.changeDates(dated, startDate: first, dayCount: count);
        await expectDays(dated);
      });
    }

    // The CI runs this file in Italy too: in UTC, days counted on local times
    // would pass. Without that time zone the step would prove nothing.
    if (Platform.environment['TZ'] == 'Europe/Rome') {
      test('the device is in the time zone asked for', () {
        expect(DateTime(2027).timeZoneOffset, const Duration(hours: 1));
        expect(DateTime(2027, 7).timeZoneOffset, const Duration(hours: 2));
      });
    }

    test('a refused change leaves the trip exactly as it was', () async {
      final id = await repository.createTrip(
        draft(startDate: start, dayCount: 3),
      );
      final before = await store.pendingOperations();

      await expectLater(
        repository.changeDates(id, startDate: start, dayCount: 0),
        throwsArgumentError,
      );

      expect(await store.pendingOperations(), hasLength(before.length));
    });
  });

  group('kind of trip from a day on (FL8)', () {
    test(
      'a mixed trip shows roadtrip functions only in roadtrip days',
      () async {
        final id = await repository.createTrip(draft(dayCount: 6));

        await repository.changeTypeFromDay(
          id,
          dayIndex: 5,
          type: SegmentType.roadtrip,
          vehicleKind: VehicleKind.motorbike,
        );

        final segments = await repository.segments(id);
        expect(segments.map((s) => (s.startDayIndex, s.type)), [
          (1, SegmentType.itinerary),
          (5, SegmentType.roadtrip),
        ]);
        expect(
          [
            for (var day = 1; day <= 6; day++)
              Segments.isRoadtripDay(segments, day),
          ],
          [false, false, false, false, true, true],
        );
      },
    );

    test(
      'putting the previous kind back leaves one segment, as before',
      () async {
        final id = await repository.createTrip(draft(dayCount: 6));
        await repository.changeTypeFromDay(
          id,
          dayIndex: 5,
          type: SegmentType.roadtrip,
          vehicleKind: VehicleKind.car,
        );

        await repository.changeTypeFromDay(
          id,
          dayIndex: 5,
          type: SegmentType.itinerary,
        );

        final segments = await repository.segments(id);
        expect(segments.map((s) => (s.startDayIndex, s.type)), [
          (1, SegmentType.itinerary),
        ]);
      },
    );
  });

  group('time zone (PRD 8.3)', () {
    test(
      'a zone chosen for the trip reaches the days that had the device one',
      () async {
        final id = await repository.createTrip(draft(dayCount: 3));
        final dayTwo = (await repository.days(id))[1];
        await repository.setDayTimezone(dayTwo.id, 'Asia/Tokyo');

        await repository.setTripTimezone(id, 'Europe/Dublin');

        final trip = (await repository.trip(id))!;
        final days = await repository.days(id);
        expect(trip.timezone, 'Europe/Dublin');
        expect(trip.timezoneSource, TimezoneSource.user);
        expect(days.map((day) => day.timezone), [
          'Europe/Dublin',
          'Asia/Tokyo',
          'Europe/Dublin',
        ]);
        expect(
          days.every((day) => day.timezoneSource == TimezoneSource.user),
          isTrue,
        );
      },
    );

    test(
      'a day can start at its own time; the others keep the default',
      () async {
        final id = await repository.createTrip(draft(dayCount: 2));
        final first = (await repository.days(id)).first;

        await repository.setDayStart(first.id, const LocalTime(7, 30));

        final days = await repository.days(id);
        expect(days.first.startTime, const LocalTime(7, 30));
        expect(days.last.startTime, isNull);
      },
    );

    test('three zones in one trip, across the changes of summer time: each '
        'day keeps its date and its times in its own zone', () async {
      tzdata.initializeTimeZones();
      final stops = StopRepository(store);
      final id = await repository.createTrip(
        draft(startDate: LocalDate(2027, 3, 26), dayCount: 6),
      );
      for (final day in await repository.days(id)) {
        if (day.index >= 4) {
          await repository.setDayTimezone(
            day.id,
            day.index == 6 ? 'Asia/Tokyo' : 'Europe/Istanbul',
          );
        }
        // One stop from the start of the day, at 9:00, and one at 20:30.
        await stops.addStop(tripId: id, dayId: day.id, name: 'Morning');
        await stops.addStop(tripId: id, dayId: day.id, name: 'Evening');
        final evening = (await stops.stopsOfDay(day.id)).last;
        await stops.setStartTime(evening.stopId, const LocalTime(20, 30));
      }

      /// The day, its zone and when its two stops are, in UTC.
      Future<List<String>> days() async => [
        for (final day in await repository.days(id))
          [
            day.date!.toIso(),
            day.timezone,
            for (final stop in scheduleDay(
              stops: await stops.stopsOfDay(day.id),
              date: day.date,
              dayStart: day.startTime,
              segment: (await repository.segments(id)).single,
            ))
              tz.TZDateTime(
                tz.getLocation(day.timezone),
                day.date!.year,
                day.date!.month,
                day.date!.day,
                stop.start! ~/ 60,
                stop.start! % 60,
              ).toUtc().toIso8601String().substring(5, 16),
          ].join(' '),
      ];

      // Written out by hand: Italy changes on 28 March and on 31 October,
      // Turkey and Japan never do.
      expect(await days(), [
        '2027-03-26 Europe/Rome 03-26T08:00 03-26T19:30',
        '2027-03-27 Europe/Rome 03-27T08:00 03-27T19:30',
        '2027-03-28 Europe/Rome 03-28T07:00 03-28T18:30',
        '2027-03-29 Europe/Istanbul 03-29T06:00 03-29T17:30',
        '2027-03-30 Europe/Istanbul 03-30T06:00 03-30T17:30',
        '2027-03-31 Asia/Tokyo 03-31T00:00 03-31T11:30',
      ]);

      await repository.changeDates(
        id,
        startDate: LocalDate(2027, 10, 29),
        dayCount: 6,
      );
      expect(await days(), [
        '2027-10-29 Europe/Rome 10-29T07:00 10-29T18:30',
        '2027-10-30 Europe/Rome 10-30T07:00 10-30T18:30',
        '2027-10-31 Europe/Rome 10-31T08:00 10-31T19:30',
        '2027-11-01 Europe/Istanbul 11-01T06:00 11-01T17:30',
        '2027-11-02 Europe/Istanbul 11-02T06:00 11-02T17:30',
        '2027-11-03 Asia/Tokyo 11-03T00:00 11-03T11:30',
      ]);
    });

    test('days added later take the zone of the trip and its origin', () async {
      final id = await repository.createTrip(draft(dayCount: 1));
      await repository.setTripTimezone(id, 'Europe/Dublin');

      await repository.changeDates(id, startDate: null, dayCount: 2);

      final added = (await repository.days(id)).last;
      expect(added.timezone, 'Europe/Dublin');
      expect(added.timezoneSource, TimezoneSource.user);
    });
  });

  test('the route preferences of a trip are saved and read; without them, '
      'or unreadable, the defaults (F1.5)', () async {
    final id = await repository.createTrip(draft());
    expect((await repository.trip(id))!.routeProfile, const RouteProfile());

    await repository.setRouteProfile(
      id,
      const RouteProfile(avoidHighways: true, avoidFerries: true),
    );
    expect(
      (await repository.trip(id))!.routeProfile,
      const RouteProfile(avoidHighways: true, avoidFerries: true),
    );

    await store.set(id, {
      'defaultRouteProfile': {'preference': 'boring'},
    });
    expect((await repository.trip(id))!.routeProfile, const RouteProfile());
  });

  group('where a trip stands today', () {
    final trip = TripSummary(
      id: EntityId.generate(),
      name: 'Toscana',
      startDate: LocalDate(2026, 3, 12),
      dayCount: 4,
    );

    // At noon of [day] in March 2026.
    TripPhase? phaseOn(TripSummary trip, int day) => trip
        .at(
          DateTime(2026, 3, day, 12).toUtc(),
          phoneDate: LocalDate(2026, 3, day),
        )
        ?.phase;

    test('upcoming, current on its first and last day, then past', () {
      expect(phaseOn(trip, 11), TripPhase.upcoming);
      expect(phaseOn(trip, 12), TripPhase.current);
      expect(phaseOn(trip, 15), TripPhase.current);
      expect(phaseOn(trip, 16), TripPhase.past);
    });

    for (final broken in <Map<String, Object?>>[
      {'timezone': null},
      {'timezone': 7},
      {'index': null},
      {'index': 'two'},
    ]) {
      test('a day that cannot be read counts in the zone of the trip, and '
          'the others in their own: $broken', () async {
        final id = await repository.createTrip(
          draft(dayCount: 3, startDate: start),
        );
        final days = await repository.days(id);
        await repository.setDayTimezone(days[1].id, 'Asia/Tokyo');
        await repository.setDayTimezone(days[2].id, 'Pacific/Honolulu');
        await store.set(days[1].id, broken);

        for (final trip in [
          (await repository.trip(id))!,
          (await repository.trips()).single,
        ]) {
          int? dayAt(DateTime now) =>
              trip.at(now, phoneDate: LocalDate(2026, 3, 1))?.day;

          // The 12th in Rome, the 13th in Tokyo: not yet the second day.
          expect(dayAt(DateTime.utc(2026, 3, 12, 18)), 1);
          expect(dayAt(DateTime.utc(2026, 3, 13, 12)), 2);
          // The 15th in Rome, still the 14th in Honolulu.
          expect(dayAt(DateTime.utc(2026, 3, 15, 5)), 3);
        }
      });
    }

    test('a trip without dates has no phase', () {
      final undated = TripSummary(id: EntityId.generate(), name: 'Someday');

      expect(phaseOn(undated, 12), isNull);
    });
  });
}
