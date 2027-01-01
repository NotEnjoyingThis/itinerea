// SPDX-License-Identifier: GPL-3.0-or-later

import '../database/cache_store.dart';
import '../models/place.dart';
import '../time/saved_dates.dart';
import 'providers.dart';

/// The searches of the destinations of a trip (F1.1): from the cache of this
/// device when it knows them, from the service otherwise (PRD 5.4, 8.5).
///
/// Nominatim asks that "Results must be cached" and may block "Clients
/// sending repeatedly the same query" (PRD 5.6): the same text is not
/// searched again for 30 days.
class DestinationLookup {
  /// Creates the lookup on [_provider], keeping the answers in [_cache].
  DestinationLookup(this._provider, this._cache, {DateTime Function()? now})
    : _now = now ?? DateTime.now;

  /// Kind of the values in the cache. Not "destinationSearch", as it was
  /// while a town and its province were one place: those answers are wrong.
  static const String cacheKind = 'destinationPlaces';

  /// After this time a text is searched again.
  static const Duration lifetime = Duration(days: 30);

  final DestinationSearchProvider _provider;
  final CacheStore _cache;
  final DateTime Function() _now;

  // Searches under way, by key: the same one asked again meanwhile waits
  // for the same answer.
  final _searching = <String, Future<List<PlaceSuggestion>>>{};

  /// The places found for [text], named in [language]: none if there are
  /// none, or if the text is blank.
  ///
  /// Throws a ServiceFailure when the service cannot answer.
  Future<List<PlaceSuggestion>> search(
    String text, {
    required String language,
  }) async {
    final query = text.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (query.isEmpty) return const [];
    // The names come in the language asked for: each has its own answer.
    final key = '$language|${query.toLowerCase()}';
    return _searching[key] ??= _search(key, query, language).whenComplete(() {
      // Remove gives back this very future: waiting for it here would never
      // end, and its callers already listen to it.
      _searching.remove(key)?.ignore();
    });
  }

  Future<List<PlaceSuggestion>> _search(
    String key,
    String query,
    String language,
  ) async {
    final entry = await _cache.read(cacheKind, key);
    if (entry != null) {
      // An answer dated in the future (a clock that was wrong) is old too.
      final age = ageOf(entry.fetchedAt, now: _now());
      final known = age != null && age < lifetime ? _read(entry.value) : null;
      if (known != null) return known;
    }
    final found = await _provider.search(query, language: language);
    final now = _now().toUtc();
    await _cache.write(
      cacheKind,
      key,
      [
        for (final PlaceSuggestion(:place, :category, :area) in found)
          {'place': place.toJson(), 'category': ?category, 'area': ?area?.name},
      ],
      fetchedAt: now,
      expiresAt: now.add(lifetime),
    );
    return found;
  }

  /// The places kept in the cache; null if they cannot be read.
  static List<PlaceSuggestion>? _read(Object? value) {
    if (value is! List<Object?>) return null;
    try {
      return [
        for (final item in value)
          switch (item) {
            {'place': final Map<String, Object?> place} => PlaceSuggestion(
              place: PlaceSnapshot.fromJson(place),
              category: switch (item) {
                {'category': final String category} => category,
                _ => null,
              },
              area: WideArea.values.asNameMap()[item['area']],
            ),
            _ => throw const FormatException('Not a place'),
          },
      ];
    } on FormatException {
      return null;
    }
  }
}
