// SPDX-License-Identifier: GPL-3.0-or-later

import '../time/saved_dates.dart';
import 'ids.dart';
import 'json_object.dart';
import 'place.dart';
import 'stop.dart';

/// What a route should favour (PRD 8.3, RouteProfile).
enum RoutePreference {
  /// The quickest route.
  fastest,

  /// A route with many bends.
  curvy,

  /// A scenic route.
  scenic,
}

/// What kind of scenery a scenic route looks for (PRD 8.3, F3.4).
enum ScenicType {
  /// Along the sea.
  sea,

  /// Along a lake.
  lake,

  /// In the mountains.
  mountain,

  /// Any scenery.
  any,
}

/// Preferences used to calculate a route (PRD 8.3). Embedded in trips,
/// segments and legs. The "avoid" options are preferences, not
/// prohibitions: a route may still use such roads ([Route.avoidsNotKept]).
class RouteProfile {
  /// Creates a route profile.
  const RouteProfile({
    this.preference = RoutePreference.fastest,
    this.scenicType = ScenicType.any,
    this.avoidHighways = false,
    this.avoidTolls = false,
    this.avoidUnpaved = false,
    this.avoidFerries = false,
    this.unknown = const {},
  });

  /// Reads a profile from its JSON object.
  ///
  /// Throws a [FormatException] if a value is missing or not known.
  factory RouteProfile.fromJson(Map<String, Object?> json) {
    final object = JsonObject(json);
    bool flag(String key) => object.readOptional<bool>(key) ?? false;
    return RouteProfile(
      preference: _enum(
        RoutePreference.values,
        object,
        _preference,
        missing: RoutePreference.fastest,
      ),
      scenicType: _enum(
        ScenicType.values,
        object,
        _scenicType,
        missing: ScenicType.any,
      ),
      avoidHighways: flag(_avoidHighways),
      avoidTolls: flag(_avoidTolls),
      avoidUnpaved: flag(_avoidUnpaved),
      avoidFerries: flag(_avoidFerries),
      unknown: object.unknownExcept(const {
        _preference,
        _scenicType,
        _avoidHighways,
        _avoidTolls,
        _avoidUnpaved,
        _avoidFerries,
      }),
    );
  }

  static const String _preference = 'preference';
  static const String _scenicType = 'scenicType';
  static const String _avoidHighways = 'avoidHighways';
  static const String _avoidTolls = 'avoidTolls';
  static const String _avoidUnpaved = 'avoidUnpaved';
  static const String _avoidFerries = 'avoidFerries';

  /// What the route should favour.
  final RoutePreference preference;

  /// Scenery looked for when [preference] is scenic.
  final ScenicType scenicType;

  /// Prefer roads that are not motorways.
  final bool avoidHighways;

  /// Prefer roads without tolls.
  final bool avoidTolls;

  /// Prefer paved roads.
  final bool avoidUnpaved;

  /// Prefer routes without ferries.
  final bool avoidFerries;

  /// Keys written by a newer version of the app, kept as they are.
  final Map<String, Object?> unknown;

  /// The options that apply to a route travelled by [mode] (F1.5): the
  /// "avoid" options by car and by motorbike, "Curvy" by motorbike only
  /// (by car it comes with F3.4); on foot and by bicycle none. Unpaved
  /// roads are reported, not avoided, and scenic routes come with F3.4.
  RouteProfile appliedTo(LegMode mode) => switch (mode) {
    LegMode.car || LegMode.motorbike => RouteProfile(
      preference:
          mode == LegMode.motorbike && preference == RoutePreference.curvy
          ? RoutePreference.curvy
          : RoutePreference.fastest,
      avoidHighways: avoidHighways,
      avoidTolls: avoidTolls,
      avoidFerries: avoidFerries,
    ),
    _ => const RouteProfile(),
  };

  /// The profile with the given preferences changed; the others, unknown
  /// keys included, stay.
  RouteProfile copyWith({
    RoutePreference? preference,
    bool? avoidHighways,
    bool? avoidTolls,
    bool? avoidFerries,
  }) => RouteProfile(
    preference: preference ?? this.preference,
    scenicType: scenicType,
    avoidHighways: avoidHighways ?? this.avoidHighways,
    avoidTolls: avoidTolls ?? this.avoidTolls,
    avoidUnpaved: avoidUnpaved,
    avoidFerries: avoidFerries ?? this.avoidFerries,
    unknown: unknown,
  );

  /// The profile as a JSON object, unknown keys included.
  Map<String, Object?> toJson() => {
    ...unknown,
    _preference: preference.name,
    _scenicType: scenicType.name,
    _avoidHighways: avoidHighways,
    _avoidTolls: avoidTolls,
    _avoidUnpaved: avoidUnpaved,
    _avoidFerries: avoidFerries,
  };

  /// Same preferences; the keys of a newer version are not compared.
  @override
  bool operator ==(Object other) =>
      other is RouteProfile &&
      other.preference == preference &&
      other.scenicType == scenicType &&
      other.avoidHighways == avoidHighways &&
      other.avoidTolls == avoidTolls &&
      other.avoidUnpaved == avoidUnpaved &&
      other.avoidFerries == avoidFerries;

  @override
  int get hashCode => Object.hash(
    preference,
    scenicType,
    avoidHighways,
    avoidTolls,
    avoidUnpaved,
    avoidFerries,
  );
}

/// The profile saved as [value]; null if there is none, or if it cannot be
/// read (from a newer version, or damaged).
RouteProfile? routeProfileFrom(Object? value) {
  if (value is! Map<Object?, Object?>) return null;
  try {
    return RouteProfile.fromJson(value.cast<String, Object?>());
  } on FormatException {
    return null;
  }
}

/// Roads a route profile can avoid (F1.5).
enum RouteAvoid {
  /// Motorways.
  highways,

  /// Toll roads.
  tolls,

  /// Ferries.
  ferries,
}

/// What a routing service gives for one leg (F1.5): the way, its duration
/// and its length, and how much of it is on roads the user may want to
/// avoid. Those lengths count every manoeuvre that has a part on such a
/// road: they are approximate, by excess.
class RouteCalculation {
  /// Creates the result of a calculation.
  const RouteCalculation({
    required this.geometry,
    required this.durationMin,
    required this.distanceM,
    this.highwayM = 0,
    this.tollM = 0,
    this.ferryM = 0,
    this.unpavedM = 0,
    this.fastestMin,
  });

  /// The way, as a polyline of precision 6 ([decodePolyline6]).
  final String geometry;

  /// Duration in minutes, without traffic.
  final int durationMin;

  /// Length in metres.
  final int distanceM;

  /// Metres on motorways.
  final int highwayM;

  /// Metres on toll roads.
  final int tollM;

  /// Metres on ferries.
  final int ferryM;

  /// Metres on unpaved roads.
  final int unpavedM;

  /// For a curvy route, the duration of the fastest one, in minutes; null
  /// for any other route, or when no curvy route was found.
  final int? fastestMin;
}

/// A calculated route, embedded in a leg (PRD 8.3).
///
/// It fits the leg while the means and the places of the two stops are the
/// ones it was calculated for; another stop in the same place keeps it
/// (F1.5). A route calculated again replaces the old one whole, unknown keys
/// included: they described another way.
class Route {
  /// Creates a route.
  const Route({
    required this.fromStopId,
    required this.toStopId,
    required this.mode,
    required this.geometry,
    required this.durationMin,
    required this.distanceM,
    required this.provider,
    required this.profileUsed,
    required this.computedAt,
    this.fromPlace,
    this.toPlace,
    this.highwayM = 0,
    this.tollM = 0,
    this.ferryM = 0,
    this.unpavedM = 0,
    this.fastestMin,
    this.waypoints = const [],
    this.editedByUser = false,
    this.unknown = const {},
  });

  /// Reads a route from its JSON object.
  ///
  /// Throws a [FormatException] if a value is missing, out of range or not
  /// known: the object may come from another device.
  factory Route.fromJson(Map<String, Object?> json) {
    final object = JsonObject(json);
    int amount(String key, {bool required = false}) {
      final value = required
          ? object.read<int>(key)
          : object.readOptional<int>(key) ?? 0;
      if (value < 0) throw FormatException('Invalid "$key"', json);
      return value;
    }

    return Route(
      fromStopId: EntityId(object.read<String>(_fromStopId)),
      toStopId: EntityId(object.read<String>(_toStopId)),
      fromPlace: object.readOptional<String>(_fromPlace),
      toPlace: object.readOptional<String>(_toPlace),
      mode: _enum(LegMode.values, object, _mode),
      geometry: object.read<String>(_geometry),
      durationMin: amount(_durationMin, required: true),
      distanceM: amount(_distanceM, required: true),
      highwayM: amount(_highwayM),
      tollM: amount(_tollM),
      ferryM: amount(_ferryM),
      unpavedM: amount(_unpavedM),
      fastestMin: object.readOptional<int>(_fastestMin) == null
          ? null
          : amount(_fastestMin),
      waypoints: [
        for (final point
            in object.readOptional<List<Object?>>(_waypoints) ?? const [])
          if (point is Map<Object?, Object?>)
            Coordinates.fromJson(point.cast<String, Object?>())
          else
            throw FormatException('Invalid "$_waypoints"', json),
      ],
      provider: object.read<String>(_provider),
      profileUsed: RouteProfile.fromJson(
        object
            .read<Map<Object?, Object?>>(_profileUsed)
            .cast<String, Object?>(),
      ),
      computedAt: DateTime.parse(object.read<String>(_computedAt)).toUtc(),
      editedByUser: object.readOptional<bool>(_editedByUser) ?? false,
      unknown: object.unknownExcept(const {
        _fromStopId,
        _toStopId,
        _fromPlace,
        _toPlace,
        _mode,
        _geometry,
        _durationMin,
        _distanceM,
        _highwayM,
        _tollM,
        _ferryM,
        _unpavedM,
        _fastestMin,
        _waypoints,
        _provider,
        _profileUsed,
        _computedAt,
        _editedByUser,
      }),
    );
  }

  static const String _fromStopId = 'fromStopId';
  static const String _toStopId = 'toStopId';
  static const String _fromPlace = 'fromPlace';
  static const String _toPlace = 'toPlace';
  static const String _mode = 'mode';
  static const String _geometry = 'geometry';
  static const String _durationMin = 'durationMin';
  static const String _distanceM = 'distanceM';
  static const String _highwayM = 'highwayM';
  static const String _tollM = 'tollM';
  static const String _ferryM = 'ferryM';
  static const String _unpavedM = 'unpavedM';
  static const String _fastestMin = 'fastestMin';
  static const String _waypoints = 'waypoints';
  static const String _provider = 'provider';
  static const String _profileUsed = 'profileUsed';
  static const String _computedAt = 'computedAt';
  static const String _editedByUser = 'editedByUser';

  /// Stop the route starts from.
  final EntityId fromStopId;

  /// Stop the route ends at.
  final EntityId toStopId;

  /// Place of the first stop it was calculated for: its OpenStreetMap
  /// identifier, otherwise its coordinates (as in LegEndpoints).
  final String? fromPlace;

  /// Place of the second stop, like [fromPlace].
  final String? toPlace;

  /// Means the route was calculated for.
  final LegMode mode;

  /// The way, as a polyline of precision 6 ([points]).
  final String geometry;

  /// The points of the way, read again at every call; none if [geometry]
  /// cannot be read (damaged data).
  List<Coordinates> get points {
    try {
      return decodePolyline6(geometry);
    } on FormatException {
      return const [];
    }
  }

  /// Calculated duration in minutes, without traffic: an estimate (T4).
  final int durationMin;

  /// Length in metres.
  final int distanceM;

  /// Metres on motorways, about ([RouteCalculation]).
  final int highwayM;

  /// Metres on toll roads, about.
  final int tollM;

  /// Metres on ferries, about.
  final int ferryM;

  /// Metres on unpaved roads, about.
  final int unpavedM;

  /// For a curvy route, the duration of the fastest one, in minutes; null
  /// for any other route, or when no curvy route was found ([curvyMissing]).
  final int? fastestMin;

  /// Waypoints added by dragging the route.
  final List<Coordinates> waypoints;

  /// Identifier of the service that calculated it, for example
  /// valhalla-fossgis.
  final String provider;

  /// Profile the route was calculated with.
  final RouteProfile profileUsed;

  /// Instant of calculation, in UTC.
  final DateTime computedAt;

  /// True if the user edited the route: it is then never recalculated
  /// automatically (F1.5).
  final bool editedByUser;

  /// Age after which a route shows the date it was calculated on (T4):
  /// roads change slowly, and a trip is often planned months ahead.
  static const Duration oldAfter = Duration(days: 180);

  /// True if the route was calculated more than [oldAfter] before [now], or
  /// nobody knows when ([isDatedAt]).
  bool isOldAt(DateTime now) => switch (ageOf(computedAt, now: now)) {
    final age? => age > oldAfter,
    null => true,
  };

  /// False if [computedAt] is after [now]: a clock was wrong, and the date
  /// must not be shown (T4).
  bool isDatedAt(DateTime now) => ageOf(computedAt, now: now) != null;

  /// True if a curvy route was asked for but none was found: the route is
  /// the fastest one (F1.5).
  bool get curvyMissing =>
      profileUsed.preference == RoutePreference.curvy && fastestMin == null;

  /// Minutes a curvy route takes more than the fastest one; null for any
  /// other route, or when it takes no more.
  int? get curvyExtraMin => switch (fastestMin) {
    final int fastest when durationMin > fastest => durationMin - fastest,
    _ => null,
  };

  /// The "avoid" options of [profileUsed] the route could not keep, with
  /// the metres it still travels on such roads: Valhalla takes them as
  /// preferences (PRD 16.3).
  List<(RouteAvoid, int)> get avoidsNotKept => [
    if (profileUsed.avoidHighways && highwayM > 0)
      (RouteAvoid.highways, highwayM),
    if (profileUsed.avoidTolls && tollM > 0) (RouteAvoid.tolls, tollM),
    if (profileUsed.avoidFerries && ferryM > 0) (RouteAvoid.ferries, ferryM),
  ];

  /// Keys written by a newer version of the app, kept as they are.
  final Map<String, Object?> unknown;

  /// The route as a JSON object, unknown keys included.
  Map<String, Object?> toJson() => {
    ...unknown,
    _fromStopId: fromStopId.value,
    _toStopId: toStopId.value,
    if (fromPlace != null) _fromPlace: fromPlace,
    if (toPlace != null) _toPlace: toPlace,
    _mode: mode.name,
    _geometry: geometry,
    _durationMin: durationMin,
    _distanceM: distanceM,
    _highwayM: highwayM,
    _tollM: tollM,
    _ferryM: ferryM,
    _unpavedM: unpavedM,
    if (fastestMin != null) _fastestMin: fastestMin,
    if (waypoints.isNotEmpty)
      _waypoints: [for (final point in waypoints) point.toJson()],
    _provider: provider,
    _profileUsed: profileUsed.toJson(),
    _computedAt: computedAt.toUtc().toIso8601String(),
    _editedByUser: editedByUser,
  };
}

/// The points of [encoded], a polyline of precision 6 as Valhalla writes it
/// (the format of Google with six decimals).
///
/// Throws a [FormatException] for text that is not such a polyline or has
/// a point outside the Earth: it comes from outside.
List<Coordinates> decodePolyline6(String encoded) {
  var index = 0;
  int next() {
    var result = 0;
    for (var shift = 0; ; shift += 5) {
      if (index >= encoded.length || shift > 30) {
        throw FormatException('Not a polyline', encoded, index);
      }
      final chunk = encoded.codeUnitAt(index++) - 63;
      if (chunk < 0 || chunk > 63) {
        throw FormatException('Not a polyline', encoded, index - 1);
      }
      result |= (chunk & 0x1f) << shift;
      if (chunk < 0x20) break;
    }
    return result.isOdd ? ~(result >> 1) : result >> 1;
  }

  final points = <Coordinates>[];
  var lat = 0;
  var lon = 0;
  while (index < encoded.length) {
    lat += next();
    lon += next();
    if (lat.abs() > 90000000 || lon.abs() > 180000000) {
      throw FormatException('Point outside the Earth', encoded, index);
    }
    points.add(Coordinates(lat: lat / 1e6, lon: lon / 1e6));
  }
  return points;
}

/// The value of [values] named under [key]; [missing] when there is none.
///
/// Throws a [FormatException] for a name not known, or for no name and no
/// [missing].
T _enum<T extends Enum>(
  List<T> values,
  JsonObject object,
  String key, {
  T? missing,
}) {
  final name = object.readOptional<String>(key);
  final value = name == null ? missing : values.asNameMap()[name];
  return value ?? (throw FormatException('Invalid "$key"', object.json));
}
