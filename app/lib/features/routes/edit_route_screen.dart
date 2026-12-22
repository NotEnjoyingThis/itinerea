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
import '../../l10n/generated/app_localizations.dart';
import '../day/leg_repository.dart';
import '../day/leg_row.dart';
import '../day/schedule_text.dart';
import '../day/stop_detail_panel.dart' show formatDuration;
import '../map/trip_map.dart';
import '../trips/trip_providers.dart';
import 'day_routes.dart';
import 'route_edit.dart';
import 'route_preferences.dart';

/// Opens the screen where the route of [leg], travelled by [mode], is edited
/// (S07). Both its stops have a position; the first one is number [number]
/// of its day.
Future<void> openEditRoute(
  BuildContext context, {
  required EntityId tripId,
  required EntityId dayId,
  required DayLeg leg,
  required LegMode mode,
  required int number,
}) => Navigator.of(context).push(
  MaterialPageRoute<void>(
    builder: (_) => EditRouteScreen(
      tripId: tripId,
      dayId: dayId,
      leg: leg,
      mode: mode,
      number: number,
    ),
  ),
);

/// The editing of the route of a leg (S07, F1.5): the user drags it on the
/// map, or makes it pass through a point, and chooses its preferences. Every
/// change is calculated once it is made, and can be undone; nothing is saved
/// until "Save".
class EditRouteScreen extends ConsumerStatefulWidget {
  /// Creates the screen; see [openEditRoute].
  const EditRouteScreen({
    required this.tripId,
    required this.dayId,
    required this.leg,
    required this.mode,
    required this.number,
    super.key,
  });

  /// Trip of the leg.
  final EntityId tripId;

  /// Day of the leg.
  final EntityId dayId;

  /// The leg, as it was when the screen opened.
  final DayLeg leg;

  /// The means of the leg.
  final LegMode mode;

  /// Number of the first stop of the leg in its day, from 1.
  final int number;

  @override
  ConsumerState<EditRouteScreen> createState() => _EditRouteScreenState();
}

class _EditRouteScreenState extends ConsumerState<EditRouteScreen> {
  /// Width of the panel beside the map, on wide screens.
  static const double _panelWidth = 360;

  // One map for every layout: it is not created again when the window
  // changes size.
  final _map = GlobalKey<State<EditRouteMap>>();
  late RouteEdit _edit = RouteEdit.from(_opening());
  // Why the current step has no route; null while it is calculated.
  Exception? _problem;
  // True while a request is under way, for this step or for an earlier one.
  bool _asking = false;
  // Where the map offers "Go through here".
  Coordinates? _tapped;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    unawaited(_calculate());
  }

  /// The route as saved. The waypoints of the user stay also when the stops
  /// or the means are others; the way stays only while it fits.
  RouteStep _opening() {
    final leg = widget.leg;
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
    });
    unawaited(_calculate());
  }

  void _close() => unawaited(Navigator.of(context).maybePop());

  /// Esc: first "Go through here", then the screen.
  void _escape() => _tapped == null ? _close() : setState(() => _tapped = null);

  Future<void> _askToLeave() async {
    // The screen closes by itself once saved.
    if (_saving) return;
    final l10n = AppLocalizations.of(context);
    final navigator = Navigator.of(context);
    final leave = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text(l10n.editRouteLeaveTitle),
        content: Text(l10n.editRouteLeaveBody),
        actions: [
          TextButton(
            key: const Key('editRouteLeave'),
            onPressed: () => Navigator.of(dialog).pop(true),
            child: Text(l10n.editRouteLeave),
          ),
          FilledButton(
            key: const Key('editRouteStay'),
            onPressed: () => Navigator.of(dialog).pop(false),
            child: Text(l10n.editRouteStay),
          ),
        ],
      ),
    );
    if ((leave ?? false) && mounted) navigator.pop();
  }

  Future<void> _save() async {
    final l10n = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    final container = ProviderScope.containerOf(context, listen: false);
    final step = _edit.current;
    setState(() => _saving = true);
    container
        .read(
          dayRoutesProvider((tripId: widget.tripId, dayId: widget.dayId))
              .notifier,
        )
        .leaveToUser(widget.leg);
    String? problem;
    try {
      final legs = await container.read(legRepositoryProvider.future);
      final saved = await legs.saveEditedRoute(
        tripId: widget.tripId,
        dayId: widget.dayId,
        leg: widget.leg,
        route: step.route!,
        profile: step.profile,
      );
      if (!saved) problem = l10n.editRouteLegChanged;
    } on Exception {
      problem = l10n.changeError;
    }
    container.invalidate(dayLegsProvider(widget.dayId));
    if (!mounted) return;
    if (problem == null) return navigator.pop();
    setState(() => _saving = false);
    messenger.showSnackBar(SnackBar(content: Text(problem)));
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

  Widget _panel(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final quiet = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final leg = widget.leg;
    final mode = widget.mode;
    final step = _edit.current;
    final route = step.route;
    final canSave = route != null && !identical(route, leg.route) && !_saving;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: SingleChildScrollView(
            key: const Key('editRoutePanel'),
            padding: const EdgeInsets.fromLTRB(16, 8, 8, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Semantics(
                        header: true,
                        child: Text(
                          l10n.legPanelTitle(leg.from.name, leg.to.name),
                          style: theme.textTheme.titleMedium,
                        ),
                      ),
                    ),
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
                  child: _result(context),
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
                  Text(
                    l10n.legRouteSource(
                      l10n.routingServiceName,
                      routeDate(context, route),
                    ),
                    style: quiet,
                  ),
                  Text(l10n.osmAttribution, style: quiet),
                ],
              ],
            ),
          ),
        ),
        const Divider(height: 1),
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
                label: Text(l10n.editRouteUndo),
              ),
              FilledButton(
                key: const Key('editRouteSave'),
                onPressed: canSave ? _save : null,
                child: Text(l10n.actionSave),
              ),
            ],
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final step = _edit.current;
    final map = EditRouteMap(
      key: _map,
      leg: widget.leg,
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
    final panel = _panel(context);
    // As tall as its text needs, and never more than the map.
    final panelHeight = min(
      MediaQuery.sizeOf(context).height * 0.45,
      MediaQuery.textScalerOf(context).scale(16) / 16 * 320,
    );
    return PopScope<void>(
      canPop: !_edit.changed && !_saving,
      onPopInvokedWithResult: (popped, _) {
        if (!popped) unawaited(_askToLeave());
      },
      child: CallbackShortcuts(
        bindings: {const SingleActivator(LogicalKeyboardKey.escape): _escape},
        // Esc works also when nothing has the focus.
        child: FocusScope(
          autofocus: true,
          child: Scaffold(
            body: SafeArea(
              child: WindowSize.of(context) == WindowSize.compact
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
    );
  }
}
