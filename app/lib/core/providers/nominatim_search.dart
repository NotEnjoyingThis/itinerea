// SPDX-License-Identifier: GPL-3.0-or-later

import 'dart:math';

import '../models/place.dart';
import '../net/http_transport.dart';
import '../net/throttle.dart';
import 'providers.dart';
import 'service_provider.dart';

/// Search of the destinations of a trip on Nominatim, the OpenStreetMap
/// search (PRD 5.2, F1.1): one request when the user asks for it.
///
/// Its usage policy (PRD 5.6) forbids search as you type and allows "an
/// absolute maximum of 1 request per second", counting every user of the
/// app: this class is never used while typing, its throttle is the one of
/// every request to Nominatim, and the answers are kept for 30 days
/// (DestinationLookup).
class NominatimDestinationSearch implements DestinationSearchProvider {
  /// Creates the search on the instance at [baseUrl].
  NominatimDestinationSearch({
    required this._transport,
    required this._throttle,
    Uri? baseUrl,
  }) : baseUrl = baseUrl ?? defaultBaseUrl;

  /// The public instance of the OpenStreetMap Foundation.
  static final Uri defaultBaseUrl = Uri.parse(
    'https://nominatim.openstreetmap.org/',
  );

  /// Most places asked for.
  static const int resultLimit = 5;

  /// Largest extent kept, in kilometres: it means "this much or more".
  static const int maxExtentKm = 500;

  final HttpTransport _transport;
  final Throttle _throttle;

  @override
  final Uri baseUrl;

  @override
  String get id => 'nominatim-osmf';

  @override
  ServiceCategory get category => ServiceCategory.placeSearch;

  @override
  Future<List<PlaceSuggestion>> search(
    String query, {
    required String language,
  }) async {
    final uri = baseUrl
        .resolve('search')
        .replace(
          queryParameters: {
            'q': query,
            'format': 'jsonv2',
            'accept-language': language,
            'limit': '$resultLimit',
          },
        );
    final response = await _throttle.run(() => _transport.get(uri));
    return parse(response.json());
  }

  /// Reads the answer of a search. Places without a name or a valid position
  /// are left out. Of those that read the same, name and address, only the
  /// first stays, the most important: Paris is a city, a district and an
  /// arrondissement, and nobody could tell them apart. A town and its
  /// province are two places, and the town goes first: who writes "Lucca"
  /// means the town, and the service puts the province before it. Texts are
  /// cut to a sensible length: the answer comes from outside.
  static List<PlaceSuggestion> parse(Object? json) {
    if (json is! List<Object?>) {
      throw const ServiceFailure(ServiceFailureKind.badResponse, 'not a list');
    }
    final seen = <(String, String, bool)>{};
    final places = <PlaceSuggestion>[];
    for (final item in json) {
      final found = _suggestion(item);
      if (found == null) continue;
      final (name, where) = (found.place.name, _where(found.place));
      if (!seen.add((name, where, found.area != null))) continue;
      // Before the province of the same name it is in, if there is one.
      final province = !_isTown(item)
          ? -1
          : places.indexWhere(
              (other) =>
                  other.area == WideArea.county &&
                  other.place.name == name &&
                  ', $where'.endsWith(', ${_where(other.place)}'),
            );
      places.insert(province < 0 ? places.length : province, found);
    }
    return places.take(resultLimit).toList();
  }

  static bool _isTown(Object? item) => switch (item) {
    {'addresstype': 'city' || 'town' || 'village'} => true,
    _ => false,
  };

  /// The address of [place] without its postcode, which only some of the
  /// places of a town have: it comes just before the country.
  static String _where(PlaceSnapshot place) {
    final parts = (place.address ?? '').split(', ');
    final last = parts.length - 2;
    if (last >= 0 && parts[last].contains(RegExp(r'\d'))) parts.removeAt(last);
    return parts.join(', ');
  }

  static PlaceSuggestion? _suggestion(Object? item) {
    if (item is! Map<String, Object?>) return null;
    final centre = _position(item['lat'], item['lon']);
    // The name first, then where it is: "Kyoto, Prefettura di Kyoto,
    // Giappone". A house has no name: "12, Via di Città, …, Siena, …".
    final parts = [
      if (item['display_name'] case final String text)
        for (final part in text.split(', '))
          if (part.trim().isNotEmpty) part.trim(),
    ];
    final name = switch (item['name']) {
      final String name when name.trim().isNotEmpty => name.trim(),
      _ => parts.take(2).join(', '),
    };
    if (centre == null || name.isEmpty) return null;
    final whole = parts.join(', ');
    final address = switch (whole) {
      _ when whole == name => '',
      _ when whole.startsWith('$name, ') => whole.substring(name.length + 2),
      _ => whole,
    };
    final type = switch (item['osm_type']) {
      'node' => 'N',
      'way' => 'W',
      'relation' => 'R',
      _ => null,
    };
    final number = item['osm_id'];
    return PlaceSuggestion(
      place: PlaceSnapshot(
        name: _clip(name),
        coordinates: centre,
        address: address.isEmpty ? null : _clip(address),
        osmId: type != null && number is int && number > 0
            ? '$type$number'
            : null,
        // Around a single point Nominatim makes the box up.
        extentKm: type == 'N' ? null : extentKm(centre, item['boundingbox']),
      ),
      category: switch (item) {
        {'category': final String key, 'type': final String value} => _clip(
          '$key:$value',
        ),
        _ => null,
      },
      area: switch (item['addresstype']) {
        'country' => WideArea.country,
        'state' => WideArea.state,
        // Without borders it is only what somebody calls a region, such as
        // the Cinque Terre.
        'region' when item['category'] == 'boundary' => WideArea.state,
        'province' || 'state_district' || 'county' => WideArea.county,
        'island' => WideArea.island,
        _ => null,
      },
    );
  }

  /// How far a place reaches from its [centre] to the farthest side of its
  /// [box] (south, north, west, east), in whole kilometres and at most
  /// [maxExtentKm]; null under one kilometre or without a box that can be
  /// read.
  ///
  /// The distances go the shorter way round the globe: they hold across the
  /// 180th meridian, where the box of a small island is as wide as the
  /// globe, and whatever the order of the sides.
  static int? extentKm(Coordinates centre, Object? box) {
    if (box is! List<Object?> || box.length != 4) return null;
    var farthest = 0.0;
    for (final (index, side) in box.indexed) {
      final corner = index < 2
          ? _position(side, '${centre.lon}')
          : _position('${centre.lat}', side);
      if (corner == null) return null;
      farthest = max(farthest, centre.distanceTo(corner) / 1000);
    }
    return farthest < 1 ? null : min(farthest.round(), maxExtentKm);
  }

  /// The position at [lat], [lon], as Nominatim writes them; null if it is
  /// not one.
  static Coordinates? _position(Object? lat, Object? lon) {
    if (lat is! String || lon is! String) return null;
    final position = (double.tryParse(lat), double.tryParse(lon));
    return switch (position) {
      // Not a number is within no limit.
      (final double lat, final double lon)
          when lat.abs() <= 90 && lon.abs() <= 180 =>
        Coordinates(lat: lat, lon: lon),
      _ => null,
    };
  }

  static String _clip(String text) =>
      text.length <= 200 ? text : text.substring(0, 200);
}
