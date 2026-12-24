// SPDX-License-Identifier: GPL-3.0-or-later

import 'dart:convert';

import 'package:drift/drift.dart';

import 'cache_database.dart';

/// A value read from the cache.
class CacheEntry {
  /// Creates an entry.
  const CacheEntry({required this.value, required this.fetchedAt});

  /// The value, decoded from JSON.
  final Object? value;

  /// When the value was downloaded, in UTC.
  final DateTime fetchedAt;
}

/// Reads and writes the values of the cache database (PRD 8.5) as JSON, by
/// kind and key. Neither fails, on a full disk or with a damaged file:
/// everything in the cache can be downloaded again.
class CacheStore {
  /// Creates the store on [_db].
  CacheStore(this._db);

  final CacheDatabase _db;

  // What could not be saved: known until the app closes, so that it is shown
  // and not downloaded again and again.
  final _unsaved = <(String, String), CacheEntry>{};

  /// The value of [kind] saved under [key]; null if there is none or it
  /// cannot be read.
  Future<CacheEntry?> read(String kind, String key) async {
    if (_unsaved[(kind, key)] case final entry?) return entry;
    try {
      final row =
          await (_db.select(_db.cacheRows)..where(
                (row) => row.kind.equals(kind) & row.cacheKey.equals(key),
              ))
              .getSingleOrNull();
      if (row == null) return null;
      return CacheEntry(
        value: jsonDecode(row.value),
        fetchedAt: DateTime.fromMillisecondsSinceEpoch(
          row.fetchedAtMillis,
          isUtc: true,
        ),
      );
    } on Exception {
      return null;
    }
  }

  /// Saves [value] of [kind] under [key], replacing what was there.
  /// [expiresAt] is when it should be downloaded again; null if never.
  Future<void> write(
    String kind,
    String key,
    Object? value, {
    required DateTime fetchedAt,
    DateTime? expiresAt,
  }) async {
    final json = jsonEncode(value);
    final row = CacheRowsCompanion.insert(
      kind: kind,
      cacheKey: key,
      value: json,
      fetchedAtMillis: fetchedAt.millisecondsSinceEpoch,
      expiresAtMillis: Value(expiresAt?.millisecondsSinceEpoch),
    );
    try {
      await _db.into(_db.cacheRows).insertOnConflictUpdate(row);
      _unsaved.remove((kind, key));
    } on Exception {
      _unsaved[(kind, key)] = CacheEntry(
        value: jsonDecode(json),
        fetchedAt: fetchedAt,
      );
    }
  }
}
