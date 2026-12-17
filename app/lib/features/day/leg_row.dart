// SPDX-License-Identifier: GPL-3.0-or-later

import 'package:material_ui/material_ui.dart';

import '../../core/models/stop.dart';
import '../../core/widgets/honesty_label.dart';
import '../../l10n/generated/app_localizations.dart';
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

/// The honesty label of the duration of [leg], if it needs one (T4).
Widget? manualDurationLabel(AppLocalizations l10n, DayLeg leg) =>
    switch (leg.manualDuration) {
      ManualDuration.none => null,
      ManualDuration.valid => HonestyLabel(l10n.legManualLabel),
      ManualDuration.toCheck => HonestyLabel(l10n.legToCheckLabel),
    };

/// A leg between two stops of the day, on the line that joins them
/// (docs/DESIGN.md, section 6): the icon of its means, its departure and
/// duration, the honesty labels, its warnings and an arrow to its details
/// (S05). Lighter than a stop, but at least 48 px high and clearly
/// tappable.
// TODO(M4 F1.5): distance, and the "Route" button for car, motorbike and
// bike.
class LegRow extends StatelessWidget {
  /// Creates the row of [scheduled], travelled by [mode] (null: to be
  /// chosen).
  const LegRow({
    required this.scheduled,
    required this.mode,
    required this.selected,
    required this.onTap,
    super.key,
  });

  /// The leg with its times.
  final ScheduledLeg scheduled;

  /// How the leg is travelled; null while it is to be chosen.
  final LegMode? mode;

  /// True while the details of the leg are open beside the day.
  final bool selected;

  /// Opens the details of the leg.
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final quiet = theme.colorScheme.onSurfaceVariant;
    final leg = scheduled.leg;
    final mode = this.mode;
    final minutes = leg.durationMin;
    final departure = (leg.chosenMode?.hasTimetable ?? false)
        ? leg.departureTime
        : null;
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
        if (minutes != null)
          Text(formatDuration(l10n, minutes))
        else
          Text(
            l10n.legDurationMissing,
            style: theme.textTheme.bodyMedium?.copyWith(color: quiet),
          ),
        ?manualDurationLabel(l10n, leg),
      ],
    ];
    return Material(
      color: selected
          ? theme.colorScheme.surfaceContainerHighest
          : theme.colorScheme.surface,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (scheduled.freeBefore > 0) FreeTimeLine(scheduled.freeBefore),
          MergeSemantics(
            child: InkWell(
              key: Key('leg-${leg.from.slotId.value}-${leg.to.slotId.value}'),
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
                                    for (final warning in scheduled.warnings)
                                      WarningLine.of(context, warning),
                                  ],
                                ),
                              ),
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
  }
}
