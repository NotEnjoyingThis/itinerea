// SPDX-License-Identifier: GPL-3.0-or-later

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/database/database_providers.dart';
import '../../core/models/ids.dart';
import '../day/leg_repository.dart';
import '../day/stop_repository.dart';
import 'trip_list.dart';
import 'trip_plan.dart';
import 'trip_repository.dart';

/// One trip; null if it does not exist or was deleted.
final tripProvider = FutureProvider.family<TripSummary?, EntityId>(
  (ref, tripId) async =>
      (await ref.watch(tripRepositoryProvider.future)).trip(tripId),
);

/// The days of a trip, in order.
final tripDaysProvider = FutureProvider.family<List<DaySummary>, EntityId>(
  (ref, tripId) async =>
      (await ref.watch(tripRepositoryProvider.future)).days(tripId),
);

/// The segments of a trip, in order.
final tripSegmentsProvider = FutureProvider.family<List<SegmentInfo>, EntityId>(
  (ref, tripId) async =>
      (await ref.watch(tripRepositoryProvider.future)).segments(tripId),
);

/// Reads and writes stops on the database of this device.
final stopRepositoryProvider = FutureProvider<StopRepository>(
  (ref) async => StopRepository(await ref.watch(entityStoreProvider.future)),
);

/// The stops of a day, in order.
final dayStopsProvider = FutureProvider.family<List<DayStop>, EntityId>(
  (ref, dayId) async =>
      (await ref.watch(stopRepositoryProvider.future)).stopsOfDay(dayId),
);

/// Reads and writes the legs between stops on the database of this device.
final legRepositoryProvider = FutureProvider<LegRepository>(
  (ref) async => LegRepository(await ref.watch(entityStoreProvider.future)),
);

/// The legs between the stops of a day, in order (F1.4). They follow the
/// stops: read again whenever the stops of the day are.
final dayLegsProvider = FutureProvider.family<List<DayLeg>, EntityId>((
  ref,
  dayId,
) async {
  final stops = await ref.watch(dayStopsProvider(dayId).future);
  return (await ref.watch(legRepositoryProvider.future))
      .legsOfDay(dayId, stops);
});

/// The plans (A to D) of a position of a day, by letter (F1.6).
final stopPlansProvider = FutureProvider.family<List<DayStop>, EntityId>(
  (ref, slotId) async =>
      (await ref.watch(stopRepositoryProvider.future)).plansOf(slotId),
);

/// Refreshes everything shown about a trip after its dates, its time zone or
/// its segments changed. The stops of every day are read again too: days
/// may have been removed and their stops moved.
void refreshTrip(WidgetRef ref, EntityId tripId) {
  ref
    ..invalidate(tripSummariesProvider)
    ..invalidate(tripProvider(tripId))
    ..invalidate(tripDaysProvider(tripId))
    ..invalidate(tripSegmentsProvider(tripId))
    ..invalidate(dayStopsProvider);
}
