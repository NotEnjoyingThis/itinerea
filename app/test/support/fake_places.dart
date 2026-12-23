// SPDX-License-Identifier: GPL-3.0-or-later

import 'dart:async';

import 'package:itinerea/core/models/cache.dart';
import 'package:itinerea/core/providers/map_places.dart';
import 'package:itinerea/core/providers/providers.dart';
import 'package:itinerea/core/providers/service_provider.dart';

/// Places for the layers of the map that never reach the network or the
/// disk. Like the tiles, it gives the places of the tiles that cover the
/// area, and it remembers every area read.
class FakePlaces implements PoiProvider {
  /// Creates a service that knows [all].
  FakePlaces([this.all = const []]);

  /// Every place of the world, for this test.
  List<MapPlace> all;

  /// False when some places are missing, as without network.
  bool complete = true;

  /// While set, the answers wait for it.
  Completer<void>? pause;

  /// Every area read, in order.
  final List<BoundingBox> readings = [];

  @override
  String get id => 'places-test';

  @override
  ServiceCategory get category => ServiceCategory.poi;

  @override
  Uri get baseUrl => Uri.parse('https://places.test/');

  @override
  int get minimumZoom => placesZoom;

  @override
  bool covers(BoundingBox area) =>
      tilesOf(area).take(placesMaxTiles + 1).length <= placesMaxTiles;

  @override
  Future<({List<MapPlace> places, bool complete})> places(
    BoundingBox area, {
    required String language,
  }) async {
    readings.add(area);
    final answer = (places: _in(area), complete: complete);
    await pause?.future;
    return answer;
  }

  List<MapPlace> _in(BoundingBox area) {
    final tiles = tilesOf(area).toSet();
    return [
      for (final place in all)
        if (tilesOf(
          BoundingBox(
            southWest: place.coordinates,
            northEast: place.coordinates,
          ),
        ).any(tiles.contains))
          place,
    ];
  }
}
