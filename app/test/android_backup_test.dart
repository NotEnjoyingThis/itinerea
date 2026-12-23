// SPDX-License-Identifier: GPL-3.0-or-later

// Android must not copy the trips to Google's backup or to another phone
// (PRD 4.3). CI checks the manifest inside the APK too, where a package could
// have changed it.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

const _main = 'android/app/src/main';

/// The file without its comments, so a commented-out line counts as missing.
String _xml(String path) =>
    File('$_main/$path')
        .readAsStringSync()
        .replaceAll(RegExp('<!--.*?-->', dotAll: true), '');

void main() {
  test('the manifest turns the backup off and names the rules', () {
    final application = RegExp('<application[^>]*>')
        .firstMatch(_xml('AndroidManifest.xml'))![0]!;

    expect(application, contains('android:allowBackup="false"'));
    expect(
      application,
      contains('android:dataExtractionRules="@xml/data_extraction_rules"'),
    );
  });

  // From Android 12 on, some phones copy the app to a new phone even with
  // allowBackup="false": only these rules stop them.
  for (final section in ['cloud-backup', 'device-transfer']) {
    test('<$section> leaves every folder out and lets none in', () {
      final rules = RegExp(
        '<$section[^>]*>(.*?)</$section>',
        dotAll: true,
      ).firstMatch(_xml('res/xml/data_extraction_rules.xml'))![1]!;

      final excluded = RegExp(r'<exclude\s+domain="(\w+)"\s+path="\."\s*/>')
          .allMatches(rules)
          .map((match) => match[1])
          .toSet();
      expect(excluded, {
        'root',
        'file',
        'database',
        'sharedpref',
        'external',
        'device_root',
        'device_file',
        'device_database',
        'device_sharedpref',
      });
      expect(rules, isNot(contains('<include')));
    });
  }
}
