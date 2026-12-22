// SPDX-License-Identifier: GPL-3.0-or-later

import '../../core/database/entity_store.dart';
import '../../core/models/entity_kinds.dart';
import '../../core/models/ids.dart';
import '../../core/models/place.dart';
import '../../core/models/route.dart';
import '../../core/models/stop.dart';
import '../../core/models/time.dart';
import '../../core/models/trip.dart';
import '../trips/trip_plan.dart';
import 'stop_repository.dart';

/// What is known about a duration entered by hand (F1.4).
enum ManualDuration {
  /// The duration was not entered by hand.
  none,

  /// Entered for the stops the leg links now.
  valid,

  /// Entered for other stops or other places: it still counts in the times,
  /// but is to be checked again.
  toCheck,
}

/// Whether the saved route of a leg fits it now (F1.5).
enum RouteFit {
  /// No route is saved.
  none,

  /// Calculated for the means, the places and the preferences of now.
  fits,

  /// Calculated for the means and the places of now with other
  /// preferences: its duration still counts, but it is to be calculated
  /// again.
  otherPreferences,

  /// Calculated for another means or other places: its duration does not
  /// count until it is calculated again.
  stale,
}

/// The route to calculate for a leg (F1.5): between two positions of a
/// day, their places, a means and the preferences that apply to it. Two
/// requests are the same when these are, so that a plan in the same place
/// asks nothing new.
class RouteRequest {
  /// Creates a request.
  const RouteRequest({
    required this.fromSlotId,
    required this.toSlotId,
    required this.fromPlace,
    required this.toPlace,
    required this.mode,
    required this.from,
    required this.to,
    this.profile = const RouteProfile(),
  });

  /// Position the leg starts from.
  final EntityId fromSlotId;

  /// Position the leg ends at.
  final EntityId toSlotId;

  /// Identity of the place of the first stop ([LegEndpoints.fromPlace]).
  final String fromPlace;

  /// Identity of the place of the second stop.
  final String toPlace;

  /// How the leg is travelled.
  final LegMode mode;

  /// Where the route starts.
  final Coordinates from;

  /// Where the route ends.
  final Coordinates to;

  /// The preferences that apply to [mode] ([RouteProfile.appliedTo]).
  final RouteProfile profile;

  @override
  bool operator ==(Object other) =>
      other is RouteRequest &&
      other.fromSlotId == fromSlotId &&
      other.toSlotId == toSlotId &&
      other.fromPlace == fromPlace &&
      other.toPlace == toPlace &&
      other.mode == mode &&
      other.profile == profile;

  @override
  int get hashCode =>
      Object.hash(fromSlotId, toSlotId, fromPlace, toPlace, mode, profile);
}

/// A leg as the day shows it: from one stop to the next one, with what is
/// saved about it, if anything (PRD 8.3).
class DayLeg {
  /// Creates the leg from [from] to [to].
  const DayLeg({
    required this.from,
    required this.to,
    this.legId,
    this.chosenMode,
    this.durationMin,
    this.manual = false,
    this.manualFor,
    this.departureTime,
    this.route,
    this.routeProfile,
    this.tripProfile = const RouteProfile(),
  });

  /// Straight-line distance above which a leg of an itinerary is no longer
  /// a walk by default: its means is to be chosen.
  static const double walkLimitM = 3000;

  /// Stop the leg starts from: the one of the active plan of its position.
  final DayStop from;

  /// Stop the leg ends at.
  final DayStop to;

  /// Saved leg; null if nothing is saved about it.
  final EntityId? legId;

  /// Means chosen by the user; null for the one of the day ([modeIn]).
  final LegMode? chosenMode;

  /// Duration entered by hand, in minutes; null when there is none.
  /// [countedMinutes] gives the one that counts in the times.
  final int? durationMin;

  /// True if [durationMin] was entered by hand.
  final bool manual;

  /// What the duration entered by hand was written for.
  final LegEndpoints? manualFor;

  /// Departure entered by hand, for a means with a timetable.
  final LocalTime? departureTime;

  /// The route saved for the leg, if any; it may be for another means or
  /// other places ([routeFit]).
  final Route? route;

  /// Route preferences chosen for this leg only; null: those of the trip.
  final RouteProfile? routeProfile;

  /// Route preferences of the trip.
  final RouteProfile tripProfile;

  /// The route preferences of the leg (F1.5): its own, otherwise those of
  /// the trip. Those of the segment are not used (decision of 17/12/2026).
  RouteProfile get profile => routeProfile ?? tripProfile;

  /// The means of the leg when the user did not choose one (F1.4): car or
  /// motorbike in a roadtrip; on foot in an itinerary, unless both stops
  /// have coordinates more than [walkLimitM] apart in a straight line.
  /// Null: to be chosen.
  LegMode? defaultModeIn(SegmentInfo segment) {
    if (segment.type == SegmentType.roadtrip) {
      return segment.vehicleKind == VehicleKind.motorbike
          ? LegMode.motorbike
          : LegMode.car;
    }
    final a = from.place?.coordinates;
    final b = to.place?.coordinates;
    return a != null && b != null && a.distanceTo(b) > walkLimitM
        ? null
        : LegMode.walk;
  }

  /// How the leg is travelled in [segment]: the means chosen, otherwise the
  /// one of the day. Null: to be chosen.
  LegMode? modeIn(SegmentInfo segment) => chosenMode ?? defaultModeIn(segment);

  /// Whether the duration entered by hand still fits the stops of now.
  ManualDuration get manualDuration {
    if (!manual || durationMin == null) return ManualDuration.none;
    // Without the stops it was entered for (data from elsewhere), it cannot
    // be told to fit: it is to be checked (T4).
    return manualFor == _endpointsNow
        ? ManualDuration.valid
        : ManualDuration.toCheck;
  }

  /// Whether the saved route fits the leg travelled by [mode] (F1.5). The
  /// places count, not the stops: another plan in the same place keeps it.
  RouteFit routeFit(LegMode? mode) {
    final route = this.route;
    if (route == null) return RouteFit.none;
    final now = _endpointsNow;
    if (route.mode != mode ||
        route.fromPlace != now.fromPlace ||
        route.toPlace != now.toPlace) {
      return RouteFit.stale;
    }
    return route.profileUsed == profile.appliedTo(route.mode)
        ? RouteFit.fits
        : RouteFit.otherPreferences;
  }

  /// The route to ask for the leg travelled by [mode] (F1.5); null for a
  /// means without a calculated route, a means to be chosen, or a stop
  /// without coordinates. Whether one is needed says [routeFit].
  RouteRequest? routeRequest(LegMode? mode) {
    final a = from.place?.coordinates;
    final b = to.place?.coordinates;
    if (mode == null || !mode.hasRoute || a == null || b == null) return null;
    final at = _endpointsNow;
    return RouteRequest(
      fromSlotId: from.slotId,
      toSlotId: to.slotId,
      fromPlace: at.fromPlace!,
      toPlace: at.toPlace!,
      mode: mode,
      from: a,
      to: b,
      profile: profile.appliedTo(mode),
    );
  }

  /// True if [plan], another plan of one of the two stops, would leave
  /// without its places a route edited by hand that fits now: the app asks
  /// before changing plan (F1.6).
  bool losesEditedRoute(DayStop plan) {
    final route = this.route;
    if (route == null || !route.editedByUser) return false;
    final changed = DayLeg(
      from: plan.slotId == from.slotId ? plan : from,
      to: plan.slotId == to.slotId ? plan : to,
      route: route,
    );
    return routeFit(route.mode) != RouteFit.stale &&
        changed.routeFit(route.mode) == RouteFit.stale;
  }

  /// [calculation] as the route of the leg travelled by [mode], for its
  /// stops and places of now, calculated by the service [provider] at [now]
  /// with [profile]: by default, the preferences of the leg for [mode].
  /// Through [waypoints] it is a route edited by hand; without any it is the
  /// one the service proposes.
  Route routeOf(
    RouteCalculation calculation, {
    required LegMode mode,
    required String provider,
    required DateTime now,
    RouteProfile? profile,
    List<Coordinates> waypoints = const [],
  }) {
    final at = _endpointsNow;
    return Route(
      fromStopId: at.fromStopId,
      toStopId: at.toStopId,
      fromPlace: at.fromPlace,
      toPlace: at.toPlace,
      mode: mode,
      geometry: calculation.geometry,
      durationMin: calculation.durationMin,
      distanceM: calculation.distanceM,
      highwayM: calculation.highwayM,
      tollM: calculation.tollM,
      ferryM: calculation.ferryM,
      unpavedM: calculation.unpavedM,
      fastestMin: calculation.fastestMin,
      provider: provider,
      profileUsed: profile ?? this.profile.appliedTo(mode),
      computedAt: now.toUtc(),
      waypoints: waypoints,
      editedByUser: waypoints.isNotEmpty,
    );
  }

  /// The duration that counts in the times when the leg is travelled by
  /// [mode] (F1.4, F1.5): the one entered by hand, otherwise the calculated
  /// one while its route is for this means and these places. Null while
  /// unknown: the times count it 0, and the day says so (T4).
  int? countedMinutes(LegMode? mode) {
    if (manualDuration != ManualDuration.none) return durationMin;
    return countsRoute(mode) ? route!.durationMin : null;
  }

  /// True when the duration that counts is the calculated one: none entered
  /// by hand, and a route that still counts for [mode] ([routeFit]).
  bool countsRoute(LegMode? mode) =>
      manualDuration == ManualDuration.none &&
      switch (routeFit(mode)) {
        RouteFit.fits || RouteFit.otherPreferences => true,
        RouteFit.none || RouteFit.stale => false,
      };

  /// The stops of the leg and their places, as they are now.
  LegEndpoints get _endpointsNow => LegEndpoints(
    fromStopId: from.stopId,
    toStopId: to.stopId,
    fromPlace: _placeKey(from.place),
    toPlace: _placeKey(to.place),
  );

  /// Identity of a place: its OpenStreetMap identifier, otherwise its
  /// coordinates to about a metre; null without a place.
  static String? _placeKey(PlaceSnapshot? place) {
    if (place == null) return null;
    if (place.osmId case final String osmId) return osmId;
    final at = place.coordinates;
    return at == null
        ? null
        : '${at.lat.toStringAsFixed(5)},${at.lon.toStringAsFixed(5)}';
  }
}

/// Reads and writes the legs of a day (F1.4).
///
/// A leg is two entities, like a stop: the link between two positions
/// (`LegSlot`) and the leg under one plan (`Leg`). They are saved only when
/// the leg gets some data; a leg nobody changed is worked out from the order
/// of the stops. A saved leg stays when the stops move, and is used again
/// when the same two positions are neighbours again, in the same order and
/// in the same day (PRD 8.3).
class LegRepository {
  /// Creates the repository on [_store].
  const LegRepository(this._store);

  /// Longest duration of a leg entered by hand: one day.
  static const int maxDurationMin = 24 * 60;

  final EntityStore _store;

  /// The legs between the neighbouring [stops] of day [dayId], in order:
  /// one less than the stops.
  Future<List<DayLeg>> legsOfDay(EntityId dayId, List<DayStop> stops) async {
    if (stops.length < 2) return const [];
    final slots = await _slotsByPair(dayId);
    final tripId = (await _store.read(dayId))?.tripId;
    final trip = tripId == null ? null : await _store.read(tripId);
    final tripProfile =
        routeProfileFrom(trip?.fields['defaultRouteProfile']) ??
        const RouteProfile();
    return [
      for (var i = 1; i < stops.length; i++)
        await _toDayLeg(
          stops[i - 1],
          stops[i],
          slots[(stops[i - 1].slotId, stops[i].slotId)],
          tripProfile,
        ),
    ];
  }

  /// Chooses how [leg] is travelled (F1.4). What was entered by hand for
  /// the old means goes: the duration, and the departure if the new means
  /// has no timetable.
  ///
  /// Returns the leg as it was if something entered by hand went, for
  /// [restore]; otherwise null.
  Future<DayLeg?> setMode({
    required EntityId tripId,
    required EntityId dayId,
    required DayLeg leg,
    required LegMode mode,
    DateTime? now,
  }) async {
    if (mode == leg.chosenMode) return null;
    return _store.atomically(() async {
      final id = await _legFor(tripId, dayId, leg, now);
      // The leg as saved now, which "Restore" puts back: it may have
      // changed since [leg] was read.
      final saved = _dayLegOf(leg.from, leg.to, (await _store.read(id))!);
      if (mode == saved.chosenMode) return null;
      final dropsDeparture = saved.departureTime != null && !mode.hasTimetable;
      await _store.set(id, {
        'mode': mode.name,
        'durationMin': null,
        'manual': false,
        'manualFor': null,
        if (dropsDeparture) 'departureTime': null,
      });
      return saved.manualDuration != ManualDuration.none || dropsDeparture
          ? saved
          : null;
    });
  }

  /// Puts back [previous], the leg as [setMode] returned it ("Restore",
  /// PRD 9.5): means, duration and departure.
  Future<void> restore({
    required EntityId tripId,
    required EntityId dayId,
    required DayLeg previous,
  }) => _store.atomically(() async {
    final id = await _legFor(tripId, dayId, previous, null);
    await _store.set(id, {
      'mode': previous.chosenMode?.name,
      'durationMin': previous.durationMin,
      'manual': previous.manual,
      'manualFor': _endpointsJson(previous.manualFor),
      'departureTime': previous.departureTime?.toIso(),
    });
  });

  /// Enters the duration of [leg] by hand, in minutes, for the stops it
  /// links now. The duration is for [mode], which the leg keeps from now on.
  ///
  /// Throws an [ArgumentError] for a duration outside 0–24 hours.
  Future<void> setDuration({
    required EntityId tripId,
    required EntityId dayId,
    required DayLeg leg,
    required LegMode mode,
    required int minutes,
    DateTime? now,
  }) async {
    if (minutes < 0 || minutes > maxDurationMin) {
      throw ArgumentError.value(minutes, 'minutes', 'Not a duration');
    }
    await _store.atomically(() async {
      final id = await _legFor(tripId, dayId, leg, now);
      await _store.set(id, {
        'mode': mode.name,
        'durationMin': minutes,
        'manual': true,
        'manualFor': _endpointsJson(leg._endpointsNow),
        // As with [setMode]: only a means with a timetable has a departure.
        if (!mode.hasTimetable) 'departureTime': null,
      });
    });
  }

  /// Sets the route preferences of [leg] only (F1.5); null: those of the
  /// trip again. Its route is then calculated again.
  Future<void> setRouteProfile({
    required EntityId tripId,
    required EntityId dayId,
    required DayLeg leg,
    required RouteProfile? profile,
    DateTime? now,
  }) async {
    if (profile == null && leg.legId == null) return;
    await _store.atomically(() async {
      final id = await _legFor(tripId, dayId, leg, now);
      await _store.set(id, {'routeProfile': profile?.toJson()});
    });
  }

  /// Removes the duration of [leg] entered by hand; the means stays.
  Future<void> clearDuration(DayLeg leg) async {
    final id = leg.legId;
    if (id == null) return;
    await _store.set(id, {
      'durationMin': null,
      'manual': false,
      'manualFor': null,
    });
  }

  /// Confirms the duration of [leg] entered by hand for the stops it links
  /// now ("It is still right"): it is no longer to be checked.
  Future<void> confirmDuration(DayLeg leg) async {
    final id = leg.legId;
    if (id == null || leg.manualDuration == ManualDuration.none) return;
    await _store.set(id, {'manualFor': _endpointsJson(leg._endpointsNow)});
  }

  /// Saves [route], calculated for [leg] as it was read, in place of the
  /// route saved before (F1.5). Nothing is saved if the leg changed
  /// meanwhile: another means chosen, other places, the stops no longer
  /// neighbours, or a route edited by hand saved, which only the user
  /// replaces ([replaceEdited]). Returns true if the route was saved.
  Future<bool> saveRoute({
    required EntityId tripId,
    required EntityId dayId,
    required DayLeg leg,
    required Route route,
    bool replaceEdited = false,
  }) => _store.atomically(() async {
    final stops = await StopRepository(_store).stopsOfDay(dayId);
    final at = stops.indexWhere((stop) => stop.slotId == leg.from.slotId);
    if (at < 0 || at + 1 >= stops.length) return false;
    final now = DayLeg(from: stops[at], to: stops[at + 1])._endpointsNow;
    if (stops[at + 1].slotId != leg.to.slotId ||
        now.fromPlace != route.fromPlace ||
        now.toPlace != route.toPlace) {
      return false;
    }
    final id = await _legFor(tripId, dayId, leg, null);
    final saved = _dayLegOf(leg.from, leg.to, (await _store.read(id))!);
    if (saved.chosenMode != leg.chosenMode ||
        (!replaceEdited && (saved.route?.editedByUser ?? false))) {
      return false;
    }
    await _store.set(id, {'route': route.toJson()});
    return true;
  });

  /// Saves [route], edited by the user for [leg] as it was read (S07), in
  /// place of any route saved before, with [profile], the preferences of
  /// the leg only (null: those of the trip). Both or neither: nothing is
  /// saved if the leg changed meanwhile, as with [saveRoute]. Returns true if
  /// they were saved.
  Future<bool> saveEditedRoute({
    required EntityId tripId,
    required EntityId dayId,
    required DayLeg leg,
    required Route route,
    required RouteProfile? profile,
  }) => _store.atomically(() async {
    final saved = await saveRoute(
      tripId: tripId,
      dayId: dayId,
      leg: leg,
      route: route,
      replaceEdited: true,
    );
    if (saved) {
      await setRouteProfile(
        tripId: tripId,
        dayId: dayId,
        leg: leg,
        profile: profile,
      );
    }
    return saved;
  });

  /// Forgets the route saved for [leg], also one edited by hand: the day
  /// calculates the proposed one again.
  Future<void> clearRoute(DayLeg leg) async {
    final id = leg.legId;
    if (id != null) await _store.set(id, {'route': null});
  }

  /// Sets the departure of [leg] by hand, or removes it with null.
  ///
  /// Throws a [StateError] if the means saved for the leg has no timetable.
  Future<void> setDepartureTime(DayLeg leg, LocalTime? time) async {
    final id = leg.legId;
    // Removing a departure needs no timetable; a leg never saved has none.
    if (time == null) {
      if (id != null) await _store.set(id, {'departureTime': null});
      return;
    }
    await _store.atomically(() async {
      // The means saved now: it may have changed since [leg] was read.
      final saved = id == null ? null : await _store.read(id);
      final mode = LegMode.values.asNameMap()[saved?.fields['mode']];
      if (id == null || !(mode?.hasTimetable ?? false)) {
        throw StateError('Only a means with a timetable has a departure');
      }
      await _store.set(id, {'departureTime': time.toIso()});
    });
  }

  /// The saved leg of the active plan between the positions of [leg],
  /// created with its link if missing.
  Future<EntityId> _legFor(
    EntityId tripId,
    EntityId dayId,
    DayLeg leg,
    DateTime? now,
  ) async {
    final createdAt = (now ?? DateTime.now()).toUtc().toIso8601String();
    // Read again: the leg may have been saved since the day was read.
    final slot = (await _slotsByPair(dayId))[(leg.from.slotId, leg.to.slotId)];
    final EntityId slotId;
    final Plan plan;
    if (slot != null) {
      if (await _activeLeg(slot) case final saved?) return saved.id;
      slotId = slot.id;
      plan = _plan(slot.fields['activePlan']);
    } else {
      slotId = EntityId.generate();
      plan = Plan.a;
      await _store.create(
        entity: EntityKinds.legSlot,
        id: slotId,
        tripId: tripId,
        fields: {
          'dayId': dayId.value,
          'fromSlotId': leg.from.slotId.value,
          'toSlotId': leg.to.slotId.value,
          'activePlan': plan.name,
          'createdAt': createdAt,
        },
      );
    }
    final id = EntityId.generate();
    await _store.create(
      entity: EntityKinds.leg,
      id: id,
      tripId: tripId,
      fields: {
        'legSlotId': slotId.value,
        'plan': plan.name,
        'mode': null,
        'routeProfile': null,
        'route': null,
        'transitSolution': null,
        'durationMin': null,
        'distanceM': null,
        'manual': false,
        'manualFor': null,
        'departureTime': null,
        'fuelCostEstimate': null,
        'tollEstimate': null,
        'bookingId': null,
        'createdAt': createdAt,
      },
    );
    return id;
  }

  /// The saved links of day [dayId], by pair of positions. If two devices
  /// saved the same link offline, the first one created is used: the
  /// identifiers are UUID v7, which grow with time.
  // TODO(M6 F1.13): review this rule with the sync between devices.
  Future<Map<(EntityId, EntityId), StoredEntity>> _slotsByPair(
    EntityId dayId,
  ) async {
    final slots = await _store.list(EntityKinds.legSlot, parentId: dayId);
    final byPair = <(EntityId, EntityId), StoredEntity>{};
    for (final slot in slots..sort(_firstCreated)) {
      if ((slot.fields['fromSlotId'], slot.fields['toSlotId']) case (
        final String from,
        final String to,
      )) {
        byPair.putIfAbsent((EntityId(from), EntityId(to)), () => slot);
      }
    }
    return byPair;
  }

  /// The leg of the plan in use of [slot]; the first one created if two
  /// devices saved one each.
  Future<StoredEntity?> _activeLeg(StoredEntity slot) async {
    final active = _plan(slot.fields['activePlan']);
    final legs = await _store.list(EntityKinds.leg, parentId: slot.id);
    return (legs.where((leg) => _plan(leg.fields['plan']) == active).toList()
          ..sort(_firstCreated))
        .firstOrNull;
  }

  Future<DayLeg> _toDayLeg(
    DayStop from,
    DayStop to,
    StoredEntity? slot,
    RouteProfile tripProfile,
  ) async {
    final leg = slot == null ? null : await _activeLeg(slot);
    return leg == null
        ? DayLeg(from: from, to: to, tripProfile: tripProfile)
        : _dayLegOf(from, to, leg, tripProfile: tripProfile);
  }

  static DayLeg _dayLegOf(
    DayStop from,
    DayStop to,
    StoredEntity leg, {
    RouteProfile tripProfile = const RouteProfile(),
  }) {
    final fields = leg.fields;
    return DayLeg(
      from: from,
      to: to,
      legId: leg.id,
      chosenMode: LegMode.values.asNameMap()[fields['mode']],
      durationMin: switch (fields['durationMin']) {
        final int minutes => minutes,
        _ => null,
      },
      manual: fields['manual'] == true,
      manualFor: _endpointsFrom(fields['manualFor']),
      departureTime: switch (fields['departureTime']) {
        final String time => LocalTime.parse(time),
        _ => null,
      },
      route: _routeFrom(fields['route']),
      routeProfile: routeProfileFrom(fields['routeProfile']),
      tripProfile: tripProfile,
    );
  }

  /// The saved route; null if there is none or it cannot be read (from a
  /// newer version, or damaged): it is then calculated again.
  static Route? _routeFrom(Object? value) {
    if (value is! Map<Object?, Object?>) return null;
    try {
      return Route.fromJson(value.cast<String, Object?>());
    } on FormatException {
      return null;
    }
  }

  static int _firstCreated(StoredEntity a, StoredEntity b) =>
      a.id.value.compareTo(b.id.value);

  static LegEndpoints? _endpointsFrom(Object? value) {
    if (value is! Map<Object?, Object?>) return null;
    String? text(String key) => switch (value[key]) {
      final String text => text,
      _ => null,
    };
    final from = text('fromStopId');
    final to = text('toStopId');
    if (from == null || to == null) return null;
    return LegEndpoints(
      fromStopId: EntityId(from),
      toStopId: EntityId(to),
      fromPlace: text('fromPlace'),
      toPlace: text('toPlace'),
    );
  }

  static Map<String, Object?>? _endpointsJson(LegEndpoints? endpoints) =>
      endpoints == null
      ? null
      : {
          'fromStopId': endpoints.fromStopId.value,
          'toStopId': endpoints.toStopId.value,
          'fromPlace': endpoints.fromPlace,
          'toPlace': endpoints.toPlace,
        };

  static Plan _plan(Object? value) => Plan.values.asNameMap()[value] ?? Plan.a;
}
