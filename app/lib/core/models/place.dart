// SPDX-License-Identifier: GPL-3.0-or-later

import 'dart:math';

import 'json_object.dart';

/// A WGS84 position in decimal degrees (PRD 8.1).
class Coordinates {
  /// Creates the position [lat], [lon].
  const Coordinates({
    required this.lat,
    required this.lon,
    this.unknown = const {},
  });

  /// Reads a position from its JSON object.
  factory Coordinates.fromJson(Map<String, Object?> json) {
    final object = JsonObject(json);
    return Coordinates(
      lat: object.read<num>(_lat).toDouble(),
      lon: object.read<num>(_lon).toDouble(),
      unknown: object.unknownExcept(const {_lat, _lon}),
    );
  }

  static const String _lat = 'lat';
  static const String _lon = 'lon';

  /// Latitude in decimal degrees.
  final double lat;

  /// Longitude in decimal degrees.
  final double lon;

  /// Keys written by a newer version of the app, kept as they are.
  final Map<String, Object?> unknown;

  /// The position as a JSON object, unknown keys included.
  Map<String, Object?> toJson() => {...unknown, _lat: lat, _lon: lon};

  /// Distance in metres to [other] in a straight line (haversine formula,
  /// on a sphere of the mean radius of the Earth). Good to a few metres in
  /// a kilometre, enough to tell a walk from a ride (F1.4).
  double distanceTo(Coordinates other) {
    const earthRadiusM = 6371008.8;
    double radians(double degrees) => degrees * pi / 180;
    final dLat = radians(other.lat - lat);
    final dLon = radians(other.lon - lon);
    final h =
        pow(sin(dLat / 2), 2) +
        cos(radians(lat)) * cos(radians(other.lat)) * pow(sin(dLon / 2), 2);
    return 2 * earthRadiusM * asin(min(1, sqrt(h)));
  }
}

/// A copy of the essential data of a place, stored inside stops and bookings
/// so that a trip stays complete without the cache and reaches the other
/// participants with it (PRD 8.5).
///
/// Opening hours, phone and website come from OpenStreetMap when the place is
/// chosen from a search, and the user can change them (F1.2).
class PlaceSnapshot {
  /// Creates a place snapshot.
  const PlaceSnapshot({
    required this.name,
    this.coordinates,
    this.extentKm,
    this.address,
    this.osmId,
    this.wikidataId,
    this.openingHours,
    this.phone,
    this.website,
    this.details,
    this.unknown = const {},
  });

  /// Reads a place from its JSON object.
  factory PlaceSnapshot.fromJson(Map<String, Object?> json) {
    final object = JsonObject(json);
    return PlaceSnapshot(
      name: object.read<String>(_name),
      coordinates: switch (object.readOptional<Map<Object?, Object?>>(
        _coordinates,
      )) {
        final Map<Object?, Object?> value => Coordinates.fromJson(
          value.cast<String, Object?>(),
        ),
        null => null,
      },
      extentKm: object.readOptional<int>(_extentKm),
      address: object.readOptional<String>(_address),
      osmId: object.readOptional<String>(_osmId),
      wikidataId: object.readOptional<String>(_wikidataId),
      openingHours: object.readOptional<String>(_openingHours),
      phone: object.readOptional<String>(_phone),
      website: object.readOptional<String>(_website),
      details: switch (object.readOptional<Map<Object?, Object?>>(_details)) {
        // Without a date they cannot say of when they are.
        final Map<Object?, Object?> value
            when DateTime.tryParse('${value['fetchedAt']}') != null =>
          PlaceDetails.fromJson(value.cast<String, Object?>()),
        _ => null,
      },
      unknown: object.unknownExcept(const {
        _name,
        _coordinates,
        _extentKm,
        _address,
        _osmId,
        _wikidataId,
        _openingHours,
        _phone,
        _website,
        _details,
      }),
    );
  }

  static const String _name = 'name';
  static const String _coordinates = 'coordinates';
  static const String _extentKm = 'extentKm';
  static const String _address = 'address';
  static const String _osmId = 'osmId';
  static const String _wikidataId = 'wikidataId';
  static const String _openingHours = 'openingHours';
  static const String _phone = 'phone';
  static const String _website = 'website';
  static const String _details = 'details';

  // Marks a value of copyWith that was not given, so that null can mean
  // "clear this value".
  static const Object _keep = Object();

  /// Name of the place.
  final String name;

  /// Position of the place; null for a place the user only typed the name
  /// of, without picking it from a search.
  final Coordinates? coordinates;

  /// How far the place reaches from [coordinates], in whole kilometres; 500
  /// means "500 or more". Only the destinations of a trip have it, when they
  /// come from the search (F1.1): a region or a country gives the area where
  /// to search the stops. Null for a point: a stop never has it.
  final int? extentKm;

  /// Postal address, if known.
  final String? address;

  /// OpenStreetMap identifier with its type letter, for example W477279033
  /// (N node, W way, R relation), if known.
  final String? osmId;

  /// Wikidata identifier, if known.
  final String? wikidataId;

  /// Opening hours in the OpenStreetMap opening_hours format (PRD 8.1), as
  /// written there or by the user.
  final String? openingHours;

  /// Phone number, as written in OpenStreetMap or by the user.
  final String? phone;

  /// Website: always an http or https address.
  final String? website;

  /// What OpenStreetMap gave last time for [openingHours], [phone] and
  /// [website], and when: a value that differs is not the one of that date.
  /// Only [PlaceDetails.applyTo] writes it, so only stops have it; null when
  /// the app does not know where the values come from.
  final PlaceDetails? details;

  /// Keys written by a newer version of the app, kept as they are.
  final Map<String, Object?> unknown;

  /// Returns a copy with some values replaced. A value given as null is
  /// cleared; a value not given is kept. The unknown keys are kept, and so are
  /// the [details] unless new ones are given.
  PlaceSnapshot copyWith({
    String? name,
    Object? address = _keep,
    Object? wikidataId = _keep,
    Object? openingHours = _keep,
    Object? phone = _keep,
    Object? website = _keep,
    PlaceDetails? details,
  }) {
    String? pick(Object? value, String? current) =>
        identical(value, _keep) ? current : value as String?;
    return PlaceSnapshot(
      name: name ?? this.name,
      coordinates: coordinates,
      extentKm: extentKm,
      address: pick(address, this.address),
      osmId: osmId,
      wikidataId: pick(wikidataId, this.wikidataId),
      openingHours: pick(openingHours, this.openingHours),
      phone: pick(phone, this.phone),
      website: pick(website, this.website),
      details: details ?? this.details,
      unknown: unknown,
    );
  }

  /// The place as a JSON object, unknown keys included.
  Map<String, Object?> toJson() => {
    ...unknown,
    _name: name,
    if (coordinates != null) _coordinates: coordinates!.toJson(),
    if (extentKm != null) _extentKm: extentKm,
    if (address != null) _address: address,
    if (osmId != null) _osmId: osmId,
    if (wikidataId != null) _wikidataId: wikidataId,
    if (openingHours != null) _openingHours: openingHours,
    if (phone != null) _phone: phone,
    if (website != null) _website: website,
    if (details != null) _details: details!.toJson(),
  };
}

/// The kinds of place that hold many towns (F1.1, F1.2).
enum WideArea {
  /// A province, a county, a prefecture.
  county,

  /// A region, or a state of a federation.
  state,

  /// An island.
  island,

  /// A country.
  country,
}

/// A place found by a search: while the user types the name of a stop
/// (F1.2), or when they search a destination of the trip (F1.1).
class PlaceSuggestion {
  /// Creates a suggestion.
  const PlaceSuggestion({required this.place, this.category, this.area});

  /// The place, with name, position, address and OpenStreetMap identifier.
  final PlaceSnapshot place;

  /// Kind of place as an OpenStreetMap tag, for example tourism:museum or
  /// amenity:restaurant. Used to choose an icon.
  final String? category;

  /// What a wide area is, to tell the province of Lucca from the town in the
  /// list; null for any other place. Never saved in a trip.
  final WideArea? area;
}

/// Opening hours and contacts of a place, as OpenStreetMap has them
/// (PRD 8.5). Any value may be missing: OpenStreetMap often does not know.
class PlaceDetails {
  /// Creates the details of a place.
  const PlaceDetails({
    required this.fetchedAt,
    this.openingHours,
    this.phone,
    this.website,
    this.wikidataId,
    this.access,
    this.fee,
    this.charge,
    this.coordinates,
    this.unknown = const {},
  });

  /// How far from a place its details may be, in metres: OpenStreetMap may
  /// have moved it, or have another point of a large one.
  static const double maxDistanceM = 5000;

  /// Reads details saved in the cache or in a stop. Missing or wrong values
  /// are ignored.
  factory PlaceDetails.fromJson(Map<String, Object?> json) {
    String? text(String key) => switch (json[key]) {
      final String value when value.isNotEmpty => value,
      _ => null,
    };
    return PlaceDetails(
      fetchedAt:
          DateTime.tryParse(text('fetchedAt') ?? '') ??
          DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
      openingHours: text('openingHours'),
      phone: text('phone'),
      website: text('website'),
      wikidataId: text('wikidataId'),
      access: text('access'),
      fee: text('fee'),
      charge: text('charge'),
      coordinates: switch (json['coordinates']) {
        {'lat': final num lat, 'lon': final num lon} => Coordinates(
          lat: lat.toDouble(),
          lon: lon.toDouble(),
        ),
        _ => null,
      },
      unknown: JsonObject(json).unknownExcept(const {
        'fetchedAt',
        'openingHours',
        'phone',
        'website',
        'wikidataId',
        'access',
        'fee',
        'charge',
        'coordinates',
      }),
    );
  }

  /// Opening hours in the OpenStreetMap opening_hours format.
  final String? openingHours;

  /// Phone number.
  final String? phone;

  /// Website, always an http or https address.
  final String? website;

  /// Wikidata identifier.
  final String? wikidataId;

  /// Who may enter, as the OpenStreetMap tag "access" says: for example
  /// customers. Shown for the toilets of the map (F1.7).
  final String? access;

  /// Whether one pays, as the tag "fee" says: yes, no or something else.
  final String? fee;

  /// How much one pays, as the tag "charge" says: for example 1 EUR.
  final String? charge;

  /// Where OpenStreetMap has the place, to tell whether these are the details
  /// of the right one ([areOf]).
  final Coordinates? coordinates;

  /// When the details were downloaded, in UTC.
  final DateTime fetchedAt;

  /// Keys written by a newer version of the app, kept as they are.
  final Map<String, Object?> unknown;

  /// The details as a JSON object, unknown keys included.
  Map<String, Object?> toJson() => {
    ...unknown,
    'fetchedAt': fetchedAt.toUtc().toIso8601String(),
    'openingHours': ?openingHours,
    'phone': ?phone,
    'website': ?website,
    'wikidataId': ?wikidataId,
    'access': ?access,
    'fee': ?fee,
    'charge': ?charge,
    'coordinates': ?coordinates?.toJson(),
  };

  /// False when OpenStreetMap has the place of these details more than
  /// [maxDistanceM] from [position]: they are of another one. The identifiers
  /// of the places on the map are read from the tiles (F1.7), and a change in
  /// how these write them must never give the opening hours of somewhere else.
  bool areOf(Coordinates? position) =>
      position == null ||
      coordinates == null ||
      coordinates!.distanceTo(position) <= maxDistanceM;

  /// Puts these details into [place] without undoing the user's changes; none
  /// if they are of another place ([areOf]).
  ///
  /// A value of the place is replaced when it is empty, or when it is still
  /// the one OpenStreetMap gave last time ([PlaceSnapshot.details]): then the
  /// user did not change it, and the newer value is better. A value the user
  /// wrote stays. The user cannot write the Wikidata identifier: the newest
  /// one is better.
  PlaceSnapshot applyTo(PlaceSnapshot place) {
    if (!areOf(place.coordinates)) return place;
    final previous = place.details;
    String? merge(String? current, String? last, String? fresh) =>
        current == null || current.isEmpty || current == last ? fresh : current;
    return place.copyWith(
      openingHours: merge(
        place.openingHours,
        previous?.openingHours,
        openingHours,
      ),
      phone: merge(place.phone, previous?.phone, phone),
      website: merge(place.website, previous?.website, website),
      wikidataId: wikidataId ?? place.wikidataId,
      details: PlaceDetails(
        fetchedAt: fetchedAt,
        openingHours: openingHours,
        phone: phone,
        website: website,
        unknown: {...?previous?.unknown, ...unknown},
      ),
    );
  }
}
