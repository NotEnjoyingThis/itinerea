// SPDX-License-Identifier: GPL-3.0-or-later

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models/ids.dart';
import '../../core/models/stop.dart';
import '../../core/net/http_transport.dart';
import '../../core/providers/providers.dart';
import '../../core/providers/service_providers.dart';
import '../day/leg_repository.dart';
import '../trips/trip_plan.dart';
import '../trips/trip_providers.dart';

/// Where the route of a leg stands while its day is open (F1.5).
enum LegRouteStatus {
  /// Being calculated, or next in line.
  calculating,

  /// Longer than the service calculates: a stop in between is needed.
  tooLong,

  /// The stops are in places without a link for the means, such as an
  /// island.
  unconnected,

  /// No road for the means near one of the stops.
  noRoadNearby,

  /// No route for the means between the stops.
  noRoute,

  /// The service failed: a duration by hand, or "Retry".
  failed;

  /// The status of a leg whose route could not be calculated, for [kind].
  static LegRouteStatus of(RouteFailureKind kind) => switch (kind) {
    RouteFailureKind.tooLong => tooLong,
    RouteFailureKind.unconnected => unconnected,
    RouteFailureKind.noRoadNearby => noRoadNearby,
    RouteFailureKind.noRoute => noRoute,
  };
}

/// What the open day knows about the routes of its legs.
@immutable
class DayRoutesState {
  /// Creates the state.
  const DayRoutesState({this.statuses = const {}, this.stoppedBy});

  /// The legs being calculated, or that could not be, by request. A leg
  /// without one has its route, or waits for its turn or for "Retry".
  final Map<RouteRequest, LegRouteStatus> statuses;

  /// Why the calculation stopped: no connection or a busy service. It waits
  /// for "Retry", or for the app to come back to the foreground.
  final ServiceFailureKind? stoppedBy;
}

/// A day of a trip.
typedef OpenDay = ({EntityId tripId, EntityId dayId});

/// A leg in one of its plans (F1.6), which is the saved leg `legId`: the
/// letter of a plan that is gone can go to another one.
typedef _AskedLeg = ({EntityId from, EntityId to, EntityId? legId});

/// The routes of the legs of a day while it is open (F1.5): whoever shows
/// the day watches it, and the calculation stops when nobody does.
final dayRoutesProvider = NotifierProvider.autoDispose
    .family<DayRoutes, DayRoutesState, OpenDay>(DayRoutes.new);

/// Calculates by itself the routes of the open day (decision of
/// 05/12/2026): the legs on foot, by car, by motorbike and by bicycle
/// between stops with coordinates, without a route that fits or one edited
/// by hand. One request at a time; a request that fails is not tried again
/// while the day stays open. No connection or a busy service stop it until
/// "Retry"; an error of the service stays on its leg. In the background no
/// request starts (the one under way ends and is saved); back in the
/// foreground it starts again as when the day is opened.
class DayRoutes extends Notifier<DayRoutesState> {
  /// Creates the calculation of [day].
  DayRoutes(this.day);

  /// The day whose routes are calculated.
  final OpenDay day;

  /// Requests tried since the day was opened and not answered with a route
  /// now saved.
  final Set<RouteRequest> _tried = {};

  /// Requests stopped by the connection or a busy service, for "Retry".
  final Set<RouteRequest> _stopped = {};

  /// The legs whose route the user asked for: they go first, with a route
  /// that fits or one edited by hand too. They wait here until they have an
  /// answer, whatever changes in them meanwhile, or until the user saves or
  /// keeps a route ([leaveToUser]).
  final Set<_AskedLeg> _asked = {};

  bool _running = false;
  bool _hidden = false;
  bool _closed = false;

  @override
  DayRoutesState build() {
    _closed = false;
    void wake(Object? _, Object? _) => scheduleMicrotask(_wake);
    ref
      ..listen(dayLegsProvider(day.dayId), wake)
      ..listen(tripDaysProvider(day.tripId), wake)
      ..listen(tripSegmentsProvider(day.tripId), wake);
    final lifecycle = AppLifecycleListener(onHide: _hide, onShow: _show);
    ref.onDispose(() {
      _closed = true;
      lifecycle.dispose();
    });
    scheduleMicrotask(_wake);
    return const DayRoutesState();
  }

  /// Tries again the routes stopped by the connection or a busy service
  /// ("Retry" of the day).
  void retry() {
    _tried.removeAll(_stopped);
    _stopped.clear();
    if (state.stoppedBy != null) {
      state = DayRoutesState(statuses: state.statuses);
    }
    _wake();
  }

  /// Calculates at once the route of [leg] travelled by [mode]: again after
  /// an error ("Retry"), or in place of a route too old or edited by hand
  /// ("Recalculate").
  void recalculate(DayLeg leg, LegMode? mode) {
    final request = leg.routeRequest(mode);
    if (request == null) return;
    _tried.remove(request);
    _asked.add(_keyOf(leg));
    state = DayRoutesState(
      statuses: {...state.statuses}..remove(request),
      stoppedBy: state.stoppedBy,
    );
    retry();
  }

  /// Why the route of [leg] travelled by [mode] is not being calculated: the
  /// reason the calculation stopped for; null for a leg that does not wait.
  ///
  /// It only reads: [_wanted] would forget a "Recalculate" that was stopped.
  ServiceFailureKind? waitsFor(DayLeg leg, LegMode? mode) =>
      leg.routeRequest(mode) != null && _needsRoute(leg, mode)
      ? state.stoppedBy
      : null;

  /// True if the user asked for the route of [leg], or it has neither one
  /// that fits [mode] nor one edited by hand.
  bool _needsRoute(DayLeg leg, LegMode? mode) =>
      _asked.contains(_keyOf(leg)) ||
      !(leg.route?.editedByUser ?? false) &&
          leg.routeFit(mode) != RouteFit.fits;

  static _AskedLeg _keyOf(DayLeg leg) =>
      (from: leg.from.slotId, to: leg.to.slotId, legId: leg.legId);

  /// Leaves the route of [leg] to the user, who is saving one (S07) or keeps
  /// the one edited by hand with another plan of a stop (F1.6): an earlier
  /// failure no longer counts, and "Recalculate" does not replace it,
  /// neither with an answer still to come nor by asking again. The other
  /// plans of the leg keep theirs.
  ///
  /// Returns what takes it back, if that could not be saved.
  void Function() leaveToUser(DayLeg leg) {
    bool ofLeg(RouteRequest request) =>
        request.fromSlotId == leg.from.slotId &&
        request.toSlotId == leg.to.slotId;
    for (final requests in [_tried, _stopped]) {
      requests.removeWhere(ofLeg);
    }
    final key = _keyOf(leg);
    final asked = _asked.remove(key);
    state = DayRoutesState(
      statuses: {...state.statuses}..removeWhere((one, _) => ofLeg(one)),
      stoppedBy: state.stoppedBy,
    );
    return () {
      if (asked) _asked.add(key);
    };
  }

  void _hide() => _hidden = true;

  void _show() {
    _hidden = false;
    retry();
  }

  void _wake() => unawaited(_pump());

  Future<void> _pump() async {
    if (_running) return;
    _running = true;
    try {
      while (!_hidden && !_closed && state.stoppedBy == null) {
        final waiting = _waiting();
        // The day is being read: it wakes the calculation once read.
        if (waiting == null) return;
        _mark(waiting);
        if (waiting.isEmpty) return;
        await _calculate(waiting.first);
      }
      // Stopped: the legs not tried wait for their turn.
      if (!_closed) _mark(const []);
    } finally {
      _running = false;
    }
  }

  /// The legs whose route is to be calculated, those asked by the user
  /// first, then in the order of the day; null while the day is read.
  List<(DayLeg, RouteRequest)>? _waiting() {
    final legs = ref.read(dayLegsProvider(day.dayId));
    final segments = ref.read(tripSegmentsProvider(day.tripId)).value;
    final days = ref.read(tripDaysProvider(day.tripId)).value;
    final index = days?.where((one) => one.id == day.dayId).firstOrNull?.index;
    if (legs.isLoading || !legs.hasValue || segments == null) return null;
    if (segments.isEmpty || index == null) return null;
    final segment = Segments.ofDay(segments, index);
    final wanted = [
      for (final leg in legs.requireValue)
        if (_wanted(leg, leg.modeIn(segment)) case final request?)
          (leg, request),
    ];
    bool asked((DayLeg, RouteRequest) one) => _asked.contains(_keyOf(one.$1));
    return [...wanted.where(asked), ...wanted.where((one) => !asked(one))];
  }

  /// The route to calculate for [leg], if any. Called with no request under
  /// way and none stopped: one tried has failed.
  RouteRequest? _wanted(DayLeg leg, LegMode? mode) {
    final request = leg.routeRequest(mode);
    if (request == null) return null;
    if (_tried.contains(request)) {
      // An error shown on the leg answers the user too. Decided here, with
      // the leg of now: one that changed meanwhile asks for another route.
      _asked.remove(_keyOf(leg));
      return null;
    }
    return _needsRoute(leg, mode) ? request : null;
  }

  /// Shows [waiting] as being calculated, and nothing else.
  void _mark(List<(DayLeg, RouteRequest)> waiting) {
    final statuses = {
      for (final MapEntry(:key, :value) in state.statuses.entries)
        if (value != LegRouteStatus.calculating) key: value,
      for (final (_, request) in waiting) request: LegRouteStatus.calculating,
    };
    if (!mapEquals(statuses, state.statuses)) {
      state = DayRoutesState(statuses: statuses, stoppedBy: state.stoppedBy);
    }
  }

  Future<void> _calculate((DayLeg, RouteRequest) next) async {
    final (leg, request) = next;
    _tried.add(request);
    final key = _keyOf(leg);
    final routing = ref.read(routingProvider);
    final LegRouteStatus failure;
    try {
      final calculation = await routing.route(
        from: request.from,
        to: request.to,
        mode: request.mode,
        profile: request.profile,
      );
      if (_closed) return;
      final repository = await ref.read(legRepositoryProvider.future);
      final saved = await repository.saveRoute(
        tripId: day.tripId,
        dayId: day.dayId,
        leg: leg,
        route: leg.routeOf(
          calculation,
          mode: request.mode,
          provider: routing.id,
          now: DateTime.now(),
          profile: request.profile,
        ),
        // Not one the user saved or kept meanwhile ([leaveToUser]).
        replaceEdited: _asked.contains(key),
      );
      if (_closed) return;
      if (saved) _asked.remove(key);
      // Saved, the route fits until the leg changes: if it comes back to
      // this request (an old means, old preferences), it is calculated
      // again. Refused because the leg changed meanwhile: a try with the
      // leg of now. The memory of the service answers both, mostly.
      _tried.remove(request);
      // Its status goes when the day is read again.
      ref.invalidate(dayLegsProvider(day.dayId));
      return;
    } on RouteFailure catch (error) {
      failure = LegRouteStatus.of(error.kind);
    } on ServiceFailure catch (error) {
      if (error.kind == ServiceFailureKind.badResponse) {
        failure = LegRouteStatus.failed;
      } else {
        if (_closed) return;
        _stopped.add(request);
        state = DayRoutesState(statuses: state.statuses, stoppedBy: error.kind);
        return;
      }
    } on Exception {
      // The route could not be saved: as a failed service, "Retry".
      failure = LegRouteStatus.failed;
    }
    if (_closed || !_tried.contains(request)) return;
    state = DayRoutesState(
      statuses: {...state.statuses, request: failure},
      stoppedBy: state.stoppedBy,
    );
  }
}
