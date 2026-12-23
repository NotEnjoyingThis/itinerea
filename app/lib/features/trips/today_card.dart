// SPDX-License-Identifier: GPL-3.0-or-later

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/models/stop.dart';
import '../../core/models/time.dart';
import '../../core/theme/app_theme.dart';
import '../../core/time/timezones.dart';
import '../../l10n/generated/app_localizations.dart';
import '../day/day_schedule.dart';
import '../day/schedule_text.dart';
import '../day/stop_detail_panel.dart';
import '../navigate/navigator_links.dart';
import '../navigate/navigator_sheet.dart';
import 'trip_plan.dart';
import 'trip_providers.dart';
import 'trip_repository.dart';

/// The card "Today" of a trip in progress, at the top of the home screen
/// (PRD 7.4): the next stop of today, when it starts, "Navigate" to it and
/// the warnings of the day. While a stop is in progress, also the one after
/// it. A tap opens today's day.
// TODO(M5 F1.8): the ticket of the moment. TODO(M5 F1.11): the weather.
class TodayCard extends ConsumerWidget {
  /// Creates the card of [trip] on [today].
  const TodayCard({
    required this.trip,
    required this.today,
    required this.onOpenDay,
    super.key,
  });

  /// The trip in progress.
  final TripSummary trip;

  /// Today's date.
  final LocalDate today;

  /// Opens the day with the given index.
  final ValueChanged<int> onOpenDay;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final day = ref
        .watch(tripDaysProvider(trip.id))
        .value
        ?.where((day) => day.date == today)
        .firstOrNull;
    if (day == null) return const SizedBox.shrink();
    final stops = ref.watch(dayStopsProvider(day.id));
    final legs = ref.watch(dayLegsProvider(day.id));
    // The means of the legs depend on the segment of the day (F1.4).
    final segments = ref.watch(tripSegmentsProvider(trip.id));
    final stopsFailed = stops is AsyncError;
    final legsFailed =
        legs is AsyncError ||
        segments is AsyncError ||
        (segments.value?.isEmpty ?? false);
    // Until the stops and their legs are read the times would be wrong.
    // What cannot be read the card says, as the day does (T4).
    if (!stopsFailed &&
        (!stops.hasValue ||
            (!legsFailed && (!legs.hasValue || !segments.hasValue)))) {
      return const SizedBox.shrink();
    }
    final segment = legsFailed
        ? null
        : Segments.ofDay(segments.requireValue, day.index);
    final schedule = scheduleDay(
      stops: stopsFailed ? const [] : stops.requireValue,
      date: day.date,
      dayStart: day.startTime,
      legs: legsFailed ? const [] : legs.value ?? const [],
      segment: segment,
    );
    final withoutDuration = legsFailed ? 0 : legsWithoutDuration(schedule);
    final now = ref.watch(timeNowProvider)(day.timezone).minuteOfDay;
    final coming = schedule
        .where(
          (stop) =>
              stop.stop.status == StopStatus.planned &&
              stop.start != null &&
              stop.end! > now,
        )
        .toList();
    final next = coming.firstOrNull;
    // The user may still be on the way to a stop in progress, or about to
    // leave for the one after it: the card offers both.
    final after = next != null && next.start! <= now
        ? coming.elementAtOrNull(1)
        : null;
    String nextLine(String Function(int minutes) clock) => switch (next) {
      _ when stopsFailed => l10n.dataOpenError,
      null when schedule.isEmpty => l10n.todayNoStops,
      null => l10n.todayNoMore,
      ScheduledStop(:final stop, :final start?) when start > now =>
        l10n.todayNextAt(
          stop.name,
          clock(start),
          formatDuration(l10n, start - now),
        ),
      ScheduledStop(:final stop, :final start) => l10n.todayNow(
        stop.name,
        clock(start ?? now),
      ),
    };
    final quiet = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );

    return Card(
      key: Key('today-${trip.id.value}'),
      margin: EdgeInsets.zero,
      child: InkWell(
        borderRadius: BorderRadius.circular(AppTheme.radiusMedium),
        onTap: () => onOpenDay(day.index),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(l10n.todayTitle, style: theme.textTheme.labelSmall),
              Semantics(
                header: true,
                child: Text(
                  l10n.todayTrip(trip.name, day.index),
                  style: theme.textTheme.titleMedium,
                ),
              ),
              const SizedBox(height: 8),
              timesText(
                context,
                nextLine,
                key: const Key('todayNext'),
                style: theme.textTheme.bodyLarge,
              ),
              if (after case ScheduledStop(:final stop, start: final start?))
                timesText(
                  context,
                  (clock) => l10n.todayThen(stop.name, clock(start)),
                  key: const Key('todayThen'),
                  style: theme.textTheme.bodyLarge,
                ),
              if (next != null)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final target in [next, ?after])
                        NavigateButton(
                          stop: target.stop,
                          mode: modeTo(
                            schedule,
                            schedule.indexOf(target),
                            segment,
                          ),
                        ),
                    ],
                  ),
                ),
              // Legs without a duration, or that cannot be read, count 0 in
              // the times (T4): also in "no more stops" and in the warnings.
              if (withoutDuration > 0)
                Text(
                  l10n.dayLegsWithoutDuration(withoutDuration),
                  style: quiet,
                ),
              if (legsFailed && schedule.isNotEmpty)
                Text(l10n.dayLegsUnread, style: quiet),
              for (final stop in schedule) ...[
                // The leg to a stop comes before it, as in the day.
                if (stop.legBefore case final leg?)
                  for (final warning in leg.warnings)
                    WarningLine.of(
                      context,
                      warning,
                      sentence: (text) => l10n.todayLegWarning(
                        leg.leg.from.name,
                        leg.leg.to.name,
                        text,
                      ),
                    ),
                for (final warning in stop.warnings)
                  WarningLine.of(
                    context,
                    warning,
                    sentence: (text) => l10n.todayWarning(stop.stop.name, text),
                  ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
