// SPDX-License-Identifier: GPL-3.0-or-later

import '../../core/models/time.dart';
import '../../core/time/timezones.dart';

/// Where a trip with dates stands compared with today (PRD 7.2).
enum TripPhase {
  /// The trip has begun and is not over.
  current,

  /// The trip has not started yet.
  upcoming,

  /// The trip is over.
  past,
}

/// Where a trip stands now: its phase and, while it is in progress, the
/// index of the day that counts, from 1, and whether that day is today.
typedef TripNow = ({TripPhase phase, int? day, bool isToday});

/// Where the trip that starts on [start] stands at the instant [now], in
/// UTC; null if it has no dates. [timezones] are those of its days, in
/// order. The card of today, the groups of the home screen (PRD 7.4) and
/// "Open in a navigation app" (F1.12) all ask here.
///
/// A day is today if its date is the one of now in its own time zone. With
/// days in different zones two can be today: the one with the date of the
/// phone, [phoneDate], counts, otherwise the first. Or none can, once the
/// trip has begun: then the next one counts, and it is not today.
TripNow? tripNow(
  LocalDate? start,
  List<String?> timezones, {
  required DateTime now,
  required LocalDate phoneDate,
}) {
  if (start == null) return null;
  // Negative for a day still to come, 0 for today, positive for one over.
  final days = [
    for (final (index, timezone) in timezones.indexed)
      dateIn(timezone, now).compareTo(start.addDays(index)),
  ];
  final byPhone = start.daysUntil(phoneDate);
  final today = byPhone >= 0 && byPhone < days.length && days[byPhone] == 0
      ? byPhone
      : days.indexOf(0);
  if (today >= 0) {
    return (phase: TripPhase.current, day: today + 1, isToday: true);
  }
  final next = days.indexWhere((day) => day < 0);
  if (next < 0) return (phase: TripPhase.past, day: null, isToday: false);
  return days.every((day) => day < 0)
      ? (phase: TripPhase.upcoming, day: null, isToday: false)
      : (phase: TripPhase.current, day: next + 1, isToday: false);
}
