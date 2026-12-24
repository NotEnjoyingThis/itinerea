// SPDX-License-Identifier: GPL-3.0-or-later

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/models/ids.dart';
import '../../core/models/stop.dart';
import '../../core/widgets/messages.dart';
import '../../l10n/generated/app_localizations.dart';
import '../day/leg_repository.dart';
import '../day/leg_row.dart';
import '../day/plans_list.dart';
import '../trips/trip_plan.dart';
import '../trips/trip_providers.dart';

/// Opens the alternatives of [leg], a leg of the day [dayId] of [segment]
/// (F1.6).
Future<void> showLegPlans(
  BuildContext context, {
  required EntityId tripId,
  required EntityId dayId,
  required DayLeg leg,
  required SegmentInfo segment,
}) {
  // Of who opens the sheet: on phones the details of a leg have their own,
  // and a message of the app would stay behind them.
  final messenger = ScaffoldMessenger.of(context);
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => LegPlansSheet(
      tripId: tripId,
      dayId: dayId,
      leg: leg,
      segment: segment,
      messenger: messenger,
    ),
  );
}

/// The plans of a leg, A to D (F1.6): each one with its means and how long it
/// takes. A tap puts one in use and closes the sheet, as for the plans of a
/// stop. Only the one in use is calculated: the others keep what they have.
class LegPlansSheet extends ConsumerWidget {
  /// Creates the plans of [leg].
  const LegPlansSheet({
    required this.tripId,
    required this.dayId,
    required this.leg,
    required this.segment,
    required this.messenger,
    super.key,
  });

  /// Trip of the leg.
  final EntityId tripId;

  /// Day of the leg.
  final EntityId dayId;

  /// The leg as the day showed it when the sheet opened.
  final DayLeg leg;

  /// Segment of the day, for the means of a plan nobody chose.
  final SegmentInfo segment;

  /// Where the messages show.
  final ScaffoldMessengerState messenger;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    // The leg as the day shows it now.
    final current =
        (ref.watch(dayLegsProvider(dayId)).value ?? const <DayLeg>[])
            .where(
              (other) =>
                  other.from.slotId == leg.from.slotId &&
                  other.to.slotId == leg.to.slotId,
            )
            .firstOrNull ??
        leg;
    final plans = [current, ...current.alternatives]
      ..sort((a, b) => a.plan.index.compareTo(b.plan.index));
    // Taken now: the actions go on after the sheet is closed.
    final navigator = Navigator.of(context);
    final container = ProviderScope.containerOf(context, listen: false);

    /// True if [action] was done; otherwise it says it was not.
    Future<bool> change(
      Future<void> Function(LegRepository legs) action,
    ) async {
      try {
        await action(await container.read(legRepositoryProvider.future));
        return true;
      } on Exception {
        messenger.showSnackBar(SnackBar(content: Text(l10n.changeError)));
        return false;
      } finally {
        container.invalidate(dayLegsProvider(dayId));
      }
    }

    // The sheet closes first: a second tap cannot close what is behind it.
    Future<void> use(DayLeg plan) async {
      navigator.pop();
      await change((legs) => legs.setActivePlan(plan.legId!));
    }

    Future<void> remove(DayLeg plan) async {
      navigator.pop();
      if (!await change((legs) => legs.deletePlan(plan.legId!))) return;
      showPlanRemoved(
        container.read(messagesProvider),
        l10n,
        plan.plan,
        restore: () async {
          var full = false;
          await change(
            (legs) async => full = !await legs.restorePlan(plan.legId!),
          );
          return !full;
        },
      );
    }

    Future<void> add() async {
      final mode = await showModalBottomSheet<LegMode>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        builder: (_) => const _ModeSheet(),
      );
      if (mode == null) return;
      await change(
        (legs) => legs.addPlan(
          tripId: tripId,
          dayId: dayId,
          leg: current,
          mode: mode,
        ),
      );
    }

    PlanTile tile(DayLeg plan) {
      final mode = plan.modeIn(segment);
      final (:text, :spoken) = mode == null
          ? (text: l10n.legDurationMissing, spoken: null)
          : legDurationText(l10n, plan, mode);
      final route = plan.countsRoute(mode) ? plan.route : null;
      // The honesty labels of the row (T4): a plan not in use keeps its route,
      // which can be old.
      final marks = [
        ?manualDurationText(l10n, plan),
        if (route != null) ...[
          if (route.editedByUser) l10n.legRouteEdited,
          if (plan.routeFit(mode) == RouteFit.otherPreferences)
            l10n.legRouteToRecalculate,
          if (route.isOldAt(DateTime.now()))
            l10n.legRouteComputedOn(routeDate(context, route)),
        ],
      ];
      return PlanTile(
        plan: plan.plan,
        inUse: plan.plan == current.plan,
        name: mode == null ? l10n.legChooseMode : legModeName(l10n, mode),
        details: [text, ...marks].join(' · '),
        spokenDetails: spoken == null ? null : [spoken, ...marks].join(' · '),
        onUse: () => use(plan),
        onRemove: () => remove(plan),
      );
    }

    return PlansList(
      title: l10n.stopPlans(0),
      subtitle: l10n.legPanelTitle(current.from.name, current.to.name),
      plans: [for (final plan in plans) tile(plan)],
      onAdd: add,
    );
  }
}

/// The means of the alternative to add.
class _ModeSheet extends StatelessWidget {
  const _ModeSheet();

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(
              header: true,
              child: Text(l10n.planAdd, style: theme.textTheme.titleMedium),
            ),
            const SizedBox(height: 16),
            Text(l10n.legMode, style: theme.textTheme.labelSmall),
            const SizedBox(height: 4),
            LegModeChips(
              keyPrefix: 'newPlanMode',
              onSelected: Navigator.of(context).pop,
            ),
          ],
        ),
      ),
    );
  }
}
