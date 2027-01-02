// SPDX-License-Identifier: GPL-3.0-or-later

import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart' hide Route;

import '../../core/models/route.dart';
import '../../core/models/stop.dart';
import '../../core/net/http_transport.dart';
import '../../core/widgets/honesty_label.dart';
import '../../l10n/generated/app_localizations.dart';
import '../routes/day_routes.dart';
import 'day_schedule.dart';
import 'leg_repository.dart';
import 'schedule_text.dart';
import 'stop_detail_panel.dart';

/// The icon of a means of transport; a question mark while it is to be
/// chosen.
IconData legModeIcon(LegMode? mode) => switch (mode) {
  null => Icons.help_outline_rounded,
  LegMode.walk => Icons.directions_walk_rounded,
  LegMode.car => Icons.directions_car_rounded,
  LegMode.motorbike => Icons.two_wheeler_rounded,
  LegMode.bike => Icons.directions_bike_rounded,
  LegMode.bus => Icons.directions_bus_rounded,
  LegMode.train => Icons.train_rounded,
  LegMode.metro => Icons.subway_rounded,
  LegMode.tram => Icons.tram_rounded,
  LegMode.ferry => Icons.directions_boat_rounded,
  LegMode.plane => Icons.flight_rounded,
  LegMode.taxi => Icons.local_taxi_rounded,
  LegMode.other => Icons.commute_rounded,
};

/// The name of a means of transport.
String legModeName(AppLocalizations l10n, LegMode mode) => switch (mode) {
  LegMode.walk => l10n.legModeWalk,
  LegMode.car => l10n.legModeCar,
  LegMode.motorbike => l10n.legModeMotorbike,
  LegMode.bike => l10n.legModeBike,
  LegMode.bus => l10n.legModeBus,
  LegMode.train => l10n.legModeTrain,
  LegMode.metro => l10n.legModeMetro,
  LegMode.tram => l10n.legModeTram,
  LegMode.ferry => l10n.legModeFerry,
  LegMode.plane => l10n.legModePlane,
  LegMode.taxi => l10n.legModeTaxi,
  LegMode.other => l10n.legModeOther,
};

/// A distance in words: "4 m", "350 m", "1.5 km", "80 km".
String formatDistance(AppLocalizations l10n, int metres) {
  final tens = (metres / 10).round() * 10;
  // A few metres as they are: "0 m" would say there are none.
  if (tens < 1000) return l10n.distanceMetres(tens == 0 ? metres : tens);
  final km = metres / 1000;
  return l10n.distanceKilometres(km < 10 ? (km * 10).round() / 10 : km.round());
}

/// Why the route of a leg travelled by [mode] is missing; null while it is
/// being calculated.
String? legRouteProblem(
  AppLocalizations l10n,
  LegRouteStatus status,
  LegMode mode,
) => switch (status) {
  LegRouteStatus.calculating => null,
  LegRouteStatus.tooLong => l10n.legRouteTooLong,
  LegRouteStatus.unconnected => l10n.legRouteUnconnected(mode.name),
  LegRouteStatus.noRoadNearby => l10n.legRouteNoRoadNearby(mode.name),
  LegRouteStatus.noRoute => l10n.legRouteNoRoute(mode.name),
  LegRouteStatus.failed => l10n.legRouteFailed,
};

/// Why the routes of a day are not calculated, once [reason] stopped them.
String routesStoppedText(AppLocalizations l10n, ServiceFailureKind reason) =>
    reason == ServiceFailureKind.busy
    ? l10n.dayRoutesBusy
    : l10n.dayRoutesNoConnection;

/// The warnings of a calculated [route] (F1.5): unpaved roads, roads it
/// uses though its preferences avoid them, a curvy route not found.
List<String> routeWarnings(AppLocalizations l10n, Route route) => [
  if (route.unpavedM > 0)
    l10n.legRouteUnpaved(formatDistance(l10n, route.unpavedM)),
  for (final (road, metres) in route.avoidsNotKept)
    l10n.legRouteAvoidNotKept(road.name, formatDistance(l10n, metres)),
  if (route.curvyMissing) l10n.legRouteCurvyMissing,
];

/// How much longer a curvy [route] takes than the fastest one, if it does.
String? curvyExtraText(AppLocalizations l10n, Route route) =>
    switch (route.curvyExtraMin) {
      final int minutes => l10n.legRouteCurvyExtra(
        formatDuration(l10n, minutes),
      ),
      null => null,
    };

/// How long [leg] takes by [mode], in words, with the distance when it is
/// calculated ("≈", T4), and how a screen reader says it if not the same;
/// otherwise what is missing.
({String text, String? spoken}) legDurationText(
  AppLocalizations l10n,
  DayLeg leg,
  LegMode mode,
) {
  final minutes = leg.countedMinutes(mode);
  if (minutes == null) {
    return (
      text: leg.routeRequest(mode) == null
          ? l10n.legDurationMissing
          : leg.routeFit(mode) == RouteFit.stale
          ? l10n.legRouteToRecalculate
          : l10n.legRouteToCalculate,
      spoken: null,
    );
  }
  final duration = formatDuration(l10n, minutes);
  if (!leg.countsRoute(mode)) return (text: duration, spoken: null);
  final distance = formatDistance(l10n, leg.route!.distanceM);
  return (
    text: l10n.legRouteEstimate(duration, distance),
    spoken: l10n.legRouteEstimateSpoken(duration, distance),
  );
}

/// The day [route] was calculated, as the app writes dates; null if not
/// known ([Route.isDatedAt]).
String? _routeDate(BuildContext context, Route route) =>
    route.isDatedAt(DateTime.now())
    ? DateFormat.yMMMd(Localizations.localeOf(context).toString())
          .format(route.computedAt.toLocal())
    : null;

/// The honesty label of an old [route]: when it was calculated (T4).
String routeComputedOn(BuildContext context, Route route) {
  final l10n = AppLocalizations.of(context);
  return switch (_routeDate(context, route)) {
    final date? => l10n.legRouteComputedOn(date),
    null => l10n.legRouteComputedUnknown,
  };
}

/// Which service calculated [route], and when (T4).
String routeSource(BuildContext context, Route route) {
  final l10n = AppLocalizations.of(context);
  return switch (_routeDate(context, route)) {
    final date? => l10n.legRouteSource(l10n.routingServiceName, date),
    null => l10n.legRouteSourceUndated(l10n.routingServiceName),
  };
}

/// What the honesty label of the duration of [leg] says, if it needs one
/// (T4).
String? manualDurationText(AppLocalizations l10n, DayLeg leg) =>
    switch (leg.manualDuration) {
      ManualDuration.none => null,
      ManualDuration.valid => l10n.legManualLabel,
      ManualDuration.toCheck => l10n.legToCheckLabel,
    };

/// The honesty label of the duration of [leg], if it needs one (T4).
Widget? manualDurationLabel(AppLocalizations l10n, DayLeg leg) =>
    switch (manualDurationText(l10n, leg)) {
      final text? => HonestyLabel(text),
      null => null,
    };

/// The stops a leg links, as a title. With alternatives, above it the letter
/// of its plan (F1.6).
class LegTitle extends StatelessWidget {
  /// Creates the title of [leg].
  const LegTitle(this.leg, {super.key});

  /// The leg, in the plan shown.
  final DayLeg leg;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (leg.alternatives.isNotEmpty)
          Text(
            l10n.planLabel(leg.plan.letter),
            key: const Key('legPlanLetter'),
            style: theme.textTheme.labelSmall,
          ),
        Semantics(
          header: true,
          child: Text(
            l10n.legPanelTitle(leg.from.name, leg.to.name),
            style: theme.textTheme.titleMedium,
          ),
        ),
      ],
    );
  }
}

/// The means of transport a leg can have, one to be chosen.
class LegModeChips extends StatelessWidget {
  /// Creates the chips; their keys start with [keyPrefix].
  const LegModeChips({
    required this.keyPrefix,
    required this.onSelected,
    this.selected,
    super.key,
  });

  /// Start of the key of each chip: "legMode" for "legMode-car".
  final String keyPrefix;

  /// The means chosen, if any.
  final LegMode? selected;

  /// Chooses a means.
  final ValueChanged<LegMode> onSelected;

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 8,
    runSpacing: 8,
    children: [
      for (final mode in LegMode.values)
        ChoiceChip(
          key: Key('$keyPrefix-${mode.name}'),
          avatar: Icon(legModeIcon(mode), size: 18),
          label: Text(legModeName(AppLocalizations.of(context), mode)),
          selected: mode == selected,
          showCheckmark: false,
          onSelected: (_) => onSelected(mode),
        ),
    ],
  );
}

/// A leg between two stops of the day, on the line that joins them
/// (docs/DESIGN.md, section 6): the icon of its means, its departure and
/// duration, calculated with its distance ("≈", F1.5) or entered by hand,
/// where its route stands, the honesty labels, its warnings and an arrow to
/// its details (S05). With alternatives, a chip that opens them (F1.6); by
/// car, by motorbike and by bicycle also the "Route" button, straight to the
/// editing of the route (S07, flow FL7). Lighter than a stop, but at least
/// 48 px high and clearly tappable.
class LegRow extends StatelessWidget {
  /// Creates the row of [scheduled].
  const LegRow({
    required this.scheduled,
    required this.selected,
    required this.onTap,
    required this.onEditRoute,
    required this.onOpenPlans,
    this.routeStatus,
    super.key,
  });

  /// The leg with its times.
  final ScheduledLeg scheduled;

  /// Where the calculation of its route stands, while the day is open.
  final LegRouteStatus? routeStatus;

  /// True while the details of the leg are open beside the day.
  final bool selected;

  /// Opens the details of the leg.
  final VoidCallback onTap;

  /// Opens the screen where its route is edited.
  final VoidCallback onEditRoute;

  /// Opens its alternatives.
  final VoidCallback onOpenPlans;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final quiet = theme.colorScheme.onSurfaceVariant;
    final leg = scheduled.leg;
    final mode = scheduled.mode;
    final minutes = scheduled.durationMin;
    final departure = (leg.chosenMode?.hasTimetable ?? false)
        ? leg.departureTime
        : null;
    final quietText = theme.textTheme.bodyMedium?.copyWith(color: quiet);
    final route = leg.route;
    final fit = leg.routeFit(mode);
    final calculated = leg.countsRoute(mode);
    final status = routeStatus;
    // Without a duration that counts, the row says why (T4).
    final problem = mode == null || status == null || minutes != null
        ? null
        : legRouteProblem(l10n, status, mode);
    final duration = mode == null ? null : legDurationText(l10n, leg, mode);
    final facts = <Widget>[
      if (mode == null)
        Text(l10n.legChooseMode)
      else ...[
        if (departure != null)
          // As the day counts it: "(+1)" after midnight.
          timesText(
            context,
            (clock) => l10n.legDepartsAt(clock(scheduled.departure)),
          ),
        if (minutes == null && status == LegRouteStatus.calculating)
          Text(l10n.legRouteCalculating, style: quietText)
        else if (problem != null)
          Text(l10n.legDurationMissing, style: quietText)
        else
          Text(
            duration!.text,
            semanticsLabel: duration.spoken,
            style: minutes == null ? quietText : null,
          ),
        if (calculated && route != null)
          if (curvyExtraText(l10n, route) case final extra?)
            Text(extra, style: quietText),
        ?manualDurationLabel(l10n, leg),
        if (calculated && fit == RouteFit.otherPreferences)
          HonestyLabel(
            status == LegRouteStatus.calculating
                ? l10n.legRouteCalculating
                : l10n.legRouteToRecalculate,
          ),
        if (calculated && route != null && route.isOldAt(DateTime.now()))
          HonestyLabel(routeComputedOn(context, route)),
      ],
    ];
    final warnings = calculated && route != null
        ? routeWarnings(l10n, route)
        : const <String>[];
    final legKey = '${leg.from.slotId.value}-${leg.to.slotId.value}';
    final editRoute = switch (mode) {
      LegMode.car ||
      LegMode.motorbike ||
      LegMode.bike when leg.routeRequest(mode) != null => TextButton(
        key: Key('legEditRoute-$legKey'),
        onPressed: onEditRoute,
        child: Text(
          l10n.legRoute,
          semanticsLabel: l10n.legEditRoute(leg.from.name, leg.to.name),
        ),
      ),
      _ => null,
    };
    // Opens the alternatives (F1.6): 48 dp to touch, and a name that says
    // what it does to screen readers. Not the arrows of the plans of a stop:
    // they are two different things (docs/DESIGN.md, section 6). After the
    // facts, and under them where there is no room.
    final plansChip = leg.alternatives.isEmpty
        ? null
        : ActionChip(
            key: Key('legPlans-$legKey'),
            avatar: const Icon(Icons.alt_route_rounded, size: 18),
            label: Text(
              '+${leg.alternatives.length}',
              semanticsLabel: l10n.legAlternatives(leg.alternatives.length),
            ),
            // A compact density would cut the 48 dp to 40.
            materialTapTargetSize: MaterialTapTargetSize.padded,
            onPressed: onOpenPlans,
          );
    Widget row({required bool narrow}) => Material(
      color: selected
          ? theme.colorScheme.surfaceContainerHighest
          : theme.colorScheme.surface,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (scheduled.freeBefore > 0) FreeTimeLine(scheduled.freeBefore),
          // One text for screen readers, with the buttons apart.
          Semantics(
            container: true,
            child: InkWell(
              key: Key('leg-$legKey'),
              onTap: onTap,
              child: IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // The line that joins the two stops.
                    Padding(
                      padding: const EdgeInsets.only(left: 30, right: 14),
                      child: VerticalDivider(
                        width: 2,
                        thickness: 2,
                        color: theme.colorScheme.outlineVariant,
                      ),
                    ),
                    Expanded(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(minHeight: 48),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 6),
                          child: Row(
                            children: [
                              Icon(
                                legModeIcon(mode),
                                size: 20,
                                color: quiet,
                                semanticLabel: mode == null
                                    ? null
                                    : legModeName(l10n, mode),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Wrap(
                                      spacing: 8,
                                      runSpacing: 4,
                                      crossAxisAlignment:
                                          WrapCrossAlignment.center,
                                      children: [...facts, ?plansChip],
                                    ),
                                    if (problem != null) WarningLine(problem),
                                    for (final warning in warnings)
                                      WarningLine(warning),
                                    for (final warning in scheduled.warnings)
                                      WarningLine.of(context, warning),
                                    if (narrow) ?editRoute,
                                  ],
                                ),
                              ),
                              if (!narrow) ?editRoute,
                              SizedBox(
                                width: 48,
                                child: Icon(
                                  Icons.chevron_right_rounded,
                                  color: quiet,
                                  semanticLabel: l10n.screenLegDetails,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
    return LayoutBuilder(
      // As the rows of the stops: in a row narrow for its text the button
      // goes under the facts.
      builder: (context, constraints) => row(
        narrow:
            constraints.maxWidth / MediaQuery.textScalerOf(context).scale(1) <
            300,
      ),
    );
  }
}
