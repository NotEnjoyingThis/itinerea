// SPDX-License-Identifier: GPL-3.0-or-later

import 'dart:async';
import 'dart:math' show min;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart' hide Route;

import '../../core/models/ids.dart';
import '../../core/models/place.dart';
import '../../core/models/stop.dart';
import '../../core/net/http_transport.dart';
import '../../core/providers/providers.dart';
import '../../core/providers/service_providers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/window_size.dart';
import '../../core/widgets/messages.dart';
import '../../l10n/generated/app_localizations.dart';
import '../day/leg_repository.dart';
import '../day/leg_row.dart';
import '../day/schedule_text.dart';
import '../day/stop_detail_panel.dart' show formatDuration;
import '../map/trip_map.dart';
import '../trips/trip_plan.dart';
import '../trips/trip_providers.dart';
import 'day_routes.dart';
import 'route_draft.dart';
import 'route_edit.dart';
import 'route_preferences.dart';

/// Opens the screen where the route of [leg], of a day of [segment], is edited
/// (S07), and says the letter of the plan it was saved as, if it was (F1.6).
/// Its means has routes and both its stops have a position; the first one is
/// number [number] of its day.
Future<void> openEditRoute(
  BuildContext context, {
  required EntityId tripId,
  required EntityId dayId,
  required DayLeg leg,
  required SegmentInfo segment,
  required int number,
}) async {
  final l10n = AppLocalizations.of(context);
  final container = ProviderScope.containerOf(context, listen: false);
  final plan = await Navigator.of(context).push(
    MaterialPageRoute<Plan>(
      builder: (_) => EditRouteScreen(
        tripId: tripId,
        dayId: dayId,
        leg: leg,
        segment: segment,
        number: number,
      ),
    ),
  );
  container.invalidate(routeToResumeProvider);
  if (plan == null) return;
  container.read(messagesProvider).say(l10n.editRouteSavedAsPlan(plan.letter));
}

/// The editing of the route of a leg (S07, F1.5): the user drags it on the
/// map, or makes it pass through a point, and chooses its preferences. Every
/// change is calculated once it is made, and can be undone; the trip does not
/// change until "Save", or "Save as alternative" for a new plan of the leg
/// (F1.6). Until then the changes are kept as a draft: if the app closes, they
/// are there again the next time ([RouteDraft]).
class EditRouteScreen extends ConsumerStatefulWidget {
  /// Creates the screen; see [openEditRoute].
  const EditRouteScreen({
    required this.tripId,
    required this.dayId,
    required this.leg,
    required this.segment,
    required this.number,
    super.key,
  });

  /// Trip of the leg.
  final EntityId tripId;

  /// Day of the leg.
  final EntityId dayId;

  /// The leg, as it was when the screen opened.
  final DayLeg leg;

  /// Segment of the day of the leg.
  final SegmentInfo segment;

  /// Number of the first stop of the leg in its day, from 1.
  final int number;

  /// The means of the leg.
  LegMode get mode => leg.modeIn(segment)!;

  @override
  ConsumerState<EditRouteScreen> createState() => _EditRouteScreenState();
}

class _EditRouteScreenState extends ConsumerState<EditRouteScreen> {
  /// Width of the panel beside the map, on wide screens.
  static const double _panelWidth = 360;

  // One map for every layout: it is not created again when the window
  // changes size.
  final _map = GlobalKey<State<EditRouteMap>>();
  // The leg as saved: its route can change while the screen is open.
  late DayLeg _saved = widget.leg;
  late RouteStep _opening = _savedStep();
  late RouteEdit _edit = RouteEdit.from(_opening);
  late final Messages _messages;
  late final ProviderContainer _container;
  late final RouteDraftQueue _drafts;
  EntityId _draftId = EntityId.generate();
  // False until the changes of another time are read.
  bool _ready = false;
  // Why the current step has no route; null while it is calculated.
  Exception? _problem;
  // True while a request is under way, for this step or for an earlier one.
  bool _asking = false;
  // Where the map offers "Go through here".
  Coordinates? _tapped;
  // While it saves the changes, or drops them, and closes.
  bool _saving = false;
  // Says that the route was not saved, until it is or something changes.
  Widget? _notSaved;

  @override
  void initState() {
    super.initState();
    _container = ProviderScope.containerOf(context, listen: false);
    final drafts = ref.read(routeDraftsProvider.future);
    _drafts = RouteDraftQueue(drafts);
    _messages = ref.read(messagesProvider)..open(_drafts);
    unawaited(_resume(drafts));
    ref.listenManual(
      dayLegsProvider(widget.dayId),
      (_, legs) => _followSaved(legs.value),
    );
  }

  @override
  void dispose() {
    // The home looked for the draft as the screen closed ([openEditRoute]): one
    // that could not be removed may go only now.
    unawaited(
      _messages
          .closed(_drafts)
          .then((_) => _container.invalidate(routeToResumeProvider)),
    );
    super.dispose();
  }

  /// Takes up again the changes not saved another time, if there are any.
  Future<void> _resume(Future<RouteDrafts> drafts) async {
    final leg = widget.leg;
    try {
      final draft = await (await drafts).of(widget.dayId, leg, widget.mode);
      if (draft != null) {
        final RouteStep(:waypoints, :profile, :route) = draft.step;
        final used = (profile ?? leg.tripProfile).appliedTo(widget.mode);
        // The preferences of the trip may be others by now.
        final fits =
            route != null &&
            route.profileUsed == used &&
            route.points.length >= 2;
        _draftId = draft.id;
        _edit = _edit.resume(
          RouteStep(
            waypoints: waypoints,
            profile: profile,
            route: fits ? route : null,
          ),
        );
      }
    } on Object catch (error, stack) {
      reportMistake(error, stack);
    }
    if (!mounted) return;
    setState(() => _ready = true);
    unawaited(_calculate());
  }

  /// Keeps the changes on the disk until they are saved or dropped; none, if
  /// they lead back to the start.
  void _keepDraft() {
    if (!_edit.differs) return _drafts.remove(_draftId);
    _drafts.write(
      RouteDraft(
        id: _draftId,
        tripId: widget.tripId,
        dayId: widget.dayId,
        leg: widget.leg,
        mode: widget.mode,
        savedRoute: _saved.route,
        hadRoute: _opening.route != null,
        step: _edit.current,
      ),
    );
  }

  /// The answer to a "Recalculate" asked before the screen opened may come
  /// now: the changes the user is making are to that route from now on.
  void _followSaved(List<DayLeg>? legs) {
    for (final leg in legs ?? const <DayLeg>[]) {
      for (final plan in [leg, ...leg.alternatives]) {
        if (plan.legId == null || plan.legId != _saved.legId) continue;
        if (plan.route?.computedAt == _saved.route?.computedAt) continue;
        setState(() {
          _saved = plan;
          _opening = _savedStep();
          _edit = _edit.startingFrom(_opening);
        });
        if (_edit.changed) _keepDraft();
      }
    }
  }

  /// The route as saved. The waypoints of the user stay also when the stops
  /// or the means are others; the way stays only while it fits.
  RouteStep _savedStep() {
    final leg = _saved;
    final route = leg.route;
    final fits =
        route != null &&
        leg.routeFit(widget.mode) == RouteFit.fits &&
        route.points.length >= 2;
    return RouteStep(
      waypoints: route != null && route.editedByUser
          ? route.waypoints
          : const [],
      profile: leg.routeProfile,
      route: fits ? route : null,
    );
  }

  /// Asks for the route of the current step, if it has none. One request at
  /// a time (PRD 5.4): of the changes made meanwhile only the last one is
  /// asked. A route that comes for an earlier step is kept with it, for
  /// "Undo the last change".
  Future<void> _calculate() async {
    if (_asking) return;
    _asking = true;
    final leg = widget.leg;
    final routing = ref.read(routingProvider);
    while (_edit.current.route == null && _problem == null) {
      final step = _edit.current;
      final profile = (step.profile ?? leg.tripProfile).appliedTo(widget.mode);
      try {
        final calculation = await routing.route(
          from: leg.from.place!.coordinates!,
          to: leg.to.place!.coordinates!,
          mode: widget.mode,
          profile: profile,
          waypoints: step.waypoints,
        );
        if (!mounted) return;
        final route = leg.routeOf(
          calculation,
          mode: widget.mode,
          provider: routing.id,
          now: DateTime.now(),
          profile: profile,
          waypoints: step.waypoints,
        );
        setState(() => _edit = _edit.withRoute(step, route));
        if (_edit.changed) _keepDraft();
      } on Exception catch (error) {
        if (!mounted) return;
        // About an earlier step it says nothing of this one.
        if (identical(step, _edit.current)) setState(() => _problem = error);
      }
    }
    _asking = false;
  }

  void _change(RouteEdit next) {
    setState(() {
      _edit = next;
      _problem = null;
      _tapped = null;
      _notSaved = null;
    });
    _keepDraft();
    unawaited(_calculate());
  }

  void _close() => unawaited(Navigator.of(context).maybePop());

  /// Esc: first "Go through here", then the screen.
  void _escape() => _tapped == null ? _close() : setState(() => _tapped = null);

  Future<void> _askToLeave() async {
    // The screen closes by itself once saved.
    if (_saving) return;
    final page = ModalRoute.of(context)!;
    final body = AppLocalizations.of(context).editRouteLeaveBody;
    if (!await _messages.askToLeave(context, body) || !mounted) return;
    setState(() => _saving = true);
    _drafts.remove(_draftId);
    await _drafts.close();
    closePage(page);
  }

  /// Saves the route in the plan of the leg, or in a new one that is not put
  /// in use ([asPlan], F1.6), in place of its draft, and closes the screen.
  Future<void> _save({bool asPlan = false}) async {
    final l10n = AppLocalizations.of(context);
    final page = ModalRoute.of(context)!;
    final container = ProviderScope.containerOf(context, listen: false);
    final step = _edit.current;
    setState(() => _saving = true);
    final routes = dayRoutesProvider((
      tripId: widget.tripId,
      dayId: widget.dayId,
    ));
    // Not from the home: reading it would start to calculate the day.
    final takeBack = !asPlan && container.read(routes.exists)
        ? container.read(routes.notifier).leaveToUser(widget.leg)
        : null;
    await _drafts.close();
    Plan? plan;
    String? problem;
    try {
      final legs = await container.read(legRepositoryProvider.future);
      final drafts = await container.read(routeDraftsProvider.future);
      final saved = await drafts.saving(_draftId, () async {
        if (!asPlan) {
          return legs.saveEditedRoute(
            tripId: widget.tripId,
            dayId: widget.dayId,
            leg: widget.leg,
            route: step.route!,
            profile: step.profile,
          );
        }
        plan = await legs.addPlan(
          tripId: widget.tripId,
          dayId: widget.dayId,
          leg: widget.leg,
          mode: widget.mode,
          route: step.route,
          profile: step.profile,
        );
        return plan != null;
      });
      if (!saved) problem = l10n.editRouteLegChanged;
    } on Object catch (error, stack) {
      reportMistake(error, stack);
      problem = l10n.changeError;
    }
    if (problem != null) takeBack?.call();
    container.invalidate(dayLegsProvider(widget.dayId));
    if (!mounted) return;
    if (problem == null) return closePage(page, plan);
    _drafts.reopen();
    _keepDraft();
    setState(() {
      _saving = false;
      _notSaved = SaveProblem(problem!);
    });
  }

  /// Why the route is missing. With waypoints it may be because of one of
  /// them, and the text says so.
  String _problemText(AppLocalizations l10n, Exception problem) {
    final mode = widget.mode;
    return switch (problem) {
      RouteFailure(:final kind) when _edit.current.waypoints.isEmpty =>
        legRouteProblem(l10n, LegRouteStatus.of(kind), mode)!,
      RouteFailure(:final kind) => switch (kind) {
        RouteFailureKind.tooLong => l10n.editRouteTooLong,
        RouteFailureKind.unconnected => l10n.editRouteUnconnected(mode.name),
        RouteFailureKind.noRoadNearby => l10n.editRouteNoRoadNearby(mode.name),
        RouteFailureKind.noRoute => l10n.editRouteNoRoute(mode.name),
      },
      ServiceFailure(kind: ServiceFailureKind.noConnection) =>
        l10n.editRouteNoConnection,
      ServiceFailure(kind: ServiceFailureKind.busy) => l10n.editRouteBusy,
      _ => l10n.editRouteFailed,
    };
  }

  /// The figures of the route, or why it is not there.
  Widget _result(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    if (_edit.current.route case final route?) {
      final minutes = formatDuration(l10n, route.durationMin);
      final length = formatDistance(l10n, route.distanceM);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            l10n.legRouteEstimate(minutes, length),
            key: const Key('editRouteEstimate'),
            semanticsLabel: l10n.legRouteEstimateSpoken(minutes, length),
            style: AppTheme.numbers(context),
          ),
          if (curvyExtraText(l10n, route) case final extra?) Text(extra),
          for (final warning in routeWarnings(l10n, route))
            WarningLine(warning),
        ],
      );
    }
    if (_problem case final problem?) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          WarningLine(_problemText(l10n, problem)),
          // The same points would give the same answer.
          if (problem is! RouteFailure)
            TextButton(
              key: const Key('editRouteRetry'),
              onPressed: () => _change(_edit),
              child: Text(l10n.retry),
            ),
        ],
      );
    }
    return Row(
      children: [
        const SizedBox.square(
          dimension: 16,
          child: CircularProgressIndicator(strokeWidth: 2),
        ),
        const SizedBox(width: 8),
        Flexible(child: Text(l10n.legRouteCalculating)),
      ],
    );
  }

  /// What the user reads and does beside the map. Its buttons stay in sight
  /// when [pinned]; otherwise they are at the end of the rest. What could not
  /// be saved is always in sight.
  Widget _panel(BuildContext context, {required bool pinned}) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final quiet = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final leg = widget.leg;
    final mode = widget.mode;
    final step = _edit.current;
    final route = step.route;
    final canSave =
        route != null && !identical(route, _saved.route) && !_saving;
    final plansFull = leg.alternatives.length + 1 >= Plan.values.length;
    final buttons = [
      const Divider(height: 1),
      if (pinned) ?_notSaved,
      Padding(
        padding: const EdgeInsets.fromLTRB(8, 8, 16, 8),
        child: Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          children: [
            TextButton.icon(
              key: const Key('editRouteUndo'),
              onPressed: _edit.changed ? () => _change(_edit.undo()) : null,
              icon: const Icon(Icons.undo_rounded),
              label: Text(
                !step.resumed
                    ? l10n.editRouteUndo
                    : _opening.route != null
                    ? l10n.editRouteBackToSaved
                    : l10n.editRouteUndoAll,
              ),
            ),
            TextButton(
              key: const Key('editRouteSaveAsPlan'),
              onPressed: canSave && !plansFull
                  ? () => _save(asPlan: true)
                  : null,
              child: Text(
                plansFull ? l10n.editRoutePlansFull : l10n.editRouteSaveAsPlan,
              ),
            ),
            FilledButton(
              key: const Key('editRouteSave'),
              onPressed: canSave ? _save : null,
              child: Text(l10n.actionSave),
            ),
          ],
        ),
      ),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!pinned) ?_notSaved,
        Expanded(
          child: SingleChildScrollView(
            key: const Key('editRoutePanel'),
            padding: const EdgeInsets.fromLTRB(16, 8, 8, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(child: LegTitle(leg)),
                    IconButton(
                      key: const Key('closeEditRoute'),
                      tooltip: l10n.actionClose,
                      onPressed: _close,
                      icon: const Icon(Icons.close_rounded),
                    ),
                  ],
                ),
                Row(
                  children: [
                    Icon(
                      legModeIcon(mode),
                      size: 20,
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                    const SizedBox(width: 8),
                    Flexible(child: Text(legModeName(l10n, mode))),
                  ],
                ),
                const SizedBox(height: 8),
                // Read out when it changes: the map says nothing.
                Semantics(
                  container: true,
                  liveRegion: true,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (step.resumed) ...[
                        Text(l10n.editRouteResumed),
                        const SizedBox(height: 8),
                      ],
                      _result(context),
                    ],
                  ),
                ),
                if (step.waypoints.isNotEmpty)
                  Wrap(
                    spacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        l10n.legRouteWaypoints(step.waypoints.length),
                        key: const Key('editRouteWaypoints'),
                      ),
                      TextButton(
                        key: const Key('editRouteReset'),
                        onPressed: () => _change(_edit.clear()),
                        child: Text(l10n.editRouteReset),
                      ),
                    ],
                  ),
                const SizedBox(height: 8),
                Text(l10n.editRouteHint, style: quiet),
                if (mode == LegMode.car || mode == LegMode.motorbike) ...[
                  const SizedBox(height: 16),
                  LegRoutePreferences(
                    own: step.profile,
                    trip: leg.tripProfile,
                    mode: mode,
                    onChange: (profile) => _change(_edit.withProfile(profile)),
                  ),
                ],
                if (route != null) ...[
                  const SizedBox(height: 16),
                  Text(routeSource(context, route), style: quiet),
                  Text(l10n.osmAttribution, style: quiet),
                ],
                if (!pinned) ...buttons,
              ],
            ),
          ),
        ),
        if (pinned) ...buttons,
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!_ready) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    final step = _edit.current;
    final map = EditRouteMap(
      key: _map,
      leg: widget.leg,
      segment: widget.segment,
      number: widget.number,
      step: step,
      canAdd: _edit.canAdd,
      calculating: step.route == null && _problem == null,
      tapped: _tapped,
      onTapped: (point) => setState(() => _tapped = point),
      onAdd: (index, point) => _change(_edit.add(index, point)),
      onMove: (index, point) => _change(_edit.move(index, point)),
      onRemove: (index) => _change(_edit.remove(index)),
    );
    final compact = WindowSize.of(context) == WindowSize.compact;
    final height = MediaQuery.sizeOf(context).height;
    final textScale = MediaQuery.textScalerOf(context).scale(16) / 16;
    // As tall as its text needs, and never more than the map.
    final panelHeight = min(height * 0.45, textScale * 368);
    final panel = _panel(
      context,
      // With large text on a small screen the buttons alone would fill it.
      pinned: (compact ? panelHeight : height) >= textScale * 240,
    );
    return BusyPage(
      busy: _saving,
      child: PopScope<void>(
        canPop: !_edit.changed,
        onPopInvokedWithResult: (popped, _) {
          if (!popped) unawaited(_askToLeave());
        },
        child: CallbackShortcuts(
          bindings: {const SingleActivator(LogicalKeyboardKey.escape): _escape},
          // Esc works also when nothing has the focus.
          child: FocusScope(
            autofocus: true,
            // The messages of the app wait: "Restore" would cover "Save", or
            // the credits of the map.
            child: ScaffoldMessenger(
              child: Scaffold(
                body: SafeArea(
                  child: compact
                      ? Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Expanded(child: map),
                            const Divider(height: 1),
                            SizedBox(height: panelHeight, child: panel),
                          ],
                        )
                      : Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            SizedBox(width: _panelWidth, child: panel),
                            const VerticalDivider(width: 1),
                            Expanded(child: map),
                          ],
                        ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
