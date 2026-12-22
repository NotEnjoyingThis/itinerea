// SPDX-License-Identifier: GPL-3.0-or-later

// The plans A to D (F1.6) as they are saved, the same way for stops and for
// legs (PRD 8.3): an entity per plan, under a position of the day that says
// which one is in use.

import '../../core/database/entity_store.dart';
import '../../core/models/ids.dart';
import '../../core/models/stop.dart';

/// The plan written as [value]; the first one when it is missing or not
/// known.
Plan savedPlan(Object? value) => Plan.values.asNameMap()[value] ?? Plan.a;

/// The first letter none of [plans] has; null when all are taken.
Plan? freePlan(Iterable<StoredEntity> plans) {
  final taken = {for (final plan in plans) savedPlan(plan.fields['plan'])};
  return Plan.values.where((plan) => !taken.contains(plan)).firstOrNull;
}

/// Removes the alternative [id] of a stop or of a leg; [restoreSavedPlan]
/// brings it back.
///
/// Throws a [StateError] for the plan in use: another one is chosen first.
Future<void> deleteSavedPlan(EntityStore store, EntityId id) =>
    store.atomically(() async {
      final plan = await store.read(id);
      if (plan == null || plan.isDeleted) {
        throw StateError('Plan ${id.value} does not exist');
      }
      final position = await store.read(plan.parentId!);
      if (position != null &&
          savedPlan(position.fields['activePlan']) ==
              savedPlan(plan.fields['plan'])) {
        throw StateError('The plan in use cannot be removed');
      }
      await store.delete(id);
    });

/// Brings back the removed alternative [id] (PRD 9.5). If its letter went to
/// another plan in the meantime, it takes the first free one.
///
/// Returns false, changing nothing, if there are already 4 plans.
Future<bool> restoreSavedPlan(
  EntityStore store,
  EntityId id,
) => store.atomically(() async {
  final removed = await store.read(id);
  if (removed == null || !removed.isDeleted) {
    throw StateError('Plan ${id.value} is not removed');
  }
  final others = await store.list(removed.entity, parentId: removed.parentId);
  final letter = savedPlan(removed.fields['plan']);
  final plan = others.any((other) => savedPlan(other.fields['plan']) == letter)
      ? freePlan(others)
      : letter;
  if (plan == null) return false;
  await store.restore(id);
  if (plan != letter) await store.set(id, {'plan': plan.name});
  return true;
});
