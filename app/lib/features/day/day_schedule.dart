// SPDX-License-Identifier: GPL-3.0-or-later

// Pure rules of F1.3 and F1.4: the times of the stops and legs of a day and
// their warnings. Times are worked out each time they are shown, never
// saved: only a time fixed by hand is stored, with its stop or its leg.

import 'dart:math';

import '../../core/models/stop.dart';
import '../../core/models/time.dart';
import '../../core/time/opening_hours.dart';
import '../trips/trip_plan.dart';
import 'leg_repository.dart';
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

  /// A leg has a fixed departure, and the stops before it end later (F1.4).
  missedDeparture,
}

/// A warning about a stop or a leg. Times are in minutes from midnight of
/// the day, 1440 and more after midnight: `arrival` is when the user gets
/// there, and `time` the fixed time or departure, the opening or the closing
/// (none for a place closed all day).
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

/// A leg with its times worked out (F1.4).
class ScheduledLeg {
  /// Creates a scheduled leg.
  const ScheduledLeg({
    required this.leg,
    required this.mode,
    required this.departure,
    this.durationMin,
    this.freeBefore = 0,
    this.warnings = const [],
  });

  /// The leg.
  final DayLeg leg;

  /// How the leg is travelled: the means chosen, otherwise the one of the
  /// day; null while it is to be chosen.
  final LegMode? mode;

  /// Departure, in minutes from midnight of the day (1440 and more after
  /// midnight).
  final int departure;

  /// The duration that counts (DayLeg.countedMinutes); null while unknown.
  final int? durationMin;

  /// Arrival: the departure plus the duration, which counts 0 while unknown.
  int get arrival => departure + (durationMin ?? 0);

  /// Free time before a fixed departure, in minutes.
  final int freeBefore;

  /// The warnings of the leg.
  final List<StopWarning> warnings;
}

/// A stop with its times worked out.
class ScheduledStop {
  /// Creates a scheduled stop.
  const ScheduledStop({
    required this.stop,
    this.legBefore,
    this.start,
    this.freeBefore = 0,
    this.warnings = const [],
    this.hours = HoursCheck.none,
  });

  /// The stop.
  final DayStop stop;

  /// The leg that leads to the stop; null for the first stop.
  final ScheduledLeg? legBefore;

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
/// dates), with the [legs] between them. The means of a leg nobody chose is
/// the one of [segment], the segment of the day: the legs need it.
///
/// Each stop starts when the one before ends, plus the leg between them
/// (PRD F1.3): its duration entered by hand, otherwise the calculated one
/// while its route fits the means of the leg (F1.5). A leg without a
/// duration counts 0, and the day screen says how many there are (T4). A stop with a fixed time never moves, and so
/// does the first one if its time is fixed; a fixed departure never moves
/// either. A fixed time more than 12 hours before the moment it is reached
/// is after midnight, except for the first stop: the day starts there. A
/// skipped stop takes no time and gets no warning, but the legs on both
/// sides of it count: the way usually goes past it.
List<ScheduledStop> scheduleDay({
  required List<DayStop> stops,
  required LocalDate? date,
  LocalTime? dayStart,
  List<DayLeg> legs = const [],
  SegmentInfo? segment,
}) {
  assert(segment != null || legs.isEmpty, 'The legs need their segment');
  // By pair of positions: the legs may be read just before or after the
  // stops moved. A leg that does not fit is left out, and a pair without
  // one gets a leg with no data, like a leg nobody changed.
  final legByPair = {
    for (final leg in legs) (leg.from.slotId, leg.to.slotId): leg,
  };
  var clock = (dayStart ?? defaultDayStart).minuteOfDay;
  var first = true;
  DayStop? previous;
  final scheduled = <ScheduledStop>[];
  for (final stop in stops) {
    final legBefore = previous == null
        ? null
        : _scheduleLeg(
            legByPair[(previous.slotId, stop.slotId)] ??
                DayLeg(from: previous, to: stop),
            clock,
            segment,
          );
    previous = stop;
    if (legBefore != null) clock = legBefore.arrival;
    if (stop.status == StopStatus.skipped) {
      scheduled.add(ScheduledStop(stop: stop, legBefore: legBefore));
      // The day starts there all the same: the leg after it counts.
      first = false;
      continue;
    }
    final time = stop.timeFixed ? stop.startTime : null;
    final fixed = time == null
        ? null
        : first
        ? time.minuteOfDay
        : _fixedAt(time, clock);
    final start = fixed ?? clock;
    final warnings = <StopWarning>[
      if (fixed != null && !first && clock > fixed)
        (kind: StopWarningKind.late, arrival: clock, time: fixed),
    ];
    final (hours, closed) = _checkHours(stop, date, start);
    scheduled.add(
      ScheduledStop(
        stop: stop,
        legBefore: legBefore,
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

/// How many legs of [day] have no duration: the times count them 0, and the
/// day says so (T4).
int legsWithoutDuration(List<ScheduledStop> day) => day
    .map((stop) => stop.legBefore)
    .nonNulls
    .where((scheduled) => scheduled.durationMin == null)
    .length;

/// The times of [leg] in [segment] when the stop before it ends at [clock].
ScheduledLeg _scheduleLeg(DayLeg leg, int clock, SegmentInfo? segment) {
  // Only a means with a timetable has a departure: the two can come apart
  // when two devices change the leg at the same time.
  final time = (leg.chosenMode?.hasTimetable ?? false)
      ? leg.departureTime
      : null;
  final fixed = time == null ? null : _fixedAt(time, clock);
  final mode = segment == null ? leg.chosenMode : leg.modeIn(segment);
  return ScheduledLeg(
    leg: leg,
    mode: mode,
    departure: fixed ?? clock,
    durationMin: leg.countedMinutes(mode),
    freeBefore: fixed != null && clock < fixed ? fixed - clock : 0,
    warnings: [
      if (fixed != null && clock > fixed)
        (kind: StopWarningKind.missedDeparture, arrival: clock, time: fixed),
    ],
  );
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

/// [time], fixed by hand, in minutes from midnight of the day when it is
/// reached at [clock]: more than 12 hours before [clock], it is a time of
/// the next day (PRD F1.3).
int _fixedAt(LocalTime time, int clock) {
  final minutes = time.minuteOfDay;
  return minutes + (clock - minutes + 719) ~/ _day * _day;
}
