// SPDX-License-Identifier: GPL-3.0-or-later

// Opening hours in words (F1.3): what the card of a place and the details of
// a stop show for a text of OpenStreetMap, and when they leave it as written
// (T4).

import 'package:flutter_test/flutter_test.dart';
import 'package:itinerea/features/day/schedule_text.dart';
import 'package:itinerea/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  /// A page of a device in [language], with a clock of 24 hours if [clock24].
  Future<BuildContext> open(
    WidgetTester tester, {
    String language = 'it',
    bool clock24 = false,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        locale: Locale(language),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: clock24),
          child: child!,
        ),
        home: const Scaffold(),
      ),
    );
    await tester.pumpAndSettle();
    return tester.element(find.byType(Scaffold));
  }

  for (final (what, cases) in [
    (
      'holidays, which give no warning, are never left out',
      {
        'Mo-Su 09:00-19:00; PH off': [
          'lun–dom: 09:00–19:00',
          'festivi: chiuso',
        ],
        'Mo-Fr 08:00-12:00; SH off': [
          'lun–ven: 08:00–12:00',
          'vacanze scolastiche: chiuso',
        ],
        'Mo-Sa 09:00-18:00; PH,Su 10:00-13:00': [
          'lun–sab: 09:00–18:00',
          'festivi, dom: 10:00–13:00',
        ],
        'Mo-Fr,PH,SH 09:00-18:00': [
          'lun–ven, festivi, vacanze scolastiche: 09:00–18:00',
        ],
      },
    ),
    (
      'days, in ranges and lists, as they are written',
      {
        'Mo,We,Fr 10:00-12:00': ['lun, mer, ven: 10:00–12:00'],
        'Mo-We,Fr-Su 10:00-12:00': ['lun–mer, ven–dom: 10:00–12:00'],
        'Fr-Mo 10:00-14:00': ['ven–lun: 10:00–14:00'],
        'Mo off; Tu-Su 08:15-18:30': ['lun: chiuso', 'mar–dom: 08:15–18:30'],
        '09:00-18:00': ['tutti i giorni: 09:00–18:00'],
      },
    ),
    (
      'months by their whole name: "mar" is a Tuesday',
      {
        'Mar 10:00-12:00': ['marzo: 10:00–12:00'],
        'Jan,Mar-Oct off': ['gennaio, marzo–ottobre: chiuso'],
        'Apr-Oct: Tu-Su 09:00-19:00; Nov-Mar: Tu-Su 09:00-17:00': [
          'mar–dom (aprile–ottobre): 09:00–19:00',
          'mar–dom (novembre–marzo): 09:00–17:00',
        ],
      },
    ),
    (
      'dates',
      {
        'Mo-Su 10:00-16:00; Dec 25 off; Feb 29 off': [
          'lun–dom: 10:00–16:00',
          '25 dicembre: chiuso',
          '29 febbraio: chiuso',
        ],
        'Dec 24-26 off; Dec 31-Jan 1 10:00-12:00; May 1-31 off': [
          '24 dicembre–26 dicembre: chiuso',
          '31 dicembre–1 gennaio: 10:00–12:00',
          'maggio: chiuso',
        ],
        // The 31st ends the month, but these do not start with one.
        'Jun 15-Aug 31 10:00-18:00; Dec 24-31 off': [
          '15 giugno–31 agosto: 10:00–18:00',
          '24 dicembre–31 dicembre: chiuso',
        ],
      },
    ),
    (
      'more times in a day, and times past midnight without "(+1)"',
      {
        'Mo-Fr 08:30-12:30, 15:00-19:00; Sa 08:30-12:30; Su off': [
          'lun–ven: 08:30–12:30, 15:00–19:00',
          'sab: 08:30–12:30',
          'dom: chiuso',
        ],
        'Fr,Sa 22:00-02:00': ['ven, sab: 22:00–02:00'],
        'Mo-Su 18:00-26:00': ['lun–dom: 18:00–02:00'],
        'Mo 12:00-24:00': ['lun: 12:00–00:00'],
      },
    ),
    (
      'a later rule as an exception to an earlier one',
      {
        'Mo-Fr 09:00-18:00; We 09:00-12:00': [
          'lun–ven: 09:00–18:00',
          'mer: 09:00–12:00',
        ],
        'Mo-Su 10:00-18:00; Nov-Feb 10:00-16:00; Tu off': [
          'lun–dom: 10:00–18:00',
          'novembre–febbraio: 10:00–16:00',
          'mar: chiuso',
        ],
        // From Sunday to Thursday: the holidays are not in between.
        'PH off; Su-Th 11:00-22:00; Fr,Sa 11:00-23:00': [
          'festivi: chiuso',
          'dom–gio: 11:00–22:00',
          'ven, sab: 11:00–23:00',
        ],
      },
    ),
    (
      'open all day, and always open only with nothing else to say',
      {
        '24/7': ['Sempre aperto'],
        '24/7; PH off': ['tutti i giorni: tutto il giorno', 'festivi: chiuso'],
        'Sa-Su 00:00-24:00': ['sab–dom: tutto il giorno'],
        'Mo-Fr': ['lun–ven: tutto il giorno'],
        'Apr-Oct': ['aprile–ottobre: tutto il giorno'],
      },
    ),
  ]) {
    testWidgets(what, (tester) async {
      final context = await open(tester);

      for (final MapEntry(key: hours, value: lines) in cases.entries) {
        expect(
          openingHoursText(context, hours)?.split('\n'),
          lines,
          reason: hours,
        );
      }
    });
  }

  for (final (language, clock24, lines) in [
    ('it', false, ['mar–dom: 08:15–18:30', 'lun: chiuso', '1 gennaio: chiuso']),
    (
      'en',
      false,
      ['Tue–Sun: 8:15 AM–6:30 PM', 'Mon: closed', 'January 1: closed'],
    ),
    ('en', true, ['Tue–Sun: 08:15–18:30', 'Mon: closed', 'January 1: closed']),
  ]) {
    testWidgets('in the language ($language) and with the clock of the device '
        '(24 hours: $clock24)', (tester) async {
      final context = await open(tester, language: language, clock24: clock24);

      expect(
        openingHoursText(
          context,
          'Tu-Su 08:15-18:30; Mo off; Jan 1 off',
        )?.split('\n'),
        lines,
      );
    });
  }

  testWidgets('what the app does not understand, or would change, is left as '
      'written', (tester) async {
    final context = await open(tester);

    for (final hours in [
      '',
      'sunrise-sunset',
      'Mo-Fr 09:00-17:00 || "by appointment"',
      'PH 10:00-12:00',
      // No such day: it would become March 1.
      'Mo-Su 09:00-18:00; Feb 30 off',
      'Apr 31-May 2 off',
      'Apr 25-31 off',
      // 26 hours: the words would say two. 24 would look like none.
      'Mo 08:00-34:00',
      'Mo 09:00-33:00',
      // The later rule holds, but the words would say open twice a day.
      'Mo-Fr 09:00-13:00; Mo-Fr 15:00-19:00',
      'Mo-Su 18:00-23:00; Su 12:00-15:00',
      // The first rule never holds.
      'Su off; Mo-Su 10:00-18:00',
      'PH off; 10:00-18:00',
      'Jun-Aug: Mo-Su 09:00-20:00; Mo-Su 09:00-18:00',
      'Fr-Mo 10:00-14:00; Mo-Su 09:00-18:00',
      // One of its days never does: Sunday, Saturday, December 31.
      'Su,PH off; Mo-Su 10:00-18:00',
      'Sa,Su off; Sa 10:00-12:00',
      'Dec 24,Dec 31 09:00-13:00; Dec 31 off',
    ]) {
      expect(openingHoursText(context, hours), isNull, reason: hours);
    }
  });
}
