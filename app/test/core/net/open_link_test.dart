// SPDX-License-Identifier: GPL-3.0-or-later

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:itinerea/core/net/open_link.dart';
import 'package:url_launcher/url_launcher.dart' show LaunchMode;

import '../../support/fake_links.dart';

void main() {
  late FakeLinks links;
  late LinkOpener opener;

  setUp(() {
    links = FakeLinks();
    opener = LinkOpener(links.launch);
  });

  test('every link opens outside the app', () async {
    expect(await opener.openWeb('www.uffizi.it'), OpenOutcome.opened);
    expect(await opener.openPhone('+39055294883'), OpenOutcome.opened);
    expect(
      await opener.openNavigator(Uri.parse('https://waze.com/ul?ll=1%2C2')),
      OpenOutcome.opened,
    );
    expect(
      await opener.openNavigator(Uri.parse('geo:43.76780,11.25320')),
      OpenOutcome.opened,
    );

    expect(links.opened, [
      'https://www.uffizi.it',
      'tel:+39055294883',
      'https://waze.com/ul?ll=1%2C2',
      'geo:43.76780,11.25320',
    ]);
    expect(links.modes, everyElement(LaunchMode.externalApplication));
  });

  test('"false" and an exception are the same failure', () async {
    links.works = false;
    expect(await opener.openWeb('http://uffizi.it'), OpenOutcome.failed);

    links.throws = true;
    expect(await opener.openWeb('http://uffizi.it'), OpenOutcome.failed);
    expect(await opener.openPhone('112'), OpenOutcome.failed);
    expect(
      await opener.openNavigator(Uri.parse('https://waze.com/ul')),
      OpenOutcome.failed,
    );
  });

  test('any other kind of link is refused, and never tried', () async {
    for (final address in [
      'file:///etc/passwd',
      'file://server/share',
      'intent://scan/#Intent;scheme=zxing;end',
      'javascript:alert(1)',
      'content://contacts/people',
      'mailto:info@uffizi.it',
      'tel:112',
      'https://user@uffizi.it',
      '',
    ]) {
      expect(
        await opener.openWeb(address),
        OpenOutcome.refused,
        reason: address,
      );
    }
    for (final number in ['*#06#', '*21*055294883#', '055 29', 'tel:112', '']) {
      expect(
        await opener.openPhone(number),
        OpenOutcome.refused,
        reason: number,
      );
    }
    for (final link in ['http://waze.com/ul', 'tel:112', 'intent://x']) {
      expect(
        await opener.openNavigator(Uri.parse(link)),
        OpenOutcome.refused,
        reason: link,
      );
    }
    expect(links.opened, isEmpty);
  });

  test('phone numbers: one link each, and none when in doubt', () {
    expect(parsePhoneNumbers('+39 055 294883'), ['+39055294883']);
    expect(parsePhoneNumbers('055.294-883'), ['055294883']);
    expect(parsePhoneNumbers('(055) 294883'), ['055294883']);
    expect(parsePhoneNumbers('+39 055 294883;+39 055 23885'), [
      '+39055294883',
      '+3905523885',
    ]);
    expect(parsePhoneNumbers('055 294883, 055 23885'), [
      '055294883',
      '05523885',
    ]);
    expect(parsePhoneNumbers('112'), ['112']);
    // Dashes inside one number.
    for (final (text, number) in [
      ('0438-12345', '043812345'),
      ('055 - 294883', '055294883'),
      ('06-12345678', '0612345678'),
      ('+1 212-555-1234', '+12125551234'),
      ('+1-212-555-1234', '+12125551234'),
      ('1-800-555-1234', '18005551234'),
      ('+39 (055) 294883', '+39055294883'),
      ('+33 1-23-45-67-89', '+33123456789'),
      ('03-1234-5678', '0312345678'),
      // The switchboard of a firm, in Germany.
      ('+49 89 123456-0', '+49891234560'),
      // The country code is not part of what comes before the dash.
      ('+390583-294883', '+390583294883'),
      ('0039 055 - 294883', '0039055294883'),
      ('+1 (212) 555 - 1234', '+12125551234'),
      ('+353 1 - 6771234', '+35316771234'),
    ]) {
      expect(parsePhoneNumbers(text), [number], reason: text);
    }
    // Codes, extensions, "or" and prefixes: a wrong number is worse than none.
    for (final text in [
      '*#06#',
      '*21*055294883#',
      '055 294883 int. 5',
      '055 294883/4',
      '+44 (0)20 7946 0958',
      '0044 (0)20 7946 0958',
      // From one number to another, or two numbers.
      '055 294883-85',
      '+39 055 294883-4',
      '055 29 48 83-85',
      '055-2948-83 - 85',
      '055 294883 \u2013 294885',
      '0551234-0551235',
      '055 1234 - 055 1235',
      '055 1234-1235',
      '055 1234-055 1235',
      '055 1234 055 1235',
      '055 29 48 83-884',
      '0572 70341-70342',
      '+39 0572 70341-70342',
      '055-294883-294885',
      '055-294-883-885',
      '055 294883 (85)',
      '055+294883',
      '12',
      '1234567890123456',
      '',
    ]) {
      expect(parsePhoneNumbers(text), isEmpty, reason: text);
    }
    // One wrong number does not hide the others.
    expect(parsePhoneNumbers('*#06#; 055 294883'), ['055294883']);
  });

  test('only open_link.dart uses url_launcher', () {
    final users = [
      for (final file in Directory('lib').listSync(recursive: true))
        if (file is File &&
            file.path.endsWith('.dart') &&
            file.readAsStringSync().contains('package:url_launcher'))
          file.uri.pathSegments.last,
    ];

    expect(users, ['open_link.dart']);
  });
}
