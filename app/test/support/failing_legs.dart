// SPDX-License-Identifier: GPL-3.0-or-later

import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:itinerea/core/database/database_providers.dart';
import 'package:itinerea/core/models/ids.dart';
import 'package:itinerea/core/models/stop.dart';
import 'package:itinerea/features/day/leg_repository.dart';
import 'package:itinerea/features/day/stop_repository.dart';
import 'package:itinerea/features/trips/trip_providers.dart';

/// The legs on the database of the app, as a failing disk leaves them:
/// with [reads] no leg can be read; the first [saves] durations entered by
/// hand are not saved.
Override failingLegs({bool reads = false, int saves = 0}) =>
    legRepositoryProvider.overrideWith(
      (ref) async => _FailingLegs(
        await ref.watch(entityStoreProvider.future),
        reads: reads,
        saves: saves,
      ),
    );

/// The legs on the database of the app; those of a day are read only after
/// what [ready] gives for it, if anything.
Override lateLegs(Future<void>? Function(EntityId dayId) ready) =>
    legRepositoryProvider.overrideWith(
      (ref) async =>
          _LateLegs(await ref.watch(entityStoreProvider.future), ready),
    );

class _LateLegs extends LegRepository {
  _LateLegs(super.store, this._ready);

  final Future<void>? Function(EntityId dayId) _ready;

  @override
  Future<List<DayLeg>> legsOfDay(EntityId dayId, List<DayStop> stops) async {
    await _ready(dayId);
    return super.legsOfDay(dayId, stops);
  }
}

class _FailingLegs extends LegRepository {
  _FailingLegs(super.store, {required this.reads, required this.saves});

  final bool reads;
  int saves;

  @override
  Future<List<DayLeg>> legsOfDay(EntityId dayId, List<DayStop> stops) => reads
      // An error, not an exception: Riverpod does not try it again, so the
      // failure shows at once.
      ? Future.error(StateError('The legs cannot be read'))
      : super.legsOfDay(dayId, stops);

  @override
  Future<void> setDuration({
    required EntityId tripId,
    required EntityId dayId,
    required DayLeg leg,
    required LegMode mode,
    required int minutes,
    DateTime? now,
  }) async {
    if (saves > 0) {
      saves--;
      throw Exception('The disk is full');
    }
    await super.setDuration(
      tripId: tripId,
      dayId: dayId,
      leg: leg,
      mode: mode,
      minutes: minutes,
      now: now,
    );
  }
}
