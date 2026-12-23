// SPDX-License-Identifier: GPL-3.0-or-later

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/database/data_database.dart';
import '../../core/database/database_providers.dart';
import 'navigator_links.dart';

/// The navigation app the user chose for each kind of means (F1.12).
///
/// It depends on the apps installed on this device, so it stays here: it is
/// a value the database keeps about itself, never an operation to sync nor a
/// part of a backup (PRD 8.2).
class NavigatorChoice {
  /// Creates the choice kept in [_database].
  const NavigatorChoice(this._database);

  final DataDatabase _database;

  static String _key(TravelKind kind) => 'navigator.${kind.name}';

  /// The app chosen for [kind]; null before the first choice.
  Future<NavigatorApp?> appFor(TravelKind kind) async {
    final row = await (_database.select(
      _database.metaRows,
    )..where((row) => row.name.equals(_key(kind)))).getSingleOrNull();
    return NavigatorApp.values.asNameMap()[row?.value];
  }

  /// Remembers [app] for [kind], in place of the one before.
  Future<void> remember(TravelKind kind, NavigatorApp app) => _database
      .into(_database.metaRows)
      .insertOnConflictUpdate(
        MetaRowsCompanion.insert(name: _key(kind), value: app.name),
      );
}

/// The navigation apps chosen on this device.
final navigatorChoiceProvider = FutureProvider<NavigatorChoice>(
  (ref) async => NavigatorChoice(await ref.watch(dataDatabaseProvider.future)),
);
