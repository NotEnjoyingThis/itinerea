// SPDX-License-Identifier: GPL-3.0-or-later

import 'package:flutter/widgets.dart' show AppLifecycleListener;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import '../models/time.dart';

/// Zone used when the device does not say which one it is in.
const String fallbackTimezone = 'UTC';

/// The IANA time zone of this device, for example Europe/Rome.
///
/// For a new trip it is only a starting point: it is stored as "from the
/// device" and the user can change it (PRD 8.3). Read again on every return
/// to the app, because meanwhile the user may have travelled. Tests override
/// it.
final deviceTimezoneProvider = FutureProvider<String>((ref) async {
  final lifecycle = AppLifecycleListener(onResume: ref.invalidateSelf);
  ref.onDispose(lifecycle.dispose);
  try {
    final zone = (await FlutterTimezone.getLocalTimezone()).identifier;
    return ref.watch(timezoneNamesProvider).contains(zone)
        ? zone
        : fallbackTimezone;
  } on Exception {
    return fallbackTimezone;
  }
});

/// Every IANA time zone name the app knows, in alphabetical order. The data
/// ships with the app: nothing is downloaded.
final timezoneNamesProvider = Provider<List<String>>((ref) {
  tzdata.initializeTimeZones();
  return tz.timeZoneDatabase.locations.keys.toList()..sort();
});

/// Today's date on this device. Tests override it.
final todayProvider = Provider<LocalDate Function()>(
  (ref) =>
      () => LocalDate.of(DateTime.now()),
);

/// The instant of now, in UTC. Tests override it.
final nowProvider = Provider<DateTime Function()>(
  (ref) =>
      () => DateTime.now().toUtc(),
);

/// The date on the clocks of [timezone] at [instant]; on those of the
/// device if the zone is unknown.
LocalDate dateIn(String? timezone, DateTime instant) =>
    LocalDate.of(switch (_location(timezone)) {
      final location? => tz.TZDateTime.from(instant, location),
      null => instant.toLocal(),
    });

/// The instant, in UTC, when the clocks of [timezone] have gone [minutes]
/// past midnight of [date] (1440 and more on the days after); those of the
/// device if the zone is unknown. An hour the clocks skip counts as the one
/// after it; of an hour they repeat it takes one of the two.
DateTime instantIn(String? timezone, LocalDate date, int minutes) =>
    switch (_location(timezone)) {
      final location? => tz.TZDateTime(
        location,
        date.year,
        date.month,
        date.day,
        0,
        minutes,
      ),
      null => DateTime(date.year, date.month, date.day, 0, minutes),
    }.toUtc();

tz.Location? _location(String? timezone) {
  if (!tz.timeZoneDatabase.isInitialized) tzdata.initializeTimeZones();
  return tz.timeZoneDatabase.locations[timezone];
}
