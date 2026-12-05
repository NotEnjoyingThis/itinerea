// SPDX-License-Identifier: GPL-3.0-or-later

// Plans A to D of a stop (F1.6) and flow FL2: the whole app on a database
// in memory.

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:itinerea/core/database/data_database.dart';
import 'package:itinerea/core/database/entity_store.dart';
import 'package:itinerea/core/models/ids.dart';
import 'package:itinerea/core/models/stop.dart';
import 'package:itinerea/core/models/trip.dart';
import 'package:itinerea/features/day/stop_detail_panel.dart';
import 'package:itinerea/features/day/stop_repository.dart';
import 'package:itinerea/features/trips/trip_plan.dart';
import 'package:itinerea/features/trips/trip_repository.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/fake_transport.dart';
import '../../support/osm_samples.dart';
import '../../support/test_app.dart';

void main() {
  late DataDatabase database;

  setUp(() => database = DataDatabase(NativeDatabase.memory()));
  tearDown(() => database.close());

  Future<StopRepository> stops() async =>
      StopRepository(await EntityStore.open(database));

  /// A trip whose first day has a 4-hour trip to the cliffs, with the
  /// alternatives given, and a dinner after it.
  Future<({EntityId trip, EntityId day, EntityId cliffs})> createTrip({
    List<String> alternatives = const ['Museo in centro'],
  }) async {
    final trips = TripRepository(await EntityStore.open(database));
    final trip = await trips.createTrip(
      const TripDraft(
        type: SegmentType.itinerary,
        name: 'Irlanda',
        dayCount: 2,
        timezone: 'Europe/Dublin',
        currency: 'EUR',
      ),
    );
    final day = (await trips.days(trip)).first.id;
    final repository = await stops();
    final cliffs = await repository.addStop(
      tripId: trip,
      dayId: day,
      name: 'Gita alle scogliere',
      durationMin: 240,
    );
    for (final name in alternatives) {
      await repository.addPlan(tripId: trip, slotId: cliffs, name: name);
    }
    await repository.addStop(tripId: trip, dayId: day, name: 'Cena');
    return (trip: trip, day: day, cliffs: cliffs);
  }

  Future<void> openTrip(
    WidgetTester tester,
    EntityId trip, {
    FakeTransport? transport,
  }) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await pumpItinerea(tester, database: database, transport: transport);
    await tapKey(tester, 'trip-${trip.value}');
  }

  Future<List<String>> letters(EntityId slot) async => [
    for (final plan in await (await stops()).plansOf(slot)) plan.plan.name,
  ];

  Future<String> inUse(EntityId day) async =>
      (await (await stops()).stopsOfDay(day)).first.name;

  Future<DayStop> dinner(EntityId day) async =>
      (await (await stops()).stopsOfDay(day)).last;

  String startOf(WidgetTester tester, DayStop stop) => tester
      .widget<Text>(find.byKey(Key('stopStart-${stop.slotId.value}')))
      .data!;

  Future<void> openDetails(WidgetTester tester, String name) async {
    await tester.tap(find.text(name).first);
    await tester.pumpAndSettle();
    expect(find.byType(StopDetailPanel), findsOneWidget);
  }

  testWidgets('FL2: two taps put plan B in use, and the times follow', (
    tester,
  ) async {
    final trip = await createTrip();
    await openTrip(tester, trip.trip);
    expect(startOf(tester, await dinner(trip.day)), '1:00 PM');

    await tapKey(tester, 'plans-${trip.cliffs.value}'); // 1
    await tapKey(tester, 'plan-b'); // 2

    expect(await inUse(trip.day), 'Museo in centro');
    expect(find.text('Museo in centro'), findsOneWidget);
    expect(startOf(tester, await dinner(trip.day)), '10:00 AM');
  });

  testWidgets('the chip says what it does and is easy to touch', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    final trip = await createTrip();
    await openTrip(tester, trip.trip);

    expect(find.bySemanticsLabel('1 alternative, change plan'), findsOne);
    final size = tester.getSize(find.byKey(Key('plans-${trip.cliffs.value}')));
    expect(size.width, greaterThanOrEqualTo(48));
    expect(size.height, greaterThanOrEqualTo(48));
    semantics.dispose();
  });

  testWidgets('going back to plan A gives the times of before', (tester) async {
    final trip = await createTrip();
    await openTrip(tester, trip.trip);
    await tapKey(tester, 'plans-${trip.cliffs.value}');
    await tapKey(tester, 'plan-b');

    await tapKey(tester, 'plans-${trip.cliffs.value}');
    await tapKey(tester, 'plan-a');

    expect(await inUse(trip.day), 'Gita alle scogliere');
    expect(startOf(tester, await dinner(trip.day)), '1:00 PM');
  });

  testWidgets('an alternative added from the details is not in use', (
    tester,
  ) async {
    final trip = await createTrip(alternatives: []);
    await openTrip(tester, trip.trip);
    await openDetails(tester, 'Gita alle scogliere');

    await tapKey(tester, 'stopPlans');
    await tapKey(tester, 'addPlan');
    expect(find.text('Add an alternative'), findsWidgets);
    await tester.enterText(find.byKey(const Key('newStopName')), 'Museo');
    await tapKey(tester, 'newStopAdd');

    expect(await letters(trip.cliffs), ['a', 'b']);
    expect(await inUse(trip.day), 'Gita alle scogliere');
    // The plans stay open, with the new one.
    expect(find.byKey(const Key('plan-b')), findsOneWidget);
  });

  testWidgets('an alternative found by the search brings its hours', (
    tester,
  ) async {
    final transport = FakeTransport(osmServices());
    final trip = await createTrip(alternatives: []);
    await openTrip(tester, trip.trip, transport: transport);
    await openDetails(tester, 'Gita alle scogliere');

    await tapKey(tester, 'stopPlans');
    await tapKey(tester, 'addPlan');
    await tester.enterText(find.byKey(const Key('newStopName')), 'Uffizi');
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    await tapKey(tester, 'placeSuggestion-0');
    await tester.pumpAndSettle();

    final plans = await (await stops()).plansOf(trip.cliffs);
    expect(plans.last.name, 'Galleria degli Uffizi');
    expect(plans.last.place!.openingHours, startsWith('Tu-Su 08:15-18:30'));
    expect(transport.requests.map((uri) => uri.path), ['/api/', '/lookup']);
  });

  testWidgets('a removed alternative comes back with Restore', (tester) async {
    final trip = await createTrip();
    await openTrip(tester, trip.trip);

    await tapKey(tester, 'plans-${trip.cliffs.value}');
    await tapKey(tester, 'removePlan-b');
    expect(await letters(trip.cliffs), ['a']);
    expect(find.text('Plan B removed'), findsOneWidget);
    expect(find.byKey(Key('plans-${trip.cliffs.value}')), findsNothing);

    await tester.tap(find.text('Restore'));
    await tester.pumpAndSettle();
    expect(await letters(trip.cliffs), ['a', 'b']);
    expect(find.byKey(Key('plans-${trip.cliffs.value}')), findsOneWidget);
  });

  testWidgets('with 4 plans a removed one cannot come back, and says why', (
    tester,
  ) async {
    final trip = await createTrip(alternatives: ['B', 'C', 'D']);
    await openTrip(tester, trip.trip);

    await tapKey(tester, 'plans-${trip.cliffs.value}');
    await tapKey(tester, 'removePlan-d');
    await (await stops()).addPlan(
      tripId: trip.trip,
      slotId: trip.cliffs,
      name: 'Another D',
    );
    await tester.tap(find.text('Restore'));
    await tester.pumpAndSettle();

    expect(
      find.text('There are already 4 plans: remove one to restore this one'),
      findsOneWidget,
    );
    expect(await letters(trip.cliffs), ['a', 'b', 'c', 'd']);
  });

  testWidgets('a visited stop asks before changing plan', (tester) async {
    final trip = await createTrip();
    final cliffs = (await (await stops()).stopsOfDay(trip.day)).first;
    await (await stops()).setStatus(cliffs.stopId, StopStatus.visited);
    await openTrip(tester, trip.trip);

    await tapKey(tester, 'plans-${trip.cliffs.value}');
    await tapKey(tester, 'plan-b');
    expect(find.text('Change plan?'), findsOneWidget);
    await tapKey(tester, 'cancelPlanChange');
    expect(await inUse(trip.day), 'Gita alle scogliere');

    await tapKey(tester, 'plan-b');
    await tapKey(tester, 'confirmPlanChange');
    expect(await inUse(trip.day), 'Museo in centro');
  });

  testWidgets('with alternatives the details say which plan, and delete all', (
    tester,
  ) async {
    final trip = await createTrip();
    await openTrip(tester, trip.trip);

    await openDetails(tester, 'Gita alle scogliere');
    expect(find.byKey(const Key('stopPlanLetter')), findsOneWidget);
    expect(find.text('Plan A'), findsOneWidget);
    expect(find.text('Delete stop (all plans)'), findsOneWidget);
    await tapKey(tester, 'closeStopDetail');

    await openDetails(tester, 'Cena');
    expect(find.byKey(const Key('stopPlanLetter')), findsNothing);
    expect(find.text('Delete'), findsOneWidget);
  });
}
