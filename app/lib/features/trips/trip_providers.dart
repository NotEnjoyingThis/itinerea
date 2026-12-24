// SPDX-License-Identifier: GPL-3.0-or-later

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/database/database_providers.dart';
import '../../core/models/ids.dart';
import '../../core/models/place.dart';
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

/// The destinations of a trip while the user changes them (F1.1).
final tripDestinationsProvider =
    AsyncNotifierProvider.family<
      TripDestinations,
      List<PlaceSnapshot>,
      EntityId
    >(TripDestinations.new);

/// Changes the destinations of a trip: a change shows at once and is saved
/// after it, one at a time. It lasts longer than the screen that shows the
/// list, so that "Restore" works also once that is closed.
// TODO(M6 F1.13): read the list again when a synchronised change arrives.
class TripDestinations extends AsyncNotifier<List<PlaceSnapshot>> {
  /// Creates the changes to the destinations of the trip [tripId].
  TripDestinations(this.tripId);

  /// The trip.
  final EntityId tripId;

  // The list shown is the saved one with the changes still to save on top.
  late List<PlaceSnapshot> _saved;
  final _unsaved = <DestinationsEdit>[];
  Future<void> _queue = Future<void>.value();

  @override
  Future<List<PlaceSnapshot>> build() async {
    final trips = await ref.watch(tripRepositoryProvider.future);
    return _saved = (await trips.trip(tripId))?.destinations ?? const [];
  }

  /// Applies [edit] to the list and saves it: true, or false if there was
  /// nothing left to change. If it cannot be saved it is undone, without the
  /// changes made after it, and this throws.
  Future<bool> change(DestinationsEdit edit) {
    _unsaved.add(edit);
    _show();
    final result = _queue.then((_) => _save(edit));
    // A failed change must not stop the ones after it.
    _queue = result.then<void>((_) {}, onError: (Object _) {});
    return result;
  }

  Future<bool> _save(DestinationsEdit edit) async {
    try {
      final destinations = edit(_saved);
      if (identical(destinations, _saved)) return false;
      final trips = await ref.read(tripRepositoryProvider.future);
      await trips.setDestinations(tripId, destinations);
      _saved = destinations;
    } finally {
      _unsaved.removeAt(0);
      _show();
    }
    ref
      ..invalidate(tripProvider(tripId))
      ..invalidate(tripSummariesProvider);
    return true;
  }

  void _show() =>
      state = AsyncData(_unsaved.fold(_saved, (list, edit) => edit(list)));
}

/// Reads and writes stops on the database of this device.
final stopRepositoryProvider = FutureProvider<StopRepository>(
  (ref) async => StopRepository(await ref.watch(entityStoreProvider.future)),
);

/// The stops of a day, in order.
final dayStopsProvider = FutureProvider.family<List<DayStop>, EntityId>(
  (ref, dayId) async =>
      (await ref.watch(stopRepositoryProvider.future)).stopsOfDay(dayId),
);

/// Where the search of a stop of a day starts from (F1.2): the last stop
/// with a position of that day or, without one, of the days before it;
/// otherwise the first destination of the trip with a position. Null when
/// there is none: the search looks everywhere.
final stopSearchStartProvider =
    FutureProvider.family<PlaceSnapshot?, ({EntityId tripId, EntityId dayId})>((
      ref,
      day,
    ) async {
      final days = await ref.watch(tripDaysProvider(day.tripId).future);
      final index = days.indexWhere((other) => other.id == day.dayId);
      for (final earlier in days.take(index + 1).toList().reversed) {
        final stops = await ref.watch(dayStopsProvider(earlier.id).future);
        for (final stop in stops.reversed) {
          if (stop.place?.coordinates != null) return stop.place;
        }
      }
      final trip = await ref.watch(tripProvider(day.tripId).future);
      return trip?.destinations
          .where((place) => place.coordinates != null)
          .firstOrNull;
    });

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
void refreshTrip(ProviderContainer container, EntityId tripId) {
  container
    ..invalidate(tripSummariesProvider)
    ..invalidate(tripProvider(tripId))
    ..invalidate(tripDaysProvider(tripId))
    ..invalidate(tripSegmentsProvider(tripId))
    ..invalidate(dayStopsProvider);
}
