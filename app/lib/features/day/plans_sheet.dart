// SPDX-License-Identifier: GPL-3.0-or-later

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/models/ids.dart';
import '../../core/models/stop.dart';
import '../../l10n/generated/app_localizations.dart';
import '../trips/trip_providers.dart';
import 'add_stop_sheet.dart';
import 'leg_repository.dart';
import 'place_details_actions.dart';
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

  static String _letter(Plan plan) => plan.name.toUpperCase();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final slotId = stop.slotId;
    final plans = ref.watch(stopPlansProvider(slotId)).value ?? const [];
    final dayStops = ref.watch(dayStopsProvider(dayId)).value ?? const [];
    // The stop of the plan in use, as the day shows it now.
    final current =
        dayStops.where((other) => other.slotId == slotId).firstOrNull ?? stop;
    final near = lastPosition(dayStops);
    final language = Localizations.localeOf(context).languageCode;
    // Taken now: the actions go on after the sheet is closed.
    final messenger = ScaffoldMessenger.of(context);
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
            content: Text(l10n.planVisitedBody(_letter(current.plan))),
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
                _letter(plan.plan),
                _letter(current.plan),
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
      await (await stops()).setActivePlan(slotId, plan.plan);
      if (calculateAgain) {
        // Forgotten rather than asked again: the day calculates the new one
        // also after a "Retry", or the next time it is opened.
        final legs = await container.read(legRepositoryProvider.future);
        for (final leg in edited) {
          await legs.clearRoute(leg);
        }
      }
      refresh();
      navigator.pop();
    }

    Future<void> add() async {
      final choice = await showModalBottomSheet<NewStop>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        builder: (_) => AddStopSheet(title: l10n.planAdd, near: near),
      );
      if (choice == null) return;
      await (await stops()).addPlan(
        tripId: tripId,
        slotId: slotId,
        name: choice.name,
        place: choice.place,
      );
      refresh();
      if (choice.place?.osmId case final String osmId) {
        fillPlaceDetailsLater(
          container,
          slotId: slotId,
          osmId: osmId,
          language: language,
        );
      }
    }

    Future<void> remove(DayStop plan) async {
      await (await stops()).deletePlan(plan.stopId);
      refresh();
      navigator.pop();
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(l10n.planRemoved(_letter(plan.plan))),
            action: SnackBarAction(
              label: l10n.actionRestore,
              onPressed: () async {
                final restored = await (await stops()).restorePlan(plan.stopId);
                refresh();
                if (!restored) {
                  messenger.showSnackBar(
                    SnackBar(content: Text(l10n.planRestoreFull)),
                  );
                }
              },
            ),
          ),
        );
    }

    return SafeArea(
      child: ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.symmetric(vertical: 8),
        children: [
          ListTile(
            title: Semantics(
              header: true,
              child: Text(
                l10n.plansTitle(current.name),
                style: theme.textTheme.titleMedium,
              ),
            ),
          ),
          for (final plan in plans)
            ListTile(
              key: Key('plan-${plan.plan.name}'),
              selected: plan.plan == current.plan,
              // The plan in use has the soft accent (docs/DESIGN.md).
              selectedTileColor: theme.colorScheme.primaryContainer,
              leading: CircleAvatar(
                radius: 16,
                child: Text(_letter(plan.plan)),
              ),
              title: Text(plan.name),
              subtitle: Text(
                [
                  l10n.planLabel(_letter(plan.plan)),
                  if (plan.plan == current.plan) l10n.planInUse,
                  formatDuration(l10n, plan.durationMin),
                ].join(' · '),
              ),
              trailing: plan.plan == current.plan
                  ? const Icon(Icons.check_rounded)
                  : IconButton(
                      key: Key('removePlan-${plan.plan.name}'),
                      tooltip: l10n.planRemove,
                      onPressed: () => remove(plan),
                      icon: const Icon(Icons.delete_outline_rounded),
                    ),
              onTap: plan.plan == current.plan ? null : () => use(plan),
            ),
          if (plans.length < Plan.values.length)
            ListTile(
              key: const Key('addPlan'),
              leading: const Icon(Icons.add_rounded),
              title: Text(l10n.planAdd),
              onTap: add,
            ),
        ],
      ),
    );
  }
}
