// SPDX-License-Identifier: GPL-3.0-or-later

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' show AppLifecycleState;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:itinerea/core/models/time.dart';
import 'package:itinerea/core/time/timezones.dart';

void main() {
  test('the date and the instant in a time zone', () {
    final instant = DateTime.utc(2027, 3, 11, 22);

    expect(dateIn('Europe/Rome', instant), LocalDate(2027, 3, 11));
    expect(dateIn('Asia/Tokyo', instant), LocalDate(2027, 3, 12));
    expect(dateIn('Asia/Kolkata', instant), LocalDate(2027, 3, 12));
    expect(
      instantIn('Asia/Kolkata', LocalDate(2027, 3, 12), 9 * 60),
      DateTime.utc(2027, 3, 12, 3, 30),
    );
  });

  test('a time after midnight is on the days after', () {
    expect(
      instantIn('Europe/Rome', LocalDate(2027, 2, 27), 49 * 60),
      DateTime.utc(2027, 3, 1),
    );
  });

  test('the clocks change between midnight and the time', () {
    expect(
      instantIn('Europe/Rome', LocalDate(2027, 3, 28), 9 * 60),
      DateTime.utc(2027, 3, 28, 7),
    );
    expect(
      instantIn('Europe/Rome', LocalDate(2027, 10, 31), 9 * 60),
      DateTime.utc(2027, 10, 31, 8),
    );
    // 2:30 does not exist that night: the clocks go from 2:00 to 3:00.
    expect(
      instantIn('Europe/Rome', LocalDate(2027, 3, 28), 2 * 60 + 30),
      DateTime.utc(2027, 3, 28, 1, 30),
    );
  });

  test('an unknown zone, or none, counts as the one of the device', () {
    final noon = DateTime(2027, 3, 11, 12);

    for (final timezone in ['Mars/Olympus', null]) {
      expect(dateIn(timezone, noon.toUtc()), LocalDate(2027, 3, 11));
      expect(
        instantIn(timezone, LocalDate(2027, 3, 11), 12 * 60),
        noon.toUtc(),
      );
    }
  });

  testWidgets('the zone of the device is read again on return to the app', (
    tester,
  ) async {
    var zone = 'Europe/Rome';
    const channel = MethodChannel('flutter_timezone');
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      channel,
      (_) async => zone,
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        channel,
        null,
      ),
    );
    final container = ProviderContainer.test();
    final shown = <String?>[];
    container.listen(
      deviceTimezoneProvider,
      (_, zone) => shown.add(zone.value),
    );
    await tester.pump();
    expect(shown.last, 'Europe/Rome');

    // A flight with the app in the background.
    shown.clear();
    zone = 'Asia/Tokyo';
    tester.binding
      ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
      ..handleAppLifecycleStateChanged(AppLifecycleState.hidden)
      ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
      ..handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    // Riverpod reads it again with a timer: a pump without a time skips it.
    await tester.pump(Duration.zero);

    expect(shown.lastOrNull, 'Asia/Tokyo');
    // The old one until the new one is known, never none.
    expect(shown, isNot(contains(null)));
  });
}
