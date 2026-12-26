// SPDX-License-Identifier: GPL-3.0-or-later

/// How far ahead of the clock of this device a saved instant may be: two
/// clocks are never quite the same.
const Duration clockTolerance = Duration(minutes: 5);

/// How long before [now] the instant [saved] was; null when it is later than
/// [now] by more than [clockTolerance]: a clock was wrong, and when it was
/// saved is not known (PRD T4). Compares instants, whatever their time zone.
Duration? ageOf(DateTime saved, {required DateTime now}) {
  final age = now.toUtc().difference(saved.toUtc());
  if (age < -clockTolerance) return null;
  return age.isNegative ? Duration.zero : age;
}
