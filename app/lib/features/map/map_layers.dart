// SPDX-License-Identifier: GPL-3.0-or-later

import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../core/models/cache.dart';
import '../../core/providers/map_places.dart';
import '../../core/providers/providers.dart';

/// What the layers say about the places of the area on the map (F1.7).
enum LayersNotice {
  /// The map shows too large an area: the user has to zoom in.
  zoomIn,

  /// The places are on their way, and it is taking a while.
  searching,

  /// The area has no places of the layers that are on.
  none,

  /// Some places are missing: no network, or the service is busy.
  incomplete,
}

/// The layers of the map of a trip (F1.7): which are on, none at first, and
/// the places of the area the user looks at. It reads only when the map asks
/// it to, once it is still: never while it moves.
class MapLayers extends ChangeNotifier {
  /// A reading that takes longer than this says so.
  static const Duration slowAfter = Duration(milliseconds: 500);

  Set<PoiLayer> _on = const {};
  // Of every layer: turning on another one shows its places at once.
  List<MapPlace> _read = const [];
  BoundingBox? _area;
  double _zoom = 0;
  LayersNotice? _notice;
  // Grows with every reading: the answer to an older one is dropped.
  int _reading = 0;
  Timer? _slow;

  /// The layers that are on.
  Set<PoiLayer> get on => _on;

  /// The places of the layers that are on, inside the area read last or a
  /// little outside.
  Iterable<MapPlace> get places =>
      _read.where((place) => _on.contains(place.kind.layer));

  /// The zoom of the map when it was read last, to group the [places].
  double get zoom => _zoom;

  /// What to tell the user; null when the places speak for themselves.
  LayersNotice? get notice {
    final area = _area;
    if (_notice != null || area == null) return _notice;
    return places.any((place) => area.contains(place.coordinates))
        ? null
        : LayersNotice.none;
  }

  /// Turns [layer] on or off. After the first one the map has to [read].
  void toggle(PoiLayer layer) {
    _on = _on.contains(layer) ? _on.difference({layer}) : {..._on, layer};
    if (_on.isEmpty) {
      _stop();
      _read = const [];
      _area = null;
      _notice = null;
    }
    notifyListeners();
  }

  /// Reads from [poi] the places of [area], what a map at [zoom] shows,
  /// named in [language]. The places read before stay until then.
  Future<void> read(
    PoiProvider poi,
    BoundingBox area, {
    required double zoom,
    required String language,
  }) async {
    if (_on.isEmpty) return;
    if (zoom < poi.minimumZoom || !poi.covers(area)) {
      _stop();
      _zoom = zoom;
      _read = const [];
      _area = null;
      _notice = LayersNotice.zoomIn;
      return notifyListeners();
    }
    final reading = ++_reading;
    if (_zoom != zoom || _notice == LayersNotice.zoomIn) {
      _zoom = zoom;
      if (_notice == LayersNotice.zoomIn) _notice = null;
      notifyListeners();
    }
    _slow ??= Timer(slowAfter, () {
      _notice = LayersNotice.searching;
      notifyListeners();
    });
    final (:places, :complete) = await poi.places(area, language: language);
    if (reading != _reading) return;
    _stop();
    _read = places;
    _area = area;
    _notice = complete ? null : LayersNotice.incomplete;
    notifyListeners();
  }

  /// Waits for no reading any more.
  void _stop() {
    _reading++;
    _slow?.cancel();
    _slow = null;
  }

  @override
  void dispose() {
    _stop();
    super.dispose();
  }
}
