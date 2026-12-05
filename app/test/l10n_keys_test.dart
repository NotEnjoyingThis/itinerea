// SPDX-License-Identifier: GPL-3.0-or-later

// Every text of the app exists in English and in Italian, and the template
// tells translators what each text is (CLAUDE.md §1.5, §4).

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

Map<String, Object?> _arb(String name) =>
    jsonDecode(File('lib/l10n/$name').readAsStringSync())
        as Map<String, Object?>;

Set<String> _texts(Map<String, Object?> arb) => {
  for (final key in arb.keys)
    if (!key.startsWith('@')) key,
};

void main() {
  test('app_en.arb and app_it.arb have the same texts', () {
    final english = _texts(_arb('app_en.arb'));
    final italian = _texts(_arb('app_it.arb'));

    expect(english.difference(italian), isEmpty, reason: 'missing in it');
    expect(italian.difference(english), isEmpty, reason: 'missing in en');
  });

  test('every text of the template has a description', () {
    final template = _arb('app_en.arb');
    bool described(String key) => switch (template['@$key']) {
      {'description': final String text} => text.isNotEmpty,
      _ => false,
    };

    expect([
      for (final key in _texts(template))
        if (!described(key)) key,
    ], isEmpty);
  });
}
