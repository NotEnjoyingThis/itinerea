// SPDX-License-Identifier: GPL-3.0-or-later

import 'dart:async';
import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/database/data_database.dart';
import '../../core/database/database_providers.dart';
import '../../core/database/entity_store.dart';
import '../../core/models/entity_kinds.dart';
import '../../core/models/ids.dart';
import '../../core/models/json_object.dart';
import '../../core/models/place.dart';
import '../../core/models/route.dart';
import '../../core/models/stop.dart';
import '../../core/widgets/messages.dart';
import '../../l10n/generated/app_localizations.dart';
import '../day/leg_repository.dart';
import '../trips/trip_plan.dart';
import '../trips/trip_providers.dart';
import '../trips/trip_repository.dart';
import 'route_edit.dart';

/// The changes to the route of a plan of a leg (S07) that the user has not
/// saved yet, and what the leg was like when they were made (F1.5).
class RouteDraft {
  /// Creates the draft [id] of the changes that lead to [step], made to [leg]
  /// travelled by [mode]; `hadRoute` if its route was good when S07 opened.
  RouteDraft({
    required this.id,
    required this.tripId,
    required this.dayId,
    required DayLeg leg,
    required LegMode mode,
    required this._hadRoute,
    required this.step,
  }) : legId = leg.legId,
       _leg = _stateOf(dayId, leg, mode),
       _savedRoute = _markOf(leg.route);

  /// Reads the draft [id] from its JSON object.
  ///
  /// Throws a [FormatException] if a value is missing or not known.
  factory RouteDraft.fromJson(EntityId id, Map<String, Object?> json) {
    final object = JsonObject(json);
    final legId = object.readOptional<String>('legId');
    final profile = object.readOptional<Map<String, Object?>>('profile');
    final route = object.readOptional<Map<String, Object?>>('route');
    return RouteDraft._(
      id: id,
      tripId: EntityId(object.read<String>('tripId')),
      dayId: EntityId(object.read<String>('dayId')),
      legId: legId == null ? null : EntityId(legId),
      leg: object.read<Map<String, Object?>>('leg'),
      savedRoute: object.readOptional<String>('savedRoute'),
      hadRoute: object.read<bool>('hadRoute'),
      step: RouteStep(
        waypoints: [
          for (final point in object.objects('waypoints'))
            Coordinates.fromJson(point.json),
        ],
        profile: profile == null ? null : RouteProfile.fromJson(profile),
        route: route == null ? null : Route.fromJson(route),
      ),
    );
  }

  const RouteDraft._({
    required this.id,
    required this.tripId,
    required this.dayId,
    required this.legId,
    required this._leg,
    required this._savedRoute,
    required this._hadRoute,
    required this.step,
  });

  /// Its identifier on this device.
  final EntityId id;

  /// Trip of the leg.
  final EntityId tripId;

  /// Day of the leg.
  final EntityId dayId;

  /// The plan of the leg; null if nothing was saved of the leg yet.
  final EntityId? legId;

  /// Where the changes led.
  final RouteStep step;

  final Map<String, Object?> _leg;
  final String? _savedRoute;
  final bool _hadRoute;

  /// What the changes were made for, apart from the saved route.
  static Map<String, Object?> _stateOf(
    EntityId dayId,
    DayLeg leg,
    LegMode? mode,
  ) {
    final request = leg.routeRequest(mode);
    return {
      'dayId': dayId.value,
      'fromStopId': leg.from.stopId.value,
      'toStopId': leg.to.stopId.value,
      'fromPlace': request?.fromPlace,
      'toPlace': request?.toPlace,
      'mode': request?.mode.name,
      ...?request?.profile.toJson(),
    };
  }

  /// Tells a saved route from another.
  static String? _markOf(Route? route) => route == null
      ? null
      : jsonEncode([
          route.computedAt.toIso8601String(),
          route.editedByUser,
          for (final point in route.waypoints) [point.lat, point.lon],
        ]);

  /// True if [leg], of day [dayId] and travelled by [mode], is as it was when
  /// the changes were made. If it had no good route then, the one the app
  /// proposes may have come since; one of the user may not.
  bool fits(EntityId dayId, DayLeg leg, LegMode? mode) {
    final now = _stateOf(dayId, leg, mode);
    final route = leg.route;
    final proposed =
        route != null && !route.editedByUser && route.waypoints.isEmpty;
    return _leg.entries.every((one) => now[one.key] == one.value) &&
        (_markOf(route) == _savedRoute || !_hadRoute && proposed);
  }

  /// The draft as a JSON object.
  Map<String, Object?> toJson() => {
    'tripId': tripId.value,
    'dayId': dayId.value,
    'legId': legId?.value,
    'leg': _leg,
    'savedRoute': _savedRoute,
    'hadRoute': _hadRoute,
    'waypoints': [for (final point in step.waypoints) point.toJson()],
    'profile': step.profile?.toJson(),
    'route': step.route?.toJson(),
  };
}

/// The drafts of routes on this device.
///
/// They are values the database keeps about this device, as the navigation
/// app chosen (F1.12): never an operation to sync, nor a part of a backup
/// (PRD 8.2). The trip changes only with "Save".
class RouteDrafts {
  /// Creates the drafts kept in [_database], for the legs of [_store].
  RouteDrafts(this._database, this._store);

  static const String _prefix = 'routeDraft.';

  final DataDatabase _database;
  final EntityStore _store;
  bool _started = false;

  /// Every draft that can be read, the last one written first.
  Future<List<RouteDraft>> all() async {
    final rows =
        await (_database.select(_database.metaRows)
              ..where((row) => row.name.like('$_prefix%'))
              ..orderBy([(row) => OrderingTerm.desc(row.rowId)]))
            .get();
    return [for (final row in rows) ?_read(row)];
  }

  static RouteDraft? _read(MetaRow row) {
    try {
      final json = jsonDecode(row.value);
      if (json is! Map<String, Object?>) return null;
      final id = EntityId(row.name.substring(_prefix.length));
      return RouteDraft.fromJson(id, json);
    } on FormatException {
      // From a newer version, or damaged.
      return null;
    }
  }

  /// The draft for the plan [leg], of day [dayId] and travelled by [mode];
  /// null if there is none, or if the leg changed since.
  Future<RouteDraft?> of(EntityId dayId, DayLeg leg, LegMode mode) async {
    for (final draft in await all()) {
      if (await isOf(draft, dayId, leg, mode)) return draft;
    }
    return null;
  }

  /// True if [draft] is for the plan [leg], of day [dayId] and travelled by
  /// [mode], and still fits it.
  Future<bool> isOf(
    RouteDraft draft,
    EntityId dayId,
    DayLeg leg,
    LegMode? mode,
  ) async =>
      draft.fits(dayId, leg, mode) &&
      (draft.legId == leg.legId ||
          draft.legId == null && await _isFirst(leg.legId!));

  /// True if [legId] was the first plan saved of its leg, also of those then
  /// deleted: the one a leg never saved had been.
  Future<bool> _isFirst(EntityId legId) async {
    DateTime created(StoredEntity leg) =>
        DateTime.parse(leg.fields['createdAt']! as String);
    final leg = (await _store.read(legId))!;
    final plans = await _store.list(
      EntityKinds.leg,
      parentId: leg.parentId,
      includeDeleted: true,
    );
    return !plans.any((other) => created(other).isBefore(created(leg)));
  }

  /// Writes [draft], in place of the one before.
  Future<void> write(RouteDraft draft) => _database
      .into(_database.metaRows)
      .insert(
        MetaRowsCompanion.insert(
          name: '$_prefix${draft.id.value}',
          value: jsonEncode(draft.toJson()),
        ),
        // A new row, unlike with an update: the last one written ([all]).
        mode: InsertMode.insertOrReplace,
      );

  /// Removes the draft [id], if there is one.
  Future<void> remove(EntityId id) => (_database.delete(
    _database.metaRows,
  )..where((row) => row.name.equals('$_prefix${id.value}'))).go();

  /// Makes [save], which says if it saved the changes of the draft [id], and
  /// removes the draft with it: both, or neither.
  Future<bool> saving(EntityId id, Future<bool> Function() save) =>
      _store.atomically(() async {
        final saved = await save();
        if (saved) await remove(id);
        return saved;
      });

  /// Removes [drafts], which no longer fit, only the first time the app looks
  /// at them: until it closes, "Restore" can bring back what they are for.
  Future<void> removeAtStart(Iterable<RouteDraft> drafts) async {
    if (_started) return;
    _started = true;
    for (final draft in drafts) {
      await remove(draft.id);
    }
  }
}

/// The drafts of routes on this device.
final routeDraftsProvider = FutureProvider<RouteDrafts>(
  (ref) async => RouteDrafts(
    await ref.watch(dataDatabaseProvider.future),
    await ref.watch(entityStoreProvider.future),
  ),
);

/// What S07 opens with to resume changes not saved.
typedef RouteToResume = ({
  EntityId draftId,
  EntityId tripId,
  EntityId dayId,
  DayLeg leg,
  SegmentInfo segment,
  int number,
});

/// The last changes not saved that still fit a plan in use, for the home; null
/// if there are none. It follows the trips.
final routeToResumeProvider = FutureProvider<RouteToResume?>((ref) async {
  final drafts = await ref.watch(routeDraftsProvider.future);
  RouteToResume? last;
  final outdated = <RouteDraft>[];
  for (final draft in await drafts.all()) {
    final RouteDraft(:tripId, :dayId) = draft;
    var fits = false;
    final trip = await ref.watch(tripProvider(tripId).future);
    final days = trip == null
        ? const <DaySummary>[]
        : await ref.watch(tripDaysProvider(tripId).future);
    for (final day in days.where((day) => day.id == dayId)) {
      final segment = Segments.ofDay(
        await ref.watch(tripSegmentsProvider(tripId).future),
        day.index,
      );
      final legs = await ref.watch(dayLegsProvider(dayId).future);
      for (final (index, leg) in legs.indexed) {
        for (final plan in [leg, ...leg.alternatives]) {
          if (!await drafts.isOf(draft, dayId, plan, plan.modeIn(segment))) {
            continue;
          }
          fits = true;
          if (!identical(plan, leg)) continue;
          last ??= (
            draftId: draft.id,
            tripId: tripId,
            dayId: dayId,
            leg: leg,
            segment: segment,
            number: index + 1,
          );
        }
      }
    }
    if (!fits) outdated.add(draft);
  }
  await drafts.removeAtStart(outdated);
  return last;
});

/// Writes the draft of an open S07, one change at a time and only the last of
/// those that wait. The window that closes waits for it, as for the texts
/// ([Messages.open]).
class RouteDraftQueue implements OpenField {
  /// Creates the queue that writes to [_drafts].
  RouteDraftQueue(this._drafts);

  final Future<RouteDrafts> _drafts;
  Future<void> Function(RouteDrafts drafts)? _next;
  Future<bool> _last = Future.value(true);
  bool _closed = false;

  @override
  Object? get of => null;

  /// Makes [change], after the one under way. What cannot be written is tried
  /// again with the next change, or when the app is left.
  void add(Future<void> Function(RouteDrafts drafts) change) {
    if (_closed) return;
    _next = change;
    unawaited(save());
  }

  @override
  Future<bool> save({bool writing = false}) =>
      _last = _last.then((_) => _write());

  Future<bool> _write() async {
    final change = _next;
    if (change == null) return true;
    _next = null;
    try {
      await change(await _drafts);
      return true;
    } on Object catch (error, stack) {
      reportMistake(error, stack);
      _next ??= change;
      return false;
    }
  }

  /// Ends what is being written, and takes nothing more until [reopen].
  Future<void> close() async {
    _closed = true;
    await _last;
    _next = null;
  }

  /// Takes changes again.
  void reopen() => _closed = false;

  // What is on the disk stays: the changes made before those not written.
  @override
  void giveUp() {}

  @override
  String unsavedText(AppLocalizations l10n) => l10n.editRouteLeaveBody;
}
