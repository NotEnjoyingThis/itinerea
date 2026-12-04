// SPDX-License-Identifier: GPL-3.0-or-later

// Pure rules of F1.3: the times of the stops of a day and their warnings.
// Times are worked out each time they are shown, never saved: only a time
// fixed by hand is stored with its stop.

import 'dart:math';

import '../../core/models/stop.dart';
import '../../core/models/time.dart';
import '../../core/time/opening_hours.dart';
import 'stop_repository.dart';

/// Start of a day that has none of its own (F1.3).
// TODO(M6 F1.15): the start of the day chosen in the settings.
const LocalTime defaultDayStart = LocalTime(9, 0);

const int _day = 24 * 60;

/// What a warning is about. Warnings never block anything (F1.3).
enum StopWarningKind {
  /// The stop has a fixed time, and the stops before it end later.
  late,

  /// The place is closed on arrival and opens later that day.
  beforeOpening,

  /// The place is closed on arrival and has closed for the day.
  afterClosing,

  /// The place is closed all day.
  closedAllDay,
}

/// A warning about a stop. Times are in minutes from midnight of the day,
/// 1440 and more after midnight: `arrival` is when the user gets there, and
/// `time` the fixed time, the opening or the closing (none for a place
/// closed all day).
typedef StopWarning = ({StopWarningKind kind, int arrival, int? time});

/// What the app knows about the opening hours of a stop.
enum HoursCheck {
  /// The stop has no opening hours.
  none,

  /// The hours were read and checked against the time of the stop.
  checked,

  /// The hours cannot be read: shown as written, "not verified", without
  /// warnings (PRD F1.3).
  unverified,

  /// The hours were read, but the day has no date to check them against.
  needsDate,
}

/// A stop with its times worked out.
class ScheduledStop {
  /// Creates a scheduled stop.
  const ScheduledStop({
    required this.stop,
    this.start,
    this.freeBefore = 0,
    this.warnings = const [],
    this.hours = HoursCheck.none,
  });

  /// The stop.
  final DayStop stop;

  /// Start, in minutes from midnight of the day (1440 and more after
  /// midnight); null for a skipped stop, which takes no time.
  final int? start;

  /// End, like [start].
  int? get end => start == null ? null : start! + stop.durationMin;

  /// Free time before a stop with a fixed time, in minutes.
  final int freeBefore;

  /// The warnings of the stop.
  final List<StopWarning> warnings;

  /// What is known about its opening hours.
  final HoursCheck hours;
}

/// The times and warnings of [stops], in order, on a day starting at
/// [dayStart] (the default when null) on [date] (null for a trip without
/// dates).
///
/// Each stop starts when the one before ends: there are no legs before M4,
/// and the day screen says so (PRD F1.3, T4). A stop with a fixed time never
/// moves, and so does the first one if its time is fixed. A skipped stop
/// takes no time and gets no warning.
List<ScheduledStop> scheduleDay({
  required List<DayStop> stops,
  required LocalDate? date,
  LocalTime? dayStart,
}) {
  var clock = (dayStart ?? defaultDayStart).minuteOfDay;
  var first = true;
  final scheduled = <ScheduledStop>[];
  for (final stop in stops) {
    if (stop.status == StopStatus.skipped) {
      scheduled.add(ScheduledStop(stop: stop));
      continue;
    }
    final fixed = stop.timeFixed ? stop.startTime?.minuteOfDay : null;
    final start = fixed ?? clock;
    final warnings = <StopWarning>[
      if (fixed != null && !first && clock > fixed)
        (kind: StopWarningKind.late, arrival: clock, time: fixed),
    ];
    final (hours, closed) = _checkHours(stop, date, start);
    scheduled.add(
      ScheduledStop(
        stop: stop,
        start: start,
        freeBefore: fixed != null && !first && clock < fixed
            ? fixed - clock
            : 0,
        warnings: [...warnings, ?closed],
        hours: hours,
      ),
    );
    clock = start + stop.durationMin;
    first = false;
  }
  return scheduled;
}

/// Checks the opening hours of [stop] at [start], in minutes from midnight
/// of [date].
(HoursCheck, StopWarning?) _checkHours(
  DayStop stop,
  LocalDate? date,
  int start,
) {
  final text = stop.place?.openingHours;
  if (text == null || text.trim().isEmpty) return (HoursCheck.none, null);
  final hours = OpeningHours.parse(text);
  if (hours == null) return (HoursCheck.unverified, null);
  if (date == null) return (HoursCheck.needsDate, null);
  // After midnight the hours of the next day count.
  final daysLater = start ~/ _day;
  final minute = start % _day;
  final base = daysLater * _day;
  final spans = hours.openOn(date.addDays(daysLater));
  StopWarning warn(StopWarningKind kind, [int? time]) =>
      (kind: kind, arrival: start, time: time == null ? null : base + time);
  if (spans.isEmpty) {
    return (HoursCheck.checked, warn(StopWarningKind.closedAllDay));
  }
  if (spans.any((span) => span.from <= minute && minute < span.to)) {
    return (HoursCheck.checked, null);
  }
  final opening = spans.where((span) => span.from > minute);
  return (
    HoursCheck.checked,
    opening.isNotEmpty
        ? warn(StopWarningKind.beforeOpening, opening.first.from)
        : warn(
            StopWarningKind.afterClosing,
            spans.map((s) => s.to).reduce(max),
          ),
  );
}
