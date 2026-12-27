// SPDX-License-Identifier: GPL-3.0-or-later

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/database/database_providers.dart';
import '../../core/models/ids.dart';
import '../../core/models/stop.dart';
import '../../core/widgets/messages.dart';
import '../../l10n/generated/app_localizations.dart';
import '../routes/day_routes.dart';
import '../trips/trip_providers.dart';
import 'add_stop_sheet.dart';
import 'leg_repository.dart';
import 'place_details_actions.dart';
import 'plans_list.dart';
import 'stop_detail_panel.dart';
import 'stop_repository.dart';

/// Opens the plans of [stop], a stop of the day [dayId] (F1.6).
Future<void> showPlans(
  BuildContext context, {
  required EntityId tripId,
  required EntityId dayId,
  required DayStop stop,
}) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  builder: (_) => PlansSheet(tripId: tripId, dayId: dayId, stop: stop),
);

/// The plans of a stop, A to D (F1.6): the one in use, the alternatives,
/// and adding or removing one. A tap on a plan puts it in use and closes
/// the sheet (flow FL2). It asks before changing the plan of a stop already
/// visited, and before leaving without its places a route edited by hand.
class PlansSheet extends ConsumerWidget {
  /// Creates the plans of [stop].
  const PlansSheet({
    required this.tripId,
    required this.dayId,
    required this.stop,
    super.key,
  });

  /// Trip of the stop.
  final EntityId tripId;

  /// Day of the stop.
  final EntityId dayId;

  /// The stop as the day showed it when the sheet opened.
  final DayStop stop;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final slotId = stop.slotId;
    final plans = ref.watch(stopPlansProvider(slotId)).value ?? const [];
    final dayStops = ref.watch(dayStopsProvider(dayId)).value ?? const [];
    // The stop of the plan in use, as the day shows it now.
    final current =
        dayStops.where((other) => other.slotId == slotId).firstOrNull ?? stop;
    final language = Localizations.localeOf(context).languageCode;
    // Taken now: the actions go on after the sheet is closed.
    final messages = ref.read(messagesProvider);
    final navigator = Navigator.of(context);
    final container = ProviderScope.containerOf(context, listen: false);

    Future<StopRepository> stops() =>
        container.read(stopRepositoryProvider.future);

    void refresh() => container
      ..invalidate(stopPlansProvider(slotId))
      ..invalidate(dayStopsProvider(dayId));

    Future<void> use(DayStop plan) async {
      // A visited stop stays on the plan it was visited with, unless the
      // user says otherwise.
      if (current.status == StopStatus.visited) {
        final change = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: Text(l10n.planVisitedTitle),
            content: Text(l10n.planVisitedBody(current.plan.letter)),
            actions: [
              TextButton(
                key: const Key('cancelPlanChange'),
                onPressed: () => Navigator.of(context).pop(false),
                child: Text(l10n.actionCancel),
              ),
              FilledButton(
                key: const Key('confirmPlanChange'),
                onPressed: () => Navigator.of(context).pop(true),
                child: Text(l10n.planChange),
              ),
            ],
          ),
        );
        if (change != true) return;
      }
      final edited = [
        for (final leg
            in container.read(dayLegsProvider(dayId)).value ?? const <DayLeg>[])
          if (leg.losesEditedRoute(plan)) leg,
      ];
      bool? calculateAgain = false;
      if (edited.isNotEmpty) {
        if (!context.mounted) return;
        calculateAgain = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            scrollable: true,
            title: Text(l10n.planRouteEditedTitle),
            content: Text(
              l10n.planRouteEditedBody(
                plan.plan.letter,
                current.plan.letter,
                edited.length,
              ),
            ),
            actions: [
              TextButton(
                key: const Key('cancelPlanRoute'),
                onPressed: () => Navigator.of(context).pop(),
                child: Text(l10n.actionCancel),
              ),
              TextButton(
                key: const Key('keepPlanRoute'),
                onPressed: () => Navigator.of(context).pop(false),
                child: Text(l10n.planRouteEditedKeep(edited.length)),
              ),
              FilledButton(
                key: const Key('recalculatePlanRoute'),
                onPressed: () => Navigator.of(context).pop(true),
                child: Text(l10n.legRouteRecalculate),
              ),
            ],
          ),
        );
        if (calculateAgain == null) return;
      }
      final forgotten = calculateAgain ? edited : const <DayLeg>[];
      if (!navigator.mounted) return;
      // The sheet closes first: a second tap cannot close what is behind it.
      navigator.pop();
      // What is written in the details is of the plan in use until now.
      if (!await messages.leave(navigator.context, of: slotId)) return;
      // Kept: a "Recalculate" asked before no longer replaces it.
      final routes = dayRoutesProvider((tripId: tripId, dayId: dayId));
      final takeBack = [
        if (!calculateAgain && container.read(routes.exists))
          for (final leg in edited)
            container.read(routes.notifier).leaveToUser(leg),
      ];
      final changed = await messages.attempt(() async {
        final store = await container.read(entityStoreProvider.future);
        final legs = await container.read(legRepositoryProvider.future);
        final saved = await stops();
        // Together: never a plan with the routes of another.
        await store.atomically(() async {
          await saved.setActivePlan(slotId, plan.plan);
          // Forgotten rather than asked again: the day calculates the new one
          // also after a "Retry", or the next time it is opened.
          for (final leg in forgotten) {
            await legs.clearRoute(leg);
          }
        });
      });
      if (!changed) {
        for (final one in takeBack) {
          one();
        }
      }
      refresh();
    }

    Future<void> save(NewStop choice) async {
      final stopId = EntityId.generate();
      await (await stops()).addPlan(
        tripId: tripId,
        slotId: slotId,
        stopId: stopId,
        name: choice.name,
        place: choice.place,
      );
      refresh();
      if (choice.place?.osmId case final String osmId) {
        fillPlaceDetailsLater(
          container,
          stopId: stopId,
          osmId: osmId,
          language: language,
        );
      }
    }

    Future<void> add() => showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => AddStopSheet(
        tripId: tripId,
        dayId: dayId,
        title: l10n.planAdd,
        onAdd: save,
      ),
    );

    Future<void> remove(DayStop plan) async {
      navigator.pop();
      final removed = await messages.attempt(
        () async => (await stops()).deletePlan(plan.stopId),
      );
      refresh();
      if (!removed) return;
      showPlanRemoved(
        messages,
        l10n,
        plan.plan,
        restore: () async {
          final restored = await (await stops()).restorePlan(plan.stopId);
          refresh();
          return restored;
        },
      );
    }

    return PlansList(
      title: l10n.plansTitle(current.name),
      plans: [
        for (final plan in plans)
          PlanTile(
            plan: plan.plan,
            inUse: plan.plan == current.plan,
            name: plan.name,
            details: formatDuration(l10n, plan.durationMin),
            onUse: () => use(plan),
            onRemove: () => remove(plan),
          ),
      ],
      onAdd: add,
    );
  }
}
