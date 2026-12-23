// SPDX-License-Identifier: GPL-3.0-or-later

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/models/ids.dart';
import '../../core/models/stop.dart';
import '../../core/models/time.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/honesty_label.dart';
import '../../l10n/generated/app_localizations.dart';
import '../day/day_schedule.dart';
import '../day/leg_repository.dart';
import '../day/leg_row.dart';
import '../day/schedule_text.dart';
import '../day/stop_detail_panel.dart' show formatDuration;
import '../navigate/navigator_links.dart';
import '../navigate/navigator_sheet.dart';
import '../trips/trip_plan.dart';
import '../trips/trip_providers.dart';
import 'day_routes.dart';
import 'edit_route_screen.dart';
import 'leg_plans_sheet.dart';
import 'route_preferences.dart';

/// Details of a leg (S05): its means, its calculated route (F1.5), "Open in a
/// navigation app" (F1.12), its duration and, for a means with a timetable,
/// its departure, each saved as soon as it changes (F1.4).
///
/// Shown as a panel from the bottom on phones and beside the day on wide
/// screens, like the details of a stop (PRD 7.1).
class LegPanel extends ConsumerWidget {
  /// Creates the details of the leg from [fromSlotId] to [toSlotId] of
  /// [dayId], a day of [segment].
  const LegPanel({
    required this.tripId,
    required this.dayId,
    required this.fromSlotId,
    required this.toSlotId,
    required this.segment,
    required this.onClose,
    super.key,
  });

  /// Trip the leg belongs to.
  final EntityId tripId;

  /// Day the leg is in.
  final EntityId dayId;

  /// Position the leg starts from.
  final EntityId fromSlotId;

  /// Position the leg ends at.
  final EntityId toSlotId;

  /// Segment of the day, for the means of a leg nobody chose.
  final SegmentInfo segment;

  /// Closes the panel.
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final quiet = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final day = ref
        .watch(tripDaysProvider(tripId))
        .value
        ?.where((candidate) => candidate.id == dayId)
        .firstOrNull;
    final stops = ref.watch(dayStopsProvider(dayId)).value ?? const [];
    final scheduled =
        scheduleDay(
              stops: stops,
              date: day?.date,
              dayStart: day?.startTime,
              legs: ref.watch(dayLegsProvider(dayId)).value ?? const [],
              segment: segment,
            )
            .map((stop) => stop.legBefore)
            .nonNulls
            .where(
              (candidate) =>
                  candidate.leg.from.slotId == fromSlotId &&
                  candidate.leg.to.slotId == toSlotId,
            )
            .firstOrNull;
    // The two stops are no longer neighbours: nothing to show.
    if (scheduled == null) return const SizedBox.shrink();
    final leg = scheduled.leg;
    final mode = scheduled.mode;
    final defaultMode = leg.defaultModeIn(segment);
    final departure = (leg.chosenMode?.hasTimetable ?? false)
        ? leg.departureTime
        : null;
    final routes = dayRoutesProvider((tripId: tripId, dayId: dayId));
    final routeStatus = ref.watch(routes).statuses[leg.routeRequest(mode)];

    // Taken now: a field also saves when it loses the focus, which happens
    // while the panel is being closed, and by then this widget may be gone.
    final messenger = ScaffoldMessenger.of(context);
    final container = ProviderScope.containerOf(context, listen: false);

    Future<void> change(
      Future<void> Function(LegRepository legs) action,
    ) async {
      try {
        await action(await container.read(legRepositoryProvider.future));
      } on Exception {
        messenger.showSnackBar(SnackBar(content: Text(l10n.changeError)));
      }
      container.invalidate(dayLegsProvider(dayId));
    }

    // A new means removes what was entered by hand for the old one, with
    // "Restore" as for a deleted stop (PRD 9.5).
    Future<void> chooseMode(LegMode chosen) => change((legs) async {
      final previous = await legs.setMode(
        tripId: tripId,
        dayId: dayId,
        leg: leg,
        mode: chosen,
      );
      if (previous == null) return;
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              previous.manualDuration == ManualDuration.none
                  ? l10n.legDepartureCleared
                  : l10n.legDurationCleared,
            ),
            action: SnackBarAction(
              label: l10n.actionRestore,
              onPressed: () => change(
                (legs) => legs.restore(
                  tripId: tripId,
                  dayId: dayId,
                  previous: previous,
                ),
              ),
            ),
          ),
        );
    });

    Future<void> chooseDeparture() async {
      final at = departure?.minuteOfDay ?? scheduled.departure;
      final picked = await showTimePicker(
        context: context,
        initialTime: TimeOfDay(hour: at ~/ 60 % 24, minute: at % 60),
        helpText: l10n.legSetDeparture,
      );
      if (picked == null) return;
      await change(
        (legs) =>
            legs.setDepartureTime(leg, LocalTime(picked.hour, picked.minute)),
      );
    }

    final manualLabel = manualDurationLabel(l10n, leg);
    return SingleChildScrollView(
      key: Key('legDetail-${fromSlotId.value}-${toSlotId.value}'),
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(child: LegTitle(leg)),
              IconButton(
                key: const Key('closeLegDetail'),
                tooltip: l10n.actionClose,
                onPressed: onClose,
                icon: const Icon(Icons.close_rounded),
              ),
            ],
          ),
          for (final warning in scheduled.warnings)
            WarningLine.of(context, warning),
          if (mode != null && scheduled.durationMin != null)
            timesText(
              context,
              (clock) => l10n.legTimes(
                clock(scheduled.departure),
                clock(scheduled.arrival),
              ),
              key: const Key('legTimes'),
              style: AppTheme.numbers(context),
            ),
          const SizedBox(height: 20),
          Text(l10n.legMode, style: theme.textTheme.labelSmall),
          const SizedBox(height: 4),
          LegModeChips(
            keyPrefix: 'legMode',
            selected: mode,
            onSelected: chooseMode,
          ),
          const SizedBox(height: 4),
          if (defaultMode != null)
            Text(
              l10n.legDefaultMode(legModeName(l10n, defaultMode)),
              key: const Key('legDefaultMode'),
              style: quiet,
            )
          else if (leg.chosenMode == null)
            Text(l10n.legFarApart, key: const Key('legFarApart'), style: quiet),
          if (mode != null && mode.hasRoute) ...[
            const SizedBox(height: 20),
            _RouteSection(
              key: const Key('legRoute'),
              leg: leg,
              mode: mode,
              status: routeStatus,
              onRecalculate: () =>
                  ref.read(routes.notifier).recalculate(leg, mode),
              onUseCalculated: () => change((legs) => legs.clearDuration(leg)),
              onEdit: () => openEditRoute(
                context,
                tripId: tripId,
                dayId: dayId,
                leg: leg,
                segment: segment,
                number:
                    stops.indexWhere((stop) => stop.slotId == fromSlotId) + 1,
              ),
            ),
          ],
          const SizedBox(height: 12),
          _OpenInNavigator(leg: leg, mode: mode),
          if (mode == LegMode.car || mode == LegMode.motorbike) ...[
            const SizedBox(height: 20),
            LegRoutePreferences(
              key: const Key('legRoutePreferences'),
              own: leg.routeProfile,
              trip: leg.tripProfile,
              mode: mode!,
              onChange: (profile) => change(
                (legs) => legs.setRouteProfile(
                  tripId: tripId,
                  dayId: dayId,
                  leg: leg,
                  profile: profile,
                ),
              ),
            ),
          ],
          const SizedBox(height: 12),
          // Also to add the first alternative (F1.6).
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton.icon(
              key: const Key('legPlans'),
              onPressed: () => showLegPlans(
                context,
                tripId: tripId,
                dayId: dayId,
                leg: leg,
                segment: segment,
              ),
              icon: const Icon(Icons.alt_route_rounded),
              label: Text(l10n.stopPlans(leg.alternatives.length)),
            ),
          ),
          const SizedBox(height: 12),
          // A wrap: with large text the label goes under "Duration".
          Wrap(
            spacing: 8,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(l10n.legDuration, style: theme.textTheme.labelSmall),
              ?manualLabel,
            ],
          ),
          const SizedBox(height: 8),
          if (mode == null)
            Text(l10n.legChooseModeFirst, style: quiet)
          else
            _DurationFields(
              key: const Key('legDuration'),
              minutes: leg.durationMin,
              onCommit: (minutes) => change(
                (legs) => minutes == null
                    ? legs.clearDuration(leg)
                    : legs.setDuration(
                        tripId: tripId,
                        dayId: dayId,
                        leg: leg,
                        mode: mode,
                        minutes: minutes,
                      ),
              ),
            ),
          if (leg.manualDuration == ManualDuration.toCheck) ...[
            const SizedBox(height: 8),
            WarningLine(l10n.legDurationToCheck),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton(
                key: const Key('legDurationConfirm'),
                onPressed: () => change((legs) => legs.confirmDuration(leg)),
                child: Text(l10n.legDurationConfirm),
              ),
            ),
          ],
          if (leg.chosenMode?.hasTimetable ?? false) ...[
            const SizedBox(height: 20),
            Text(l10n.legDeparture, style: theme.textTheme.labelSmall),
            const SizedBox(height: 4),
            Row(
              children: [
                Flexible(
                  child: Tooltip(
                    message: l10n.legSetDeparture,
                    child: TextButton(
                      key: const Key('legDeparture'),
                      onPressed: chooseDeparture,
                      // As the day counts it: "(+1)" after midnight.
                      child: departure == null
                          ? Text(l10n.legNoDeparture)
                          : timesText(
                              context,
                              (clock) => clock(scheduled.departure),
                              style: AppTheme.numbers(context),
                            ),
                    ),
                  ),
                ),
                if (departure != null)
                  IconButton(
                    key: const Key('legClearDeparture'),
                    tooltip: l10n.legClearDeparture,
                    onPressed: () =>
                        change((legs) => legs.setDepartureTime(leg, null)),
                    icon: const Icon(Icons.close_rounded),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// "Open in a navigation app" for a leg travelled by [mode] (F1.12); when it
/// cannot be opened, the button is off and the reason is under it.
class _OpenInNavigator extends StatelessWidget {
  const _OpenInNavigator({required this.leg, required this.mode});

  final DayLeg leg;
  final LegMode? mode;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final way = legToOpen(leg, mode);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        OutlinedButton.icon(
          key: const Key('legOpenInNavigator'),
          onPressed: way == null
              ? null
              : () => showNavigatorSheet(
                  context,
                  RouteTarget(
                    title: l10n.legPanelTitle(leg.from.name, leg.to.name),
                    sections: [way],
                  ),
                ),
          icon: const Icon(Icons.navigation_outlined),
          label: Text(l10n.openInNavigator),
        ),
        if (way == null)
          Text(
            mode == LegMode.plane ? l10n.navigatorFlight : l10n.legOpenNoPlaces,
            key: const Key('legOpenWhyNot'),
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
      ],
    );
  }
}

/// The calculated route of a leg travelled by [mode] (F1.5): where its
/// calculation stands, its distance and duration with their source (T4),
/// its warnings, and what can be done about it.
class _RouteSection extends StatelessWidget {
  const _RouteSection({
    required this.leg,
    required this.mode,
    required this.status,
    required this.onRecalculate,
    required this.onUseCalculated,
    required this.onEdit,
    super.key,
  });

  final DayLeg leg;
  final LegMode mode;

  /// Where its calculation stands while the day is open.
  final LegRouteStatus? status;

  /// Calculates the route again, at once.
  final VoidCallback onRecalculate;

  /// Removes the duration entered by hand.
  final VoidCallback onUseCalculated;

  /// Opens the screen where the route is edited (S07).
  final VoidCallback onEdit;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final quiet = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final route = leg.route;
    final fit = leg.routeFit(mode);
    // Shown also under a duration entered by hand, which wins.
    final current =
        route != null &&
        (fit == RouteFit.fits || fit == RouteFit.otherPreferences);
    final status = this.status;
    final calculating = status == LegRouteStatus.calculating;
    final problem = status == null ? null : legRouteProblem(l10n, status, mode);
    final edited = route != null && route.editedByUser;
    // Only the user replaces a route edited by hand: "Recalculate" gives the
    // proposed one, "Edit route" keeps its waypoints.
    final editedStale = edited && !current;
    final outdated = route != null && (edited || route.isOldAt(DateTime.now()));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(l10n.legRoute, style: theme.textTheme.labelSmall),
        const SizedBox(height: 4),
        if (leg.routeRequest(mode) == null)
          Text(l10n.legRouteNoPlaces, style: quiet)
        else ...[
          if (calculating)
            Row(
              children: [
                const SizedBox.square(
                  dimension: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
                const SizedBox(width: 8),
                Flexible(child: Text(l10n.legRouteCalculating)),
              ],
            )
          else if (problem != null)
            WarningLine(problem)
          else if (!current)
            Text(
              editedStale
                  ? l10n.legRouteEditedStale
                  : fit == RouteFit.stale
                  ? l10n.legRouteToRecalculate
                  : l10n.legRouteToCalculate,
              style: quiet,
            ),
          if (current) ...[
            if (edited)
              Wrap(
                spacing: 8,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  HonestyLabel(l10n.legRouteEdited),
                  Text(l10n.legRouteWaypoints(route.waypoints.length)),
                ],
              ),
            if (fit == RouteFit.otherPreferences && !calculating)
              HonestyLabel(l10n.legRouteToRecalculate),
            Text(l10n.legRouteDistance(formatDistance(l10n, route.distanceM))),
            Text(
              l10n.legRouteDuration(formatDuration(l10n, route.durationMin)),
            ),
            if (curvyExtraText(l10n, route) case final extra?) Text(extra),
            for (final warning in routeWarnings(l10n, route))
              WarningLine(warning),
            const SizedBox(height: 4),
            Text(
              l10n.legRouteSource(
                l10n.routingServiceName,
                routeDate(context, route),
              ),
              key: const Key('legRouteSource'),
              style: quiet,
            ),
            Text(l10n.osmAttribution, style: quiet),
          ],
          Wrap(
            spacing: 8,
            children: [
              if (!calculating)
                if (problem != null || (!current && !editedStale))
                  TextButton(
                    key: const Key('legRouteRetry'),
                    onPressed: onRecalculate,
                    child: Text(l10n.retry),
                  )
                else if (current && !edited && route.curvyMissing)
                  TextButton(
                    key: const Key('legRouteCurvyRetry'),
                    onPressed: onRecalculate,
                    child: Text(l10n.legRouteCurvyRetry),
                  )
                else if (outdated)
                  TextButton(
                    key: const Key('legRouteRecalculate'),
                    onPressed: onRecalculate,
                    child: Text(l10n.legRouteRecalculate),
                  ),
              if (current && leg.manualDuration != ManualDuration.none)
                TextButton(
                  key: const Key('legRouteUseCalculated'),
                  onPressed: onUseCalculated,
                  child: Text(l10n.legRouteUseCalculated),
                ),
            ],
          ),
          const SizedBox(height: 4),
          FilledButton.icon(
            key: const Key('legEditRoute'),
            onPressed: onEdit,
            icon: const Icon(Icons.edit_road_rounded),
            label: Text(l10n.screenEditRoute),
          ),
        ],
      ],
    );
  }
}

/// The duration of a leg in hours and minutes, saved when the user leaves
/// both fields or presses "done"; empty fields remove it. Wrong values stay
/// in the fields with the reason, without saving (docs/DESIGN.md, 6).
class _DurationFields extends StatefulWidget {
  const _DurationFields({
    required this.minutes,
    required this.onCommit,
    super.key,
  });

  /// The saved duration, in minutes; null when there is none.
  final int? minutes;

  /// Saves a new duration, or removes it with null.
  final Future<void> Function(int? minutes) onCommit;

  @override
  State<_DurationFields> createState() => _DurationFieldsState();
}

class _DurationFieldsState extends State<_DurationFields> {
  late final _hours = TextEditingController(text: _hoursOf(widget.minutes));
  late final _minutes = TextEditingController(text: _minutesOf(widget.minutes));
  late final _hoursFocus = FocusNode()..addListener(_onFocusChange);
  late final _minutesFocus = FocusNode()..addListener(_onFocusChange);
  // True while the user is in one of the fields. Once they go away their
  // focus no longer says it.
  var _editing = false;
  late AppLocalizations _l10n;
  String? _error;
  // Duration being saved: "done" on the keyboard and the loss of focus that
  // follows it must not save it twice.
  ({int? minutes})? _saving;
  // How many saves are running: [_saving] ends with the last of them,
  // whatever the order they end in.
  var _running = 0;

  static String _hoursOf(int? minutes) =>
      minutes == null ? '' : '${minutes ~/ 60}';

  static String _minutesOf(int? minutes) =>
      minutes == null ? '' : '${minutes % 60}';

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _l10n = AppLocalizations.of(context);
  }

  @override
  void didUpdateWidget(_DurationFields old) {
    super.didUpdateWidget(old);
    if (widget.minutes == old.minutes) return;
    if (_saving?.minutes == widget.minutes) _saving = null;
    // A change that arrived from elsewhere shows up, unless the user is
    // typing here.
    if (!_editing) {
      _hours.text = _hoursOf(widget.minutes);
      _minutes.text = _minutesOf(widget.minutes);
      _saving = null;
    }
  }

  @override
  void dispose() {
    // The details closed around the user: beside the day they go at once,
    // before the fields lose the focus.
    if (_editing) unawaited(_commit(closing: true));
    for (final focus in [_hoursFocus, _minutesFocus]) {
      focus
        ..removeListener(_onFocusChange)
        ..dispose();
    }
    _hours.dispose();
    _minutes.dispose();
    super.dispose();
  }

  // Going from one field to the other is not leaving the duration.
  void _onFocusChange() {
    _editing = _hoursFocus.hasFocus || _minutesFocus.hasFocus;
    if (!_editing) unawaited(_commit());
  }

  Future<void> _commit({bool closing = false}) async {
    final hoursText = _hours.text.trim();
    final minutesText = _minutes.text.trim();
    int? total;
    String? error;
    if (hoursText.isNotEmpty || minutesText.isNotEmpty) {
      final hours = int.tryParse(hoursText.isEmpty ? '0' : hoursText) ?? 0;
      final minutes = int.tryParse(minutesText.isEmpty ? '0' : minutesText);
      if (minutes == null || minutes > 59) {
        error = _l10n.legMinutesWrong;
      } else if (hours * 60 + minutes > LegRepository.maxDurationMin) {
        error = _l10n.legDurationTooLong;
      } else {
        total = hours * 60 + minutes;
      }
    }
    if (mounted && !closing) setState(() => _error = error);
    // The duration the leg is getting: the one being saved, otherwise the
    // saved one. Only another one is saved, and the last one entered wins.
    final current = switch (_saving) {
      (minutes: final saving) => saving,
      null => widget.minutes,
    };
    if (error != null || total == current) return;
    _saving = (minutes: total);
    _running++;
    try {
      await widget.onCommit(total);
    } finally {
      // Saved or not: after an error the same duration can be saved again.
      // A save that ends while another runs leaves that one pending.
      if (--_running == 0) _saving = null;
    }
  }

  Widget _field({
    required Key key,
    required TextEditingController controller,
    required FocusNode focus,
    required String label,
  }) => TextField(
    key: key,
    controller: controller,
    focusNode: focus,
    keyboardType: TextInputType.number,
    inputFormatters: [
      FilteringTextInputFormatter.digitsOnly,
      LengthLimitingTextInputFormatter(2),
    ],
    textInputAction: TextInputAction.done,
    decoration: InputDecoration(
      labelText: label,
      border: const OutlineInputBorder(),
    ),
    onSubmitted: (_) => _commit(),
  );

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: _field(
                key: const Key('legHours'),
                controller: _hours,
                focus: _hoursFocus,
                label: l10n.legHours,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _field(
                key: const Key('legMinutes'),
                controller: _minutes,
                focus: _minutesFocus,
                label: l10n.legMinutes,
              ),
            ),
          ],
        ),
        if (_error case final String error)
          Padding(
            padding: const EdgeInsets.only(top: 4, left: 12),
            child: Text(
              error,
              key: const Key('legDurationError'),
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.error,
              ),
            ),
          ),
      ],
    );
  }
}
