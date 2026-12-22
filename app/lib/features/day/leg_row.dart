// SPDX-License-Identifier: GPL-3.0-or-later

import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart' hide Route;

import '../../core/models/route.dart';
import '../../core/models/stop.dart';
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

/// A distance in words: "350 m", "1.5 km", "80 km".
String formatDistance(AppLocalizations l10n, int metres) {
  final tens = (metres / 10).round() * 10;
  if (tens < 1000) return l10n.distanceMetres(tens);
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

/// The day [route] was calculated, as the app writes dates.
String routeDate(BuildContext context, Route route) =>
    DateFormat.yMMMd(Localizations.localeOf(context).toString())
        .format(route.computedAt.toLocal());

/// The honesty label of the duration of [leg], if it needs one (T4).
Widget? manualDurationLabel(AppLocalizations l10n, DayLeg leg) =>
    switch (leg.manualDuration) {
      ManualDuration.none => null,
      ManualDuration.valid => HonestyLabel(l10n.legManualLabel),
      ManualDuration.toCheck => HonestyLabel(l10n.legToCheckLabel),
    };

/// A leg between two stops of the day, on the line that joins them
/// (docs/DESIGN.md, section 6): the icon of its means, its departure and
/// duration, calculated with its distance ("≈", F1.5) or entered by hand,
/// where its route stands, the honesty labels, its warnings and an arrow to
/// its details (S05); by car, by motorbike and by bicycle also the "Route"
/// button, straight to the editing of the route (S07, flow FL7). Lighter
/// than a stop, but at least 48 px high and clearly tappable.
class LegRow extends StatelessWidget {
  /// Creates the row of [scheduled].
  const LegRow({
    required this.scheduled,
    required this.selected,
    required this.onTap,
    required this.onEditRoute,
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
        if (calculated && minutes != null && route != null) ...[
          Text(
            l10n.legRouteEstimate(
              formatDuration(l10n, minutes),
              formatDistance(l10n, route.distanceM),
            ),
            semanticsLabel: l10n.legRouteEstimateSpoken(
              formatDuration(l10n, minutes),
              formatDistance(l10n, route.distanceM),
            ),
          ),
          if (curvyExtraText(l10n, route) case final extra?)
            Text(extra, style: quietText),
        ] else if (minutes != null)
          Text(formatDuration(l10n, minutes))
        else if (status == LegRouteStatus.calculating)
          Text(l10n.legRouteCalculating, style: quietText)
        else if (problem == null && leg.routeRequest(mode) != null)
          Text(
            fit == RouteFit.stale
                ? l10n.legRouteToRecalculate
                : l10n.legRouteToCalculate,
            style: quietText,
          )
        else
          Text(l10n.legDurationMissing, style: quietText),
        ?manualDurationLabel(l10n, leg),
        if (calculated && fit == RouteFit.otherPreferences)
          HonestyLabel(
            status == LegRouteStatus.calculating
                ? l10n.legRouteCalculating
                : l10n.legRouteToRecalculate,
          ),
        if (calculated && route != null && route.isOldAt(DateTime.now()))
          HonestyLabel(l10n.legRouteComputedOn(routeDate(context, route))),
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
    Widget row({required bool narrow}) => Material(
      color: selected
          ? theme.colorScheme.surfaceContainerHighest
          : theme.colorScheme.surface,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (scheduled.freeBefore > 0) FreeTimeLine(scheduled.freeBefore),
          // One text for screen readers, with "Route" apart.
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
                                      children: facts,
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
