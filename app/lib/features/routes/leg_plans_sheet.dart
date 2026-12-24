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
import '../day/schedule_text.dart';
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
}) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  builder: (_) =>
      LegPlansSheet(tripId: tripId, dayId: dayId, leg: leg, segment: segment),
);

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
    final messages = ref.read(messagesProvider);
    final navigator = Navigator.of(context);
    final container = ProviderScope.containerOf(context, listen: false);

    /// True if [action] was done; otherwise it says it was not.
    Future<bool> change(
      Future<void> Function(LegRepository legs) action,
    ) async {
      final saved = await messages.attempt(
        () async => action(await container.read(legRepositoryProvider.future)),
      );
      container.invalidate(dayLegsProvider(dayId));
      return saved;
    }

    // The sheet closes first: a second tap cannot close what is behind it.
    Future<void> use(DayLeg plan) async {
      navigator.pop();
      // What is written in the details is of the plan in use until now.
      final of = (current.from.slotId, current.to.slotId);
      if (!await messages.leave(navigator.context, of: of)) return;
      await change((legs) => legs.setActivePlan(plan.legId!));
    }

    Future<void> remove(DayLeg plan) async {
      navigator.pop();
      if (!await change((legs) => legs.deletePlan(plan.legId!))) return;
      showPlanRemoved(
        messages,
        l10n,
        plan.plan,
        restore: () async {
          final legs = await container.read(legRepositoryProvider.future);
          final restored = await legs.restorePlan(plan.legId!);
          container.invalidate(dayLegsProvider(dayId));
          return restored;
        },
      );
    }

    Future<void> save(LegMode mode) async {
      final legs = await container.read(legRepositoryProvider.future);
      await legs.addPlan(
        tripId: tripId,
        dayId: dayId,
        leg: current,
        mode: mode,
      );
      container.invalidate(dayLegsProvider(dayId));
    }

    Future<void> add() => showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => _ModeSheet(onAdd: save),
    );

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

/// The means of the alternative to add. It closes once [onAdd] has saved it;
/// if that throws, it says so and the user can try again.
class _ModeSheet extends ConsumerStatefulWidget {
  const _ModeSheet({required this.onAdd});

  final Future<void> Function(LegMode mode) onAdd;

  @override
  ConsumerState<_ModeSheet> createState() => _ModeSheetState();
}

class _ModeSheetState extends ConsumerState<_ModeSheet> {
  bool _saving = false;
  Widget? _problem;

  Future<void> _save(LegMode mode) async {
    // A second tap while the first one is being saved.
    if (_saving) return;
    _saving = true;
    final closed = await ref
        .read(messagesProvider)
        .attemptAndClose(context, () => widget.onAdd(mode));
    if (closed) return;
    setState(() {
      _saving = false;
      _problem = SaveProblem(AppLocalizations.of(context).changeError);
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    return SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Semantics(
                    header: true,
                    child: Text(
                      l10n.planAdd,
                      style: theme.textTheme.titleMedium,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(l10n.legMode, style: theme.textTheme.labelSmall),
                  const SizedBox(height: 4),
                  LegModeChips(keyPrefix: 'newPlanMode', onSelected: _save),
                ],
              ),
            ),
          ),
          ?_problem,
        ],
      ),
    );
  }
}
