// SPDX-License-Identifier: GPL-3.0-or-later

// Only `Messages` shows a message at the bottom of the screen: an error shown
// by itself would wait, unseen, behind a "Restore" that stays.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('every message goes through Messages', () {
    final others = [
      for (final file in Directory('lib').listSync(recursive: true))
        if (file is File &&
            file.path.endsWith('.dart') &&
            !file.path.endsWith('messages.dart') &&
            file.readAsStringSync().contains(
              RegExp(r'ScaffoldMessenger\.of|showSnackBar|\bSnackBar\('),
            ))
          file.path,
    ];
    expect(others, isEmpty, reason: 'Use messagesProvider (PRD 9.5)');
  });
}
