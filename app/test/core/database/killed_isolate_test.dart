// SPDX-License-Identifier: GPL-3.0-or-later

import 'dart:isolate';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:itinerea/core/database/cache_database.dart';

/// Opens a database and closes its statements, as drift does when the app
/// ends. [closing] hears when it starts; after that it waits to be killed.
Future<void> _closeStatements(SendPort closing) async {
  final database = CacheDatabase(
    NativeDatabase.memory(
      setup: (raw) {
        final statements = [
          for (var i = 0; i < 5000; i++) raw.prepare('SELECT $i'),
        ];
        closing.send(null);
        for (final statement in statements) {
          statement.close();
        }
        // Not one statement more: Dart itself may crash if it is killed while
        // it prepares one (dart-lang/sdk#64897), and this is another test.
        while (true) {}
      },
    ),
  );
  await database.customSelect('SELECT 1').get();
}

void main() {
  // When the app ends, Dart kills the isolate of each database, wherever it
  // is. sqlite3 3.9.1 could then free a statement twice, and on Windows the
  // app crashed while it closed. Here the whole test process would crash.
  test('an isolate may be killed while it closes its statements', () async {
    for (var round = 0; round < 20; round++) {
      final closing = ReceivePort();
      final ended = ReceivePort();
      final isolate = await Isolate.spawn(
        _closeStatements,
        closing.sendPort,
        onExit: ended.sendPort,
      );
      await closing.first;
      isolate.kill(priority: Isolate.immediate);
      await ended.first;
    }
  });
}
