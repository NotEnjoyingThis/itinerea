// SPDX-License-Identifier: GPL-3.0-or-later

// Legs between the stops of a day (F1.4): which ones exist, what is saved
// about them and when it comes back.

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:itinerea/core/database/data_database.dart';
import 'package:itinerea/core/database/entity_store.dart';
import 'package:itinerea/core/models/entity_kinds.dart';
import 'package:itinerea/core/models/ids.dart';
import 'package:itinerea/core/models/place.dart';
import 'package:itinerea/core/models/route.dart';
import 'package:itinerea/core/models/stop.dart';
import 'package:itinerea/core/models/time.dart';
import 'package:itinerea/core/models/trip.dart';
import 'package:itinerea/features/day/leg_repository.dart';
import 'package:itinerea/features/day/stop_repository.dart';
import 'package:itinerea/features/trips/trip_plan.dart';
import 'package:itinerea/features/trips/trip_repository.dart';

import '../../core/sync/simulated_devices.dart';

const _uffizi = PlaceSnapshot(
  name: 'Uffizi',
  osmId: 'W477279033',
  coordinates: Coordinates(lat: 43.76783, lon: 11.25529),
);
const _duomo = PlaceSnapshot(
  name: 'Duomo',
  osmId: 'W24392785',
  coordinates: Coordinates(lat: 43.77311, lon: 11.25598),
);
const _pisa = PlaceSnapshot(
  name: 'Piazza dei Miracoli',
  osmId: 'W118475541',
  coordinates: Coordinates(lat: 43.72284, lon: 10.39659),
);

final _itinerary = SegmentInfo(
  id: EntityId.generate(),
  type: SegmentType.itinerary,
  startDayIndex: 0,
);
final _byCar = SegmentInfo(
  id: EntityId.generate(),
  type: SegmentType.roadtrip,
  startDayIndex: 0,
  vehicleKind: VehicleKind.car,
);
final _byMotorbike = SegmentInfo(
  id: EntityId.generate(),
  type: SegmentType.roadtrip,
  startDayIndex: 0,
  vehicleKind: VehicleKind.motorbike,
);

void main() {
  late DataDatabase db;
  late EntityStore store;
  late StopRepository stops;
  late LegRepository legs;
  final trip = EntityId.generate();
  final day = EntityId.generate();

  setUp(() async {
    db = DataDatabase(NativeDatabase.memory());
    store = await EntityStore.open(db);
    stops = StopRepository(store);
    legs = LegRepository(store);
  });

  tearDown(() => db.close());

  Future<EntityId> add(String name, {PlaceSnapshot? place}) =>
      stops.addStop(tripId: trip, dayId: day, name: name, place: place);

  Future<List<DayLeg>> legsOfDay() async =>
      legs.legsOfDay(day, await stops.stopsOfDay(day));

  /// The leg that starts at the stop named [from].
  Future<DayLeg> legFrom(String from) async =>
      (await legsOfDay()).firstWhere((leg) => leg.from.name == from);

  Future<void> move(EntityId slot, int toIndex) =>
      stops.moveStop(slot, toDayId: day, toIndex: toIndex);

  Future<void> setDuration(DayLeg leg, int minutes, {LegMode? mode}) =>
      legs.setDuration(
        tripId: trip,
        dayId: day,
        leg: leg,
        mode: mode ?? leg.modeIn(_itinerary)!,
        minutes: minutes,
      );

  Future<DayLeg?> setMode(DayLeg leg, LegMode mode) =>
      legs.setMode(tripId: trip, dayId: day, leg: leg, mode: mode);

  group('legs of a day', () {
    test('one between each pair of neighbouring stops, in order', () async {
      await add('Uffizi');
      await add('Pranzo');
      await add('Duomo');

      final found = await legsOfDay();

      expect(
        [for (final leg in found) '${leg.from.name}>${leg.to.name}'],
        ['Uffizi>Pranzo', 'Pranzo>Duomo'],
      );
      expect(found.map((leg) => leg.legId), everyElement(isNull));
    });

    test('none with fewer than two stops', () async {
      expect(await legsOfDay(), isEmpty);
      await add('Uffizi');
      expect(await legsOfDay(), isEmpty);
    });

    test('a leg with no data is not saved', () async {
      await add('Uffizi');
      await add('Duomo');

      await legsOfDay();

      final leg = await legFrom('Uffizi');
      expect(leg.legId, isNull);
      expect(leg.chosenMode, isNull);
      expect(leg.durationMin, isNull);
    });
  });

  group('a saved leg', () {
    test('follows the stops it links, wherever they move', () async {
      await add('Uffizi');
      final pranzo = await add('Pranzo');
      await add('Duomo');
      await setDuration(await legFrom('Uffizi'), 15);

      await move(pranzo, 2);
      expect(
        [for (final leg in await legsOfDay()) leg.durationMin],
        [null, null],
      );

      await move(pranzo, 1);
      expect((await legFrom('Uffizi')).durationMin, 15);
    });

    test('is used again only in the same direction', () async {
      final uffizi = await add('Uffizi');
      await add('Duomo');
      await setDuration(await legFrom('Uffizi'), 15);

      await move(uffizi, 1);
      final back = await legFrom('Duomo');

      expect(back.to.name, 'Uffizi');
      expect(back.durationMin, isNull);
      expect(back.legId, isNull);
    });

    test('comes back with a deleted stop that is restored', () async {
      await add('Uffizi');
      final pranzo = await add('Pranzo');
      await add('Duomo');
      await setDuration(await legFrom('Uffizi'), 10);
      await setDuration(await legFrom('Pranzo'), 20);

      await stops.deleteStop(pranzo);
      expect((await legFrom('Uffizi')).durationMin, isNull);

      await stops.restoreStop(pranzo);
      expect([for (final leg in await legsOfDay()) leg.durationMin], [10, 20]);
    });

    test('a second change does not save the leg twice', () async {
      await add('Uffizi');
      await add('Duomo');
      await setDuration(await legFrom('Uffizi'), 15);
      final first = (await legFrom('Uffizi')).legId;

      await setDuration(await legFrom('Uffizi'), 25);

      final leg = await legFrom('Uffizi');
      expect(leg.legId, first);
      expect(leg.durationMin, 25);
    });
  });

  group('the means of a leg', () {
    test('follows the segment while nobody chooses it', () async {
      await add('Uffizi');
      await add('Duomo');
      final leg = await legFrom('Uffizi');

      expect(leg.modeIn(_itinerary), LegMode.walk);
      expect(leg.modeIn(_byCar), LegMode.car);
      expect(leg.modeIn(_byMotorbike), LegMode.motorbike);
    });

    test('once chosen, stays in any segment', () async {
      await add('Uffizi');
      await add('Duomo');

      await setMode(await legFrom('Uffizi'), LegMode.bike);

      final leg = await legFrom('Uffizi');
      expect(leg.modeIn(_itinerary), LegMode.bike);
      expect(leg.modeIn(_byCar), LegMode.bike);
      expect(leg.defaultModeIn(_byCar), LegMode.car);
    });

    test('in an itinerary is on foot up to 3 km in a straight line', () async {
      await add('Uffizi', place: _uffizi);
      await add('Duomo', place: _duomo);

      expect((await legFrom('Uffizi')).modeIn(_itinerary), LegMode.walk);
    });

    test('in an itinerary is to be chosen beyond 3 km', () async {
      await add('Uffizi', place: _uffizi);
      await add('Pisa', place: _pisa);

      final leg = await legFrom('Uffizi');
      expect(leg.modeIn(_itinerary), isNull);
      expect(leg.modeIn(_byCar), LegMode.car);
    });

    test('in an itinerary is on foot when a stop has no coordinates', () async {
      await add('Uffizi', place: _uffizi);
      await add('Pranzo');
      await add('Pisa', place: _pisa);

      expect(
        [for (final leg in await legsOfDay()) leg.modeIn(_itinerary)],
        [LegMode.walk, LegMode.walk],
      );
    });

    test('is kept by a duration entered by hand', () async {
      await add('Uffizi');
      await add('Duomo');

      await setDuration(await legFrom('Uffizi'), 30, mode: LegMode.car);

      final leg = await legFrom('Uffizi');
      expect(leg.chosenMode, LegMode.car);
      expect(leg.modeIn(_byMotorbike), LegMode.car);
    });
  });

  group('a duration entered by hand', () {
    test('without the stops it was entered for is to be checked', () async {
      await add('Uffizi');
      await add('Duomo');
      await setDuration(await legFrom('Uffizi'), 15, mode: LegMode.walk);
      // As data from elsewhere may leave it.
      await store.set((await legFrom('Uffizi')).legId!, {'manualFor': null});

      final leg = await legFrom('Uffizi');
      expect(leg.durationMin, 15);
      expect(leg.manualDuration, ManualDuration.toCheck);
    });

    test('goes from 0 to 24 hours', () async {
      await add('Uffizi');
      await add('Duomo');
      final leg = await legFrom('Uffizi');

      for (final wrong in [-1, 24 * 60 + 1]) {
        await expectLater(setDuration(leg, wrong), throwsArgumentError);
      }
      await setDuration(leg, 0);
      expect((await legFrom('Uffizi')).durationMin, 0);
      await setDuration(await legFrom('Uffizi'), 24 * 60);
      expect((await legFrom('Uffizi')).durationMin, 24 * 60);
    });

    test('is valid for the stops it was written for', () async {
      await add('Uffizi', place: _uffizi);
      await add('Duomo', place: _duomo);

      await setDuration(await legFrom('Uffizi'), 15);

      final leg = await legFrom('Uffizi');
      expect(leg.manual, isTrue);
      expect(leg.manualDuration, ManualDuration.valid);
    });

    test('can be removed, and the means stays', () async {
      await add('Uffizi');
      await add('Duomo');
      await setDuration(await legFrom('Uffizi'), 15, mode: LegMode.taxi);

      await legs.clearDuration(await legFrom('Uffizi'));

      final leg = await legFrom('Uffizi');
      expect(leg.durationMin, isNull);
      expect(leg.manualDuration, ManualDuration.none);
      expect(leg.chosenMode, LegMode.taxi);
    });

    group('is to be checked', () {
      test('after another plan of a stop is put in use, and valid again '
          'with the plan of before', () async {
        await add('Uffizi', place: _uffizi);
        final duomo = await add('Duomo', place: _duomo);
        await setDuration(await legFrom('Uffizi'), 15);
        await stops.addPlan(
          tripId: trip,
          slotId: duomo,
          name: 'Bargello',
          place: _pisa,
        );

        await stops.setActivePlan(duomo, Plan.b);
        final changed = await legFrom('Uffizi');
        expect(changed.manualDuration, ManualDuration.toCheck);
        expect(changed.durationMin, 15, reason: 'it still counts');

        await stops.setActivePlan(duomo, Plan.a);
        expect((await legFrom('Uffizi')).manualDuration, ManualDuration.valid);
      });

      test(
        'after "Find the place" of a free stop, until it is confirmed',
        () async {
          await add('Uffizi', place: _uffizi);
          await add('Pranzo');
          await setDuration(await legFrom('Uffizi'), 10);
          final pranzo = (await legFrom('Uffizi')).to;

          await stops.setPlace(pranzo.stopId, _duomo);
          final changed = await legFrom('Uffizi');
          expect(changed.manualDuration, ManualDuration.toCheck);

          await legs.confirmDuration(changed);
          final confirmed = await legFrom('Uffizi');
          expect(confirmed.manualDuration, ManualDuration.valid);
          expect(confirmed.durationMin, 10);
        },
      );

      test('until a new duration is entered', () async {
        await add('Uffizi', place: _uffizi);
        final duomo = await add('Duomo', place: _duomo);
        await setDuration(await legFrom('Uffizi'), 15);
        await stops.addPlan(tripId: trip, slotId: duomo, name: 'Bargello');
        await stops.setActivePlan(duomo, Plan.b);

        await setDuration(await legFrom('Uffizi'), 12);

        final leg = await legFrom('Uffizi');
        expect(leg.manualDuration, ManualDuration.valid);
        expect(leg.durationMin, 12);
      });

      test('the departure of a leg does not change it', () async {
        await add('Uffizi');
        await add('Duomo');
        await setDuration(await legFrom('Uffizi'), 15, mode: LegMode.bus);

        await legs.setDepartureTime(
          await legFrom('Uffizi'),
          const LocalTime(10, 30),
        );

        expect((await legFrom('Uffizi')).manualDuration, ManualDuration.valid);
      });
    });
  });

  group('changing the means', () {
    test('removes the duration entered by hand, and "Restore" puts the '
        'leg back as it was', () async {
      await add('Uffizi');
      await add('Duomo');
      await setDuration(await legFrom('Uffizi'), 40, mode: LegMode.train);
      await legs.setDepartureTime(
        await legFrom('Uffizi'),
        const LocalTime(10, 30),
      );

      final previous = await setMode(await legFrom('Uffizi'), LegMode.bus);

      final changed = await legFrom('Uffizi');
      expect(changed.chosenMode, LegMode.bus);
      expect(changed.durationMin, isNull);
      expect(changed.manual, isFalse);
      expect(changed.departureTime, const LocalTime(10, 30));
      expect(previous, isNotNull);

      await legs.restore(tripId: trip, dayId: day, previous: previous!);

      final restored = await legFrom('Uffizi');
      expect(restored.chosenMode, LegMode.train);
      expect(restored.durationMin, 40);
      expect(restored.manualDuration, ManualDuration.valid);
      expect(restored.departureTime, const LocalTime(10, 30));
    });

    test('to a means without a timetable removes the departure', () async {
      await add('Uffizi');
      await add('Duomo');
      await setMode(await legFrom('Uffizi'), LegMode.ferry);
      await legs.setDepartureTime(
        await legFrom('Uffizi'),
        const LocalTime(8, 15),
      );

      final previous = await setMode(await legFrom('Uffizi'), LegMode.taxi);

      expect((await legFrom('Uffizi')).departureTime, isNull);
      expect(previous?.departureTime, const LocalTime(8, 15));
    });

    test('also removes a departure saved after the leg was read', () async {
      await add('Uffizi');
      await add('Duomo');
      await setMode(await legFrom('Uffizi'), LegMode.bus);
      final read = await legFrom('Uffizi');
      await legs.setDepartureTime(read, const LocalTime(9, 0));

      await setMode(read, LegMode.car);

      expect((await legFrom('Uffizi')).departureTime, isNull);
    });

    test(
      'offers to restore a departure saved after the leg was read',
      () async {
        await add('Uffizi');
        await add('Duomo');
        await setMode(await legFrom('Uffizi'), LegMode.bus);
        final read = await legFrom('Uffizi');
        await legs.setDepartureTime(read, const LocalTime(9, 0));

        final previous = await setMode(read, LegMode.car);
        expect(previous?.departureTime, const LocalTime(9, 0));
        await legs.restore(tripId: trip, dayId: day, previous: previous!);

        final restored = await legFrom('Uffizi');
        expect(restored.chosenMode, LegMode.bus);
        expect(restored.departureTime, const LocalTime(9, 0));
      },
    );

    test('with nothing entered by hand has nothing to restore', () async {
      await add('Uffizi');
      await add('Duomo');

      expect(await setMode(await legFrom('Uffizi'), LegMode.bike), isNull);
      expect(await setMode(await legFrom('Uffizi'), LegMode.walk), isNull);
    });

    test('to the same means changes nothing', () async {
      await add('Uffizi');
      await add('Duomo');
      await setDuration(await legFrom('Uffizi'), 15, mode: LegMode.walk);

      expect(await setMode(await legFrom('Uffizi'), LegMode.walk), isNull);
      expect((await legFrom('Uffizi')).durationMin, 15);
    });

    test('"Restore" of a leg that was not saved leaves it as it was', () async {
      await add('Uffizi');
      await add('Duomo');
      final before = await legFrom('Uffizi');

      await setMode(before, LegMode.car);
      await legs.restore(tripId: trip, dayId: day, previous: before);

      final restored = await legFrom('Uffizi');
      expect(restored.chosenMode, isNull);
      expect(restored.modeIn(_itinerary), LegMode.walk);
    });
  });

  group('the departure', () {
    test('only a means with a timetable has one', () async {
      await add('Uffizi');
      await add('Duomo');

      expect(
        () => legs.setDepartureTime(
          DayLeg(from: _stop('a'), to: _stop('b')),
          const LocalTime(9, 0),
        ),
        throwsStateError,
      );
      await setMode(await legFrom('Uffizi'), LegMode.walk);
      await expectLater(
        legs.setDepartureTime(await legFrom('Uffizi'), const LocalTime(9, 0)),
        throwsStateError,
      );

      for (final mode in LegMode.values) {
        expect(mode.hasTimetable, switch (mode) {
          LegMode.walk ||
          LegMode.car ||
          LegMode.motorbike ||
          LegMode.bike ||
          LegMode.taxi => isFalse,
          _ => isTrue,
        }, reason: mode.name);
      }
    });

    test('is refused if the means changed since the leg was read', () async {
      await add('Uffizi');
      await add('Duomo');
      await setMode(await legFrom('Uffizi'), LegMode.train);
      final read = await legFrom('Uffizi');
      await setMode(read, LegMode.car);

      await expectLater(
        legs.setDepartureTime(read, const LocalTime(9, 0)),
        throwsStateError,
      );
      expect((await legFrom('Uffizi')).departureTime, isNull);
    });

    test('goes with a duration entered for a means without one', () async {
      await add('Uffizi');
      await add('Duomo');
      await setMode(await legFrom('Uffizi'), LegMode.train);
      await legs.setDepartureTime(
        await legFrom('Uffizi'),
        const LocalTime(9, 0),
      );

      await setDuration(await legFrom('Uffizi'), 20, mode: LegMode.car);

      final leg = await legFrom('Uffizi');
      expect(leg.chosenMode, LegMode.car);
      expect(leg.departureTime, isNull);
    });

    test('can be removed', () async {
      await add('Uffizi');
      await add('Duomo');
      await setMode(await legFrom('Uffizi'), LegMode.plane);
      await legs.setDepartureTime(
        await legFrom('Uffizi'),
        const LocalTime(7, 5),
      );

      await legs.setDepartureTime(await legFrom('Uffizi'), null);

      expect((await legFrom('Uffizi')).departureTime, isNull);
    });

    test('removed from a leg never saved changes nothing', () async {
      await add('Uffizi');
      await add('Duomo');

      await legs.setDepartureTime(await legFrom('Uffizi'), null);

      expect((await legFrom('Uffizi')).legId, isNull);
    });
  });

  group('a calculated route (F1.5)', () {
    const calculation = RouteCalculation(
      geometry: '_onnrAo~~mT~moZonqC',
      durationMin: 12,
      distanceM: 900,
    );

    Route routeOf(DayLeg leg, {LegMode mode = LegMode.walk}) => leg.routeOf(
      calculation,
      mode: mode,
      provider: 'valhalla-fossgis',
      now: DateTime.utc(2026, 12, 17, 10),
    );

    Future<bool> save(DayLeg leg, Route route) =>
        legs.saveRoute(tripId: trip, dayId: day, leg: leg, route: route);

    Future<void> addTwo() async {
      await add('Uffizi', place: _uffizi);
      await add('Duomo', place: _duomo);
      final leg = await legFrom('Uffizi');
      expect(await save(leg, routeOf(leg)), isTrue);
    }

    test('is saved with the leg, and its duration counts', () async {
      await addTwo();

      final leg = await legFrom('Uffizi');
      expect(leg.route?.durationMin, 12);
      expect(leg.route?.fromPlace, 'W477279033');
      expect(leg.routeFit(LegMode.walk), RouteFit.fits);
      expect(leg.countedMinutes(LegMode.walk), 12);
    });

    // The rule of 17/12/2026, one case each: another means or another place
    // does not count, other preferences still count.
    test('for another means does not count: it is to be calculated '
        'again', () async {
      await addTwo();
      await setMode(await legFrom('Uffizi'), LegMode.car);

      final leg = await legFrom('Uffizi');
      expect(leg.routeFit(LegMode.car), RouteFit.stale);
      expect(leg.countedMinutes(LegMode.car), isNull);
    });

    test('for another place does not count; the place of before brings it '
        'back', () async {
      await addTwo();
      final duomo = (await legFrom('Uffizi')).to.slotId;
      await stops.addPlan(
        tripId: trip,
        slotId: duomo,
        name: 'Piazza dei Miracoli',
        place: _pisa,
      );

      await stops.setActivePlan(duomo, Plan.b);
      final elsewhere = await legFrom('Uffizi');
      expect(elsewhere.routeFit(LegMode.walk), RouteFit.stale);
      expect(elsewhere.countedMinutes(LegMode.walk), isNull);

      await stops.setActivePlan(duomo, Plan.a);
      expect((await legFrom('Uffizi')).routeFit(LegMode.walk), RouteFit.fits);
    });

    test('is kept by another plan in the same place', () async {
      await addTwo();
      final duomo = (await legFrom('Uffizi')).to.slotId;
      await stops.addPlan(
        tripId: trip,
        slotId: duomo,
        name: 'Gelato in piazza',
        place: _duomo,
      );

      await stops.setActivePlan(duomo, Plan.b);

      final leg = await legFrom('Uffizi');
      expect(leg.to.name, 'Gelato in piazza');
      expect(leg.routeFit(LegMode.walk), RouteFit.fits);
      expect(leg.countedMinutes(LegMode.walk), 12);
    });

    test('with other preferences still counts, but is to be calculated '
        'again', () async {
      await add('Uffizi', place: _uffizi);
      await add('Duomo', place: _duomo);
      final read = await legFrom('Uffizi');
      final avoiding = Route.fromJson({
        ...routeOf(read).toJson(),
        'profileUsed': const RouteProfile(avoidHighways: true).toJson(),
      });
      await save(read, avoiding);

      final leg = await legFrom('Uffizi');
      expect(leg.routeFit(LegMode.walk), RouteFit.otherPreferences);
      expect(leg.countedMinutes(LegMode.walk), 12);
    });

    test('gives way to a duration entered by hand, and comes back with '
        '"Use the calculated one"', () async {
      await addTwo();
      await setDuration(await legFrom('Uffizi'), 30);
      expect((await legFrom('Uffizi')).countedMinutes(LegMode.walk), 30);

      await legs.clearDuration(await legFrom('Uffizi'));

      expect((await legFrom('Uffizi')).countedMinutes(LegMode.walk), 12);
    });

    group('is not saved when the leg changed meanwhile:', () {
      late DayLeg read;

      setUp(() async {
        await add('Uffizi', place: _uffizi);
        await add('Duomo', place: _duomo);
        read = await legFrom('Uffizi');
      });

      test('another means', () async {
        await setMode(read, LegMode.bike);

        expect(await save(read, routeOf(read)), isFalse);
        expect((await legFrom('Uffizi')).route, isNull);
      });

      test('another place', () async {
        await stops.addPlan(
          tripId: trip,
          slotId: read.to.slotId,
          name: 'Piazza dei Miracoli',
          place: _pisa,
        );
        await stops.setActivePlan(read.to.slotId, Plan.b);

        expect(await save(read, routeOf(read)), isFalse);
        expect((await legsOfDay()).single.legId, isNull);
      });

      test('the stops no longer neighbours', () async {
        await add('Pranzo');
        await move((await legFrom('Duomo')).to.slotId, 1);

        expect(await save(read, routeOf(read)), isFalse);
        expect((await legsOfDay()).map((leg) => leg.legId), [null, null]);
      });

      test('a route edited by hand, which only the user replaces', () async {
        final edited = Route.fromJson({
          ...routeOf(read).toJson(),
          'editedByUser': true,
          'durationMin': 40,
        });
        expect(await save(read, edited), isTrue);

        expect(await save(read, routeOf(read)), isFalse);
        expect((await legFrom('Uffizi')).route?.durationMin, 40);
      });
    });

    group('edited by hand:', () {
      const signoria = Coordinates(lat: 43.76969, lon: 11.25576);
      const own = RouteProfile(avoidTolls: true);

      Future<bool> saveEdited(
        DayLeg leg, {
        List<Coordinates> waypoints = const [signoria],
        RouteProfile? profile,
      }) => legs.saveEditedRoute(
        tripId: trip,
        dayId: day,
        leg: leg,
        route: leg.routeOf(
          calculation,
          mode: LegMode.walk,
          provider: 'valhalla-fossgis',
          now: DateTime.utc(2026, 12, 22, 10),
          waypoints: waypoints,
        ),
        profile: profile,
      );

      test('is saved with its waypoints and the preferences of the leg, in '
          'place of the route saved before', () async {
        await addTwo();

        expect(await saveEdited(await legFrom('Uffizi'), profile: own), isTrue);

        final leg = await legFrom('Uffizi');
        expect(leg.route?.editedByUser, isTrue);
        final point = leg.route!.waypoints.single;
        expect((point.lat, point.lon), (signoria.lat, signoria.lon));
        expect(leg.routeProfile, own);
        expect(leg.routeFit(LegMode.walk), RouteFit.fits);
      });

      test('without waypoints it is again the one the service proposes, and '
          'the leg follows the trip again', () async {
        await addTwo();
        await saveEdited(await legFrom('Uffizi'), profile: own);

        expect(
          await saveEdited(await legFrom('Uffizi'), waypoints: const []),
          isTrue,
        );

        final leg = await legFrom('Uffizi');
        expect(leg.route?.editedByUser, isFalse);
        expect(leg.route?.waypoints, isEmpty);
        expect(leg.routeProfile, isNull);
      });

      test('nothing is saved, not even the preferences, if the leg changed '
          'meanwhile', () async {
        await addTwo();
        final read = await legFrom('Uffizi');
        await setMode(read, LegMode.bike);

        expect(await saveEdited(read, profile: own), isFalse);

        final leg = await legFrom('Uffizi');
        expect(leg.route?.editedByUser, isFalse);
        expect(leg.routeProfile, isNull);
      });

      test('is lost by a plan in another place, not by one in the same '
          'place', () async {
        await addTwo();
        final before = await legFrom('Uffizi');
        final duomo = before.to.slotId;
        for (final (name, place) in [
          ('Piazza dei Miracoli', _pisa),
          ('Gelato in piazza', _duomo),
        ]) {
          await stops.addPlan(
            tripId: trip,
            slotId: duomo,
            name: name,
            place: place,
          );
        }
        final plans = await stops.plansOf(duomo);
        // A route of the service is calculated again without asking.
        expect(plans.any(before.losesEditedRoute), isFalse);

        await saveEdited(before);

        final leg = await legFrom('Uffizi');
        expect(
          [
            for (final plan in plans)
              if (leg.losesEditedRoute(plan)) plan.name,
          ],
          ['Piazza dei Miracoli'],
        );
        // In use, the plan elsewhere has nothing more to lose.
        await stops.setActivePlan(duomo, Plan.b);
        final elsewhere = await legFrom('Uffizi');
        expect(plans.any(elsewhere.losesEditedRoute), isFalse);
      });
    });

    test(
      'is forgotten, edited by hand or not; the rest of the leg stays',
      () async {
        await addTwo();
        final before = await legFrom('Uffizi');
        // Never saved: nothing to forget.
        await legs.clearRoute(DayLeg(from: before.from, to: before.to));

        await legs.setMode(
          tripId: trip,
          dayId: day,
          leg: before,
          mode: LegMode.bike,
        );
        final leg = await legFrom('Uffizi');
        await legs.saveRoute(
          tripId: trip,
          dayId: day,
          leg: leg,
          route: leg.routeOf(
            const RouteCalculation(
              geometry: '',
              durationMin: 12,
              distanceM: 3000,
            ),
            mode: LegMode.bike,
            provider: 'valhalla-fossgis',
            now: DateTime.utc(2026, 12, 22),
            waypoints: [_pisa.coordinates!],
          ),
        );
        final saved = await legFrom('Uffizi');
        expect(saved.route!.editedByUser, isTrue);

        await legs.clearRoute(saved);
        final after = await legFrom('Uffizi');
        expect(after.route, isNull);
        expect(after.chosenMode, LegMode.bike);
      },
    );

    test('that cannot be read counts as none', () async {
      await addTwo();
      final id = (await legFrom('Uffizi')).legId!;

      await store.set(id, {
        'route': {'mode': 'hoverboard'},
      });

      expect((await legFrom('Uffizi')).route, isNull);
    });

    test('shows its date when calculated more than 180 days ago', () {
      const anywhere = DayStop(
        slotId: EntityId('slot'),
        stopId: EntityId('stop'),
        orderKey: 'a',
        name: 'Anywhere',
        kind: StopKind.free,
        durationMin: 60,
      );
      final route = routeOf(const DayLeg(from: anywhere, to: anywhere));

      expect(route.isOldAt(DateTime.utc(2027, 6, 15, 10)), isFalse);
      expect(route.isOldAt(DateTime.utc(2027, 6, 15, 10, 1)), isTrue);
      // Dated in the future, nobody knows how old it is; a few minutes ahead
      // are only another clock.
      final at = route.computedAt;
      expect(route.isOldAt(at.subtract(const Duration(minutes: 5))), isFalse);
      expect(route.isOldAt(at.subtract(const Duration(minutes: 6))), isTrue);
    });
  });

  group('route preferences (F1.5)', () {
    late TripRepository trips;

    setUp(() async {
      trips = TripRepository(store);
      await store.create(
        entity: EntityKinds.trip,
        id: trip,
        tripId: trip,
        fields: const {'name': 'Toscana'},
      );
      await store.create(
        entity: EntityKinds.day,
        id: day,
        tripId: trip,
        fields: {'tripId': trip.value, 'index': 1},
      );
      await add('Firenze', place: _uffizi);
      await add('Pisa', place: _pisa);
    });

    Future<void> preferForLeg(RouteProfile? profile) async =>
        legs.setRouteProfile(
          tripId: trip,
          dayId: day,
          leg: await legFrom('Firenze'),
          profile: profile,
        );

    Route calculated(DayLeg leg, LegMode mode) => leg.routeOf(
      const RouteCalculation(
        geometry: '_onnrAo~~mT~moZonqC',
        durationMin: 70,
        distanceM: 80000,
      ),
      mode: mode,
      provider: 'valhalla-fossgis',
      now: DateTime.utc(2026, 12, 18, 10),
    );

    test('a leg follows those of the trip, until it has its own', () async {
      expect((await legFrom('Firenze')).profile, const RouteProfile());

      await trips.setRouteProfile(trip, const RouteProfile(avoidTolls: true));
      expect(
        (await legFrom('Firenze')).profile,
        const RouteProfile(avoidTolls: true),
      );

      await preferForLeg(const RouteProfile(preference: RoutePreference.curvy));
      await trips.setRouteProfile(trip, const RouteProfile(avoidFerries: true));
      final own = await legFrom('Firenze');
      expect(own.routeProfile, isNotNull);
      expect(
        own.profile,
        const RouteProfile(preference: RoutePreference.curvy),
      );

      // "Same as the trip".
      await preferForLeg(null);
      final again = await legFrom('Firenze');
      expect(again.routeProfile, isNull);
      expect(again.profile, const RouteProfile(avoidFerries: true));
    });

    test('those of a segment are not used (decision of 17/12/2026)', () async {
      await store.create(
        entity: EntityKinds.segment,
        id: EntityId.generate(),
        tripId: trip,
        fields: {
          'tripId': trip.value,
          'routeProfile': const RouteProfile(avoidHighways: true).toJson(),
        },
      );

      expect((await legFrom('Firenze')).profile, const RouteProfile());
    });

    test('own ones save a leg never saved, with its means still to come from '
        'the segment; "Same as the trip" on it saves nothing', () async {
      await preferForLeg(null);
      expect((await legFrom('Firenze')).legId, isNull);

      await preferForLeg(const RouteProfile(avoidHighways: true));

      final leg = await legFrom('Firenze');
      expect(leg.legId, isNotNull);
      expect(leg.chosenMode, isNull);
      expect(leg.modeIn(_byMotorbike), LegMode.motorbike);
    });

    test('a route is saved with the options that apply to its means', () async {
      await trips.setRouteProfile(
        trip,
        const RouteProfile(preference: RoutePreference.curvy, avoidTolls: true),
      );
      final leg = await legFrom('Firenze');

      expect(
        calculated(leg, LegMode.motorbike).profileUsed,
        const RouteProfile(preference: RoutePreference.curvy, avoidTolls: true),
      );
      expect(
        calculated(leg, LegMode.car).profileUsed,
        const RouteProfile(avoidTolls: true),
      );
      expect(calculated(leg, LegMode.walk).profileUsed, const RouteProfile());
    });

    // The rule of 17/12/2026: with other preferences the old duration counts,
    // labelled "To calculate again".
    test('a route calculated before the preferences of the trip changed '
        'counts, to calculate again; on foot they do not matter', () async {
      final read = await legFrom('Firenze');
      await legs.saveRoute(
        tripId: trip,
        dayId: day,
        leg: read,
        route: calculated(read, LegMode.motorbike),
      );
      final before = await legFrom('Firenze');
      expect(before.routeFit(LegMode.motorbike), RouteFit.fits);

      await trips.setRouteProfile(
        trip,
        const RouteProfile(avoidHighways: true),
      );

      final after = await legFrom('Firenze');
      expect(after.routeFit(LegMode.motorbike), RouteFit.otherPreferences);
      expect(after.countedMinutes(LegMode.motorbike), 70);
      expect(
        after.routeRequest(LegMode.motorbike),
        isNot(before.routeRequest(LegMode.motorbike)),
      );
      expect(
        after.routeRequest(LegMode.motorbike)?.profile,
        const RouteProfile(avoidHighways: true),
      );

      await setMode(after, LegMode.walk);
      final walking = await legFrom('Firenze');
      await legs.saveRoute(
        tripId: trip,
        dayId: day,
        leg: walking,
        route: calculated(walking, LegMode.walk),
      );
      expect((await legFrom('Firenze')).routeFit(LegMode.walk), RouteFit.fits);
    });
  });

  group('plans of a leg (F1.6)', () {
    const calculation = RouteCalculation(
      geometry: '_onnrAo~~mT~moZonqC',
      durationMin: 12,
      distanceM: 900,
    );

    Future<Plan?> addPlan(DayLeg leg, LegMode mode, {Route? route}) => legs
        .addPlan(tripId: trip, dayId: day, leg: leg, mode: mode, route: route);

    /// The plans of the leg from the Uffizi, the one in use first.
    Future<List<Plan>> letters() async {
      final leg = await legFrom('Uffizi');
      return [leg.plan, for (final other in leg.alternatives) other.plan];
    }

    Future<DayLeg> alternative(Plan plan) async =>
        (await legFrom('Uffizi')).alternatives
            .firstWhere((leg) => leg.plan == plan);

    Future<void> use(Plan plan) async =>
        legs.setActivePlan((await alternative(plan)).legId!);

    Route edited(DayLeg leg, LegMode mode, {int minutes = 40}) => leg.routeOf(
      RouteCalculation(
        geometry: calculation.geometry,
        durationMin: minutes,
        distanceM: 1500,
      ),
      mode: mode,
      provider: 'valhalla-fossgis',
      now: DateTime.utc(2026, 12, 22, 10),
      waypoints: const [Coordinates(lat: 43.76969, lon: 11.25576)],
    );

    Future<bool> save(DayLeg leg, {bool replaceEdited = false}) =>
        legs.saveRoute(
          tripId: trip,
          dayId: day,
          leg: leg,
          route: leg.routeOf(
            calculation,
            mode: leg.modeIn(_itinerary)!,
            provider: 'valhalla-fossgis',
            now: DateTime.utc(2026, 12, 22, 10),
          ),
          replaceEdited: replaceEdited,
        );

    setUp(() async {
      await add('Uffizi', place: _uffizi);
      await add('Duomo', place: _duomo);
    });

    test('an alternative takes the first free letter and is not in use, also '
        'on a leg never saved', () async {
      expect((await legFrom('Uffizi')).legId, isNull);

      expect(await addPlan(await legFrom('Uffizi'), LegMode.bus), Plan.b);
      expect(await addPlan(await legFrom('Uffizi'), LegMode.taxi), Plan.c);

      expect(await letters(), [Plan.a, Plan.b, Plan.c]);
      final leg = await legFrom('Uffizi');
      expect(leg.chosenMode, isNull, reason: 'still the one of the day');
      expect(
        [for (final other in leg.alternatives) other.chosenMode],
        [LegMode.bus, LegMode.taxi],
      );
      expect((await alternative(Plan.b)).alternatives, isEmpty);
    });

    test('a leg has at most 4 plans', () async {
      for (final mode in [LegMode.bus, LegMode.taxi, LegMode.bike]) {
        await addPlan(await legFrom('Uffizi'), mode);
      }

      expect(await addPlan(await legFrom('Uffizi'), LegMode.car), isNull);
      expect(await letters(), Plan.values);
    });

    test('the plan in use gives the day its means, its duration and its '
        'route; the one of before comes back as it was', () async {
      await save(await legFrom('Uffizi'));
      await addPlan(await legFrom('Uffizi'), LegMode.bus);

      await use(Plan.b);
      final byBus = await legFrom('Uffizi');
      expect(await letters(), [Plan.b, Plan.a]);
      expect(byBus.chosenMode, LegMode.bus);
      expect(byBus.countedMinutes(LegMode.bus), isNull);

      await setDuration(byBus, 9, mode: LegMode.bus);
      expect((await legFrom('Uffizi')).countedMinutes(LegMode.bus), 9);

      await use(Plan.a);
      final onFoot = await legFrom('Uffizi');
      expect(await letters(), [Plan.a, Plan.b]);
      expect(onFoot.chosenMode, isNull);
      expect(onFoot.manualDuration, ManualDuration.none);
      expect(onFoot.countedMinutes(LegMode.walk), 12);
      expect((await alternative(Plan.b)).durationMin, 9);
    });

    test('an alternative is removed and comes back; the one in use '
        'stays', () async {
      await addPlan(await legFrom('Uffizi'), LegMode.bus);
      final leg = await legFrom('Uffizi');
      final bus = leg.alternatives.single.legId!;

      await expectLater(legs.deletePlan(leg.legId!), throwsStateError);
      await legs.deletePlan(bus);
      expect(await letters(), [Plan.a]);
      await expectLater(legs.setActivePlan(bus), throwsStateError);

      expect(await legs.restorePlan(bus), isTrue);
      expect(await letters(), [Plan.a, Plan.b]);
    });

    test('a removed plan comes back with a free letter if its own was used '
        'again, and not at all with 4 plans', () async {
      await addPlan(await legFrom('Uffizi'), LegMode.bus);
      final bus = (await alternative(Plan.b)).legId!;
      await legs.deletePlan(bus);
      await addPlan(await legFrom('Uffizi'), LegMode.taxi);

      expect(await legs.restorePlan(bus), isTrue);
      expect((await alternative(Plan.b)).chosenMode, LegMode.taxi);
      expect((await alternative(Plan.c)).chosenMode, LegMode.bus);

      await legs.deletePlan(bus);
      await addPlan(await legFrom('Uffizi'), LegMode.bike);
      await addPlan(await legFrom('Uffizi'), LegMode.car);
      expect(await legs.restorePlan(bus), isFalse);
      expect(await letters(), Plan.values);
    });

    test('a route the user edited becomes an alternative with its '
        'preferences; the plan in use keeps its own', () async {
      await save(await legFrom('Uffizi'));
      final leg = await legFrom('Uffizi');

      final plan = await legs.addPlan(
        tripId: trip,
        dayId: day,
        leg: leg,
        mode: LegMode.walk,
        route: edited(leg, LegMode.walk),
        profile: const RouteProfile(avoidFerries: true),
      );

      expect(plan, Plan.b);
      expect((await legFrom('Uffizi')).countedMinutes(LegMode.walk), 12);
      final other = await alternative(Plan.b);
      expect(other.route?.editedByUser, isTrue);
      expect(other.routeProfile, const RouteProfile(avoidFerries: true));
      expect(other.countedMinutes(LegMode.walk), 40);
    });

    test('a route for stops that are no longer neighbours does not become '
        'one', () async {
      final leg = await legFrom('Uffizi');
      await add('Pranzo');
      await move((await legFrom('Duomo')).to.slotId, 1);

      expect(
        await addPlan(leg, LegMode.walk, route: edited(leg, LegMode.walk)),
        isNull,
      );
      expect((await legsOfDay()).map((leg) => leg.legId), [null, null]);
    });

    group('a route calculated for a plan no longer in use', () {
      test(
        'is saved with that plan, and leaves alone the one in use',
        () async {
          final before = await legFrom('Uffizi');
          await addPlan(
            before,
            LegMode.walk,
            route: edited(before, LegMode.walk),
          );
          final read = await legFrom('Uffizi');
          await use(Plan.b);

          expect(await save(read, replaceEdited: true), isTrue);

          final inUse = await legFrom('Uffizi');
          expect(inUse.plan, Plan.b);
          expect(inUse.countedMinutes(LegMode.walk), 40);
          expect((await alternative(Plan.a)).route?.durationMin, 12);
        },
      );

      test('is not saved once that plan was removed', () async {
        await addPlan(await legFrom('Uffizi'), LegMode.walk);
        await use(Plan.b);
        final read = await legFrom('Uffizi');
        await use(Plan.a);
        await legs.deletePlan(read.legId!);

        expect(await save(read), isFalse);
        expect(await letters(), [Plan.a]);
      });
    });

    test('follows the stops it links: another place makes its route to be '
        'calculated again', () async {
      final leg = await legFrom('Uffizi');
      await addPlan(leg, LegMode.walk, route: edited(leg, LegMode.walk));
      expect((await legFrom('Uffizi')).alternativeRoutes(_itinerary), [
        isA<Route>(),
      ]);

      await stops.addPlan(
        tripId: trip,
        slotId: leg.to.slotId,
        name: 'Piazza dei Miracoli',
        place: _pisa,
      );
      await stops.setActivePlan(leg.to.slotId, Plan.b);

      final elsewhere = await legFrom('Uffizi');
      expect(elsewhere.alternatives, hasLength(1));
      expect(elsewhere.alternativeRoutes(_itinerary), isEmpty);
    });
  });

  group('two devices', () {
    late SharedFolder folder;

    late Device phone;
    late Device laptop;

    setUp(() async {
      final start = DateTime.utc(2026, 5, 2, 9);
      folder = SharedFolder(trip.value);
      phone = await Device.start('phone', start);
      laptop = await Device.start('laptop', start);
    });

    tearDown(() async {
      await phone.stop();
      await laptop.stop();
    });

    Future<DayLeg> firstLeg(Device device) async {
      final found = await LegRepository(device.store)
          .legsOfDay(day, await StopRepository(device.store).stopsOfDay(day));
      return found.single;
    }

    test('that save the same leg offline end up with the same one', () async {
      final phoneStops = StopRepository(phone.store);
      await phoneStops.addStop(tripId: trip, dayId: day, name: 'Uffizi');
      await phoneStops.addStop(tripId: trip, dayId: day, name: 'Duomo');
      await folder.syncAll([phone, laptop]);

      // Both offline: each one saves the leg on its own.
      await LegRepository(phone.store).setDuration(
        tripId: trip,
        dayId: day,
        leg: await firstLeg(phone),
        mode: LegMode.walk,
        minutes: 20,
      );
      laptop.advance(const Duration(minutes: 1));
      await LegRepository(laptop.store).setDuration(
        tripId: trip,
        dayId: day,
        leg: await firstLeg(laptop),
        mode: LegMode.bus,
        minutes: 30,
      );
      await folder.syncAll([phone, laptop]);

      final onPhone = await firstLeg(phone);
      final onLaptop = await firstLeg(laptop);
      expect(onPhone.legId, onLaptop.legId);
      expect(onPhone.durationMin, onLaptop.durationMin);
      expect(onPhone.chosenMode, onLaptop.chosenMode);
      expect(onPhone.durationMin, anyOf(20, 30));
    });

    test('see a leg changed on the other one', () async {
      final phoneStops = StopRepository(phone.store);
      await phoneStops.addStop(tripId: trip, dayId: day, name: 'Uffizi');
      await phoneStops.addStop(tripId: trip, dayId: day, name: 'Duomo');
      await LegRepository(phone.store).setDuration(
        tripId: trip,
        dayId: day,
        leg: await firstLeg(phone),
        mode: LegMode.tram,
        minutes: 12,
      );

      await folder.syncAll([phone, laptop]);

      final leg = await firstLeg(laptop);
      expect(leg.chosenMode, LegMode.tram);
      expect(leg.durationMin, 12);
      expect(leg.manualDuration, ManualDuration.valid);
    });
  });
}

DayStop _stop(String id) => DayStop(
  slotId: EntityId(id),
  stopId: EntityId('$id-stop'),
  orderKey: id,
  name: id,
  kind: StopKind.free,
  durationMin: 60,
);
