// SPDX-License-Identifier: GPL-3.0-or-later

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/web_address.dart';

/// What happened to a link given to the system.
enum OpenOutcome {
  /// The system took the link. An app that is not installed cannot be told
  /// apart: its https link opens its web site, and that counts as opened.
  opened,

  /// No app took the link.
  failed,

  /// The app does not open links of this kind (PRD 13).
  refused,
}

/// Gives a link to the system: `launchUrl`, except in tests.
typedef LinkLauncher = Future<bool> Function(Uri link, {LaunchMode mode});

/// How links are given to the system. Tests override it.
final linkLauncherProvider = Provider<LinkLauncher>((ref) => launchUrl);

/// Opens links outside the app (F1.12).
final linkOpenerProvider = Provider<LinkOpener>(
  (ref) => LinkOpener(ref.watch(linkLauncherProvider)),
);

/// Opens web pages, phone numbers and navigation apps, always outside the
/// app. The only place that uses `url_launcher`: links come from files and
/// other devices too, so each kind accepts its own schemes and no other
/// (PRD 13).
class LinkOpener {
  /// Creates the opener on [_launch].
  const LinkOpener(this._launch);

  final LinkLauncher _launch;

  /// Opens a web page: http and https only ([parseWebAddress]).
  Future<OpenOutcome> openWeb(String address) async {
    final link = parseWebAddress(address);
    return link == null ? OpenOutcome.refused : _open(link);
  }

  /// Opens the phone app with [number] ready to call; it does not call.
  Future<OpenOutcome> openPhone(String number) async =>
      _phoneNumber.hasMatch(number)
      ? _open(Uri(scheme: 'tel', path: number))
      : OpenOutcome.refused;

  /// Opens a link to a navigation app, made by navigator_links.dart.
  Future<OpenOutcome> openNavigator(Uri link) async =>
      link.isScheme('https') || link.isScheme('geo')
      ? _open(link)
      : OpenOutcome.refused;

  Future<OpenOutcome> _open(Uri link) async {
    try {
      // The default mode shows web pages inside the app on Android.
      final opened = await _launch(link, mode: LaunchMode.externalApplication);
      return opened ? OpenOutcome.opened : OpenOutcome.failed;
    } on Exception {
      // Some platforms throw where the others return false.
      return OpenOutcome.failed;
    }
  }
}

/// Digits, with a "+" before them at most: never the codes with "*" and "#"
/// that change the settings of a phone.
final _phoneNumber = RegExp(r'^\+?[0-9]{3,15}$');

/// The numbers to call in the phone of a place, as written by a person or in
/// OpenStreetMap: "+39 055 294883; +39 055 23885" has two.
///
/// What cannot be read for sure gives no number, rather than a wrong one:
/// letters (an extension), "/" (another number, or an area code), "(0)", to
/// be dialled in some countries only, and what is in [_ranges].
List<String> parsePhoneNumbers(String text) => [
  for (final part in text.split(RegExp('[;,\n]')))
    if (!part.contains(RegExp(r'\(\s*0\s*\)')) &&
        !_ranges.any(part.replaceFirst(_countryCode, '').contains))
      if (part.replaceAll(RegExp('[\\s().$_dashes]'), '') case final number
          when _phoneNumber.hasMatch(number))
        number,
];

/// "+39" or "0039": one digit for 1 and 7, two for the ones listed, else
/// three (ITU E.164).
final _countryCode = RegExp(
  r'^\s*(?:\+|00)\s*(?:[17]|2[07]|3[0-469]|4[013-9]|5[1-8]|6[0-6]|8[1246]|'
  r'9[0-58]|\d{3})',
);

const _dashes = r'\-\u2010-\u2015';

/// A dash with something after it, but not "-0" at the end: that is the
/// switchboard of a firm, in Germany.
const _dash = '[$_dashes]\\s*(?!0\\s*\$)';

/// Texts that may hold two numbers, or the first and last of a range, rather
/// than one. The country code is already taken away.
final _ranges = [
  // "294883-85", up to 294885: one or two digits after the only dash, after
  // a space, or after 4 digits. In "1-23-45-67-89" they are of one number.
  RegExp('^[^$_dashes]*$_dash\\d{1,2}\\s*\$'),
  RegExp('(?:\\s|\\d{4})$_dash\\d{1,2}\\s*\$'),
  // "055-294883-294885", "055 1234-1235": a whole number before the dash,
  // of 6 digits in a row or 7 in groups.
  RegExp('\\d{6}\\s*$_dash\\d'),
  RegExp('(?:\\d[^\\d$_dashes]*){7}$_dash\\d'),
  // "055-294-883-885": the end of a range, after a number with dashes.
  RegExp('\\d[^$_dashes]*(?:[$_dashes][^$_dashes]*){2}$_dash\\d{3}\\s*\$'),
  // "055 294883 (85)": only an area code goes between brackets.
  RegExp(r'\d[^(]*\('),
  // "055 1234 055 1235": too long for one.
  RegExp(r'(?:\d\D*){13}'),
];
