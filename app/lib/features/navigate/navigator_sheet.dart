// SPDX-License-Identifier: GPL-3.0-or-later

import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/models/place.dart';
import '../../core/models/stop.dart';
import '../../core/net/open_link.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/messages.dart';
import '../../l10n/generated/app_localizations.dart';
import '../day/leg_row.dart' show legModeName;
import '../day/schedule_text.dart';
import '../day/stop_repository.dart';
import 'navigator_choice.dart';
import 'navigator_links.dart';

/// What the list of navigation apps opens.
sealed class NavigatorTarget {
  const NavigatorTarget();
}

/// A stop to navigate to, from where the user is.
class StopTarget extends NavigatorTarget {
  /// Creates the stop [name] at [at], reached by [mode].
  const StopTarget({required this.name, required this.at, required this.mode});

  /// Name of the stop, never passed on to the app.
  final String name;

  /// Where the stop is.
  final Coordinates at;

  /// How one gets there; null when it is not known.
  final LegMode? mode;

  /// Kind of the means, which the choice of the app is remembered for.
  TravelKind get kind => TravelKind.of(mode);
}

/// A leg or a whole day to open.
class RouteTarget extends NavigatorTarget {
  /// Creates the route made of [sections].
  const RouteTarget({
    required this.title,
    required this.sections,
    this.withoutPosition = 0,
    this.visited = 0,
  });

  /// The leg or the day, for the user.
  final String title;

  /// What there is to open, whatever the app.
  final List<RouteSection> sections;

  /// Stops left out because they have no position.
  final int withoutPosition;

  /// Stops left out because already visited.
  final int visited;
}

/// Shows the navigation apps that can open [target] (F1.12); with [failed],
/// the one that just did not open.
Future<void> showNavigatorSheet(
  BuildContext context,
  NavigatorTarget target, {
  NavigatorApp? failed,
}) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  builder: (_) => NavigatorSheet(target: target, failed: failed),
);

/// The navigation apps, in alphabetical order: none is chosen beforehand nor
/// recommended. Each says what it gets, or why it cannot be used.
///
/// For a stop, the app that opens is remembered for its kind of means. For a
/// route nothing is remembered; when an app needs more than one part, the
/// sheet lists them and stays open for the next one.
class NavigatorSheet extends ConsumerStatefulWidget {
  /// Creates the list of apps for [target].
  const NavigatorSheet({required this.target, this.failed, super.key});

  /// What to open.
  final NavigatorTarget target;

  /// The app that did not open, if any.
  final NavigatorApp? failed;

  @override
  ConsumerState<NavigatorSheet> createState() => _NavigatorSheetState();
}

class _NavigatorSheetState extends ConsumerState<NavigatorSheet> {
  late NavigatorApp? _failed = widget.failed;
  bool _notSaved = false;
  bool _opening = false;

  /// The app whose parts are listed; null for the list of apps.
  NavigatorApp? _app;

  /// The parts already opened in [_app].
  final _opened = <int>{};

  /// True if [link] opened; otherwise the sheet says it did not.
  Future<bool> _open(NavigatorApp app, Uri link) async {
    if (_opening) return false;
    _opening = true;
    final outcome = await ref.read(linkOpenerProvider).openNavigator(link);
    _opening = false;
    final opened = outcome == OpenOutcome.opened;
    if (mounted) {
      setState(() {
        _failed = opened ? null : app;
        _notSaved = false;
      });
    }
    return opened;
  }

  /// Closes the sheet, unless the user closed it meanwhile.
  void _close() {
    if (mounted) closePage(ModalRoute.of(context)!);
  }

  Future<void> _openStop(NavigatorApp app, StopTarget stop) async {
    // Read now: the user may close the sheet meanwhile.
    final choice = ref.read(navigatorChoiceProvider.future);
    if (!await _open(app, navigateLink(app, stop.kind, stop.at))) return;
    try {
      await (await choice).remember(stop.kind, app);
    } on Exception {
      if (mounted) setState(() => _notSaved = true);
      return;
    }
    _close();
  }

  Future<void> _openRoute(NavigatorApp app, List<RouteStep> steps) async {
    if (steps case [final RoutePart part]) {
      if (await _open(app, part.link(app))) _close();
      return;
    }
    setState(() {
      _app = app;
      _failed = null;
      _opened.clear();
    });
  }

  Future<void> _openPart(NavigatorApp app, int index, RoutePart part) async {
    if (await _open(app, part.link(app)) && mounted) {
      setState(() => _opened.add(index));
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final quiet = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final target = widget.target;
    final app = _app;
    final message = _notSaved
        ? l10n.changeError
        : switch (_failed) {
            final failed? => l10n.navigatorFailed(failed.name),
            null => null,
          };
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(vertical: 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Semantics(
                    header: true,
                    child: Text(
                      app == null
                          ? l10n.navigatorTitle
                          : l10n.navigatorAppName(app.name),
                      key: const Key('navigatorTitle'),
                      style: theme.textTheme.titleMedium,
                    ),
                  ),
                  ...switch (target) {
                    StopTarget(:final name, :final kind) => [
                      Text(name),
                      Text(l10n.navigatorScope(kind.name), style: quiet),
                    ],
                    RouteTarget(
                      :final title,
                      :final withoutPosition,
                      :final visited,
                    ) =>
                      [
                        Text(title),
                        if (withoutPosition > 0)
                          Text(
                            l10n.navigatorWithoutPosition(withoutPosition),
                            style: quiet,
                          ),
                        if (visited > 0)
                          Text(l10n.navigatorVisited(visited), style: quiet),
                      ],
                  },
                  if (message != null)
                    Semantics(
                      liveRegion: true,
                      child: WarningLine(
                        message,
                        key: const Key('navigatorMessage'),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            ...switch (target) {
              final StopTarget stop => [
                for (final app in NavigatorApp.on(defaultTargetPlatform))
                  _stopTile(l10n, app, stop),
              ],
              RouteTarget(:final sections) when app == null => [
                for (final app in NavigatorApp.on(defaultTargetPlatform))
                  _routeTile(l10n, app, routeSteps(app, sections)),
              ],
              RouteTarget(:final sections) => [
                ..._stepTiles(l10n, app!, routeSteps(app, sections)),
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: TextButton.icon(
                      key: const Key('navigatorBack'),
                      onPressed: () => setState(() {
                        _app = null;
                        _failed = null;
                      }),
                      icon: const Icon(Icons.arrow_back_rounded),
                      label: Text(l10n.navigatorBack),
                    ),
                  ),
                ),
              ],
            },
            if (target case RouteTarget(:final sections))
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 4,
                  children: [
                    for (final note in _notes(l10n, app, sections))
                      Text(note, style: quiet),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  /// What the user has to know about the route, only when it applies (T4).
  List<String> _notes(
    AppLocalizations l10n,
    NavigatorApp? app,
    List<RouteSection> sections,
  ) {
    final ways = sections.whereType<WaySection>();
    return [
      if (ways.any(
        (way) =>
            way.waypoints.isNotEmpty &&
            (app == null || app.maxBetween(way.kind) > 0),
      ))
        l10n.navigatorWaypointsAsStops,
      if (ways.any((way) => way.kind == TravelKind.transit))
        l10n.navigatorNoDeparture,
      l10n.navigatorOwnRoute,
    ];
  }

  Widget _stopTile(AppLocalizations l10n, NavigatorApp app, StopTarget stop) {
    final supported = app.supports(stop.kind);
    final byCar = app.carRouteFor(
      kind: stop.kind,
      motorbike: stop.mode == LegMode.motorbike,
    );
    // Its text ends with a sentence: last in the row.
    final site = supported && app == NavigatorApp.openStreetMap;
    return _AppTile(
      app: app,
      spokenLines: site
          ? [if (byCar) l10n.navigatorByCar, l10n.navigatorWriteStartSpoken]
          : null,
      lines: site
          ? [if (byCar) l10n.navigatorByCar, l10n.navigatorWriteStart]
          : supported
          ? [
              if (app == NavigatorApp.other)
                l10n.navigatorOtherApp
              else
                l10n.navigatorDestinationOnly,
              if (byCar) l10n.navigatorByCar,
            ]
          : [_whyNot(l10n, app)],
      onTap: supported ? () => _openStop(app, stop) : null,
    );
  }

  Widget _routeTile(
    AppLocalizations l10n,
    NavigatorApp app,
    List<RouteStep> steps,
  ) {
    final parts = steps.whereType<RoutePart>().toList();
    final supported = parts.any((part) => app.supports(part.kind));
    final lost = parts.fold(0, (sum, part) => sum + part.lostWaypoints);
    return _AppTile(
      app: app,
      lines: supported
          ? [
              if (app == NavigatorApp.other)
                l10n.navigatorOtherApp
              else if (app.destinationOnly)
                l10n.navigatorDestinationOnly
              else if (parts.any((part) => part.between > 0))
                l10n.navigatorAllStops
              else
                l10n.navigatorStartAndEnd,
              if (lost > 0) l10n.navigatorWaypointsLost(lost),
              if (parts.length > 1)
                l10n.navigatorParts(parts.length)
              else
                ..._partNotes(l10n, app, parts.single),
            ]
          : [_whyNot(l10n, app)],
      onTap: supported ? () => _openRoute(app, steps) : null,
    );
  }

  /// The parts of the route in [app], numbered, and the flights.
  List<Widget> _stepTiles(
    AppLocalizations l10n,
    NavigatorApp app,
    List<RouteStep> steps,
  ) {
    var number = 0;
    return [
      for (final (index, step) in steps.indexed)
        switch (step) {
          FlightStep() => _StepTile(
            key: Key('navigatorStep-$index'),
            icon: Icons.flight_rounded,
            title: l10n.navigatorFlight,
          ),
          RoutePart() => _partTile(l10n, app, index, ++number, step),
        },
    ];
  }

  Widget _partTile(
    AppLocalizations l10n,
    NavigatorApp app,
    int index,
    int number,
    RoutePart part,
  ) {
    final supported = app.supports(part.kind);
    String name(RoutePoint point) =>
        point.name ?? l10n.navigatorWaypoint(point.waypoint!);
    return _StepTile(
      key: Key('navigatorStep-$index'),
      icon: Icons.navigation_outlined,
      title: l10n.navigatorPart(
        number,
        name(part.points.first),
        name(part.points.last),
      ),
      lines: [
        for (final mode in part.modes)
          mode == null ? l10n.navigatorUnknownMeans : legModeName(l10n, mode),
        if (!supported)
          _whyNot(l10n, app)
        else ...[
          if (part.between > 0) l10n.navigatorStopsBetween(part.between),
          ..._partNotes(l10n, app, part),
        ],
      ],
      opened: _opened.contains(index),
      onTap: supported ? () => _openPart(app, index, part) : null,
    );
  }

  /// What is particular of [part] in [app].
  List<String> _partNotes(
    AppLocalizations l10n,
    NavigatorApp app,
    RoutePart part,
  ) => [
    if (app.carRouteFor(
      kind: part.kind,
      motorbike: part.modes.contains(LegMode.motorbike),
    ))
      l10n.navigatorByCar,
    if (app == NavigatorApp.googleMaps &&
        defaultTargetPlatform == TargetPlatform.android &&
        part.between > 3)
      l10n.navigatorBrowserLimit,
  ];

  String _whyNot(AppLocalizations l10n, NavigatorApp app) =>
      app == NavigatorApp.waze
      ? l10n.navigatorOnlyByCar
      : l10n.navigatorNoTransit;
}

/// An app in the list, with what it gets or why it cannot be chosen.
class _AppTile extends StatelessWidget {
  const _AppTile({
    required this.app,
    required this.lines,
    required this.onTap,
    this.spokenLines,
  });

  final NavigatorApp app;
  final List<String> lines;
  final List<String>? spokenLines;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => _StepTile(
    key: Key('navigator-${app.name}'),
    // No logos: they are trademarks.
    icon: app == NavigatorApp.other ? Icons.apps_rounded : Icons.map_outlined,
    title: AppLocalizations.of(context).navigatorAppName(app.name),
    lines: lines,
    spokenLines: spokenLines,
    onTap: onTap,
  );
}

/// A row of the sheet; without [onTap] it cannot be tapped, and its [lines]
/// say why.
class _StepTile extends StatelessWidget {
  const _StepTile({
    required this.icon,
    required this.title,
    this.lines = const [],
    this.spokenLines,
    this.opened = false,
    this.onTap,
    super.key,
  });

  final IconData icon;
  final String title;
  final List<String> lines;

  /// The [lines] for screen readers, when they are not the same.
  final List<String>? spokenLines;
  final bool opened;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final quiet = theme.colorScheme.onSurfaceVariant;
    // Also readable when it cannot be tapped: the reason is what matters.
    return ListTile(
      enabled: onTap != null,
      onTap: onTap,
      leading: Icon(icon, color: quiet),
      title: Text(title, style: TextStyle(color: onTap == null ? quiet : null)),
      subtitle: lines.isEmpty
          ? null
          : Text(
              lines.join(' · '),
              semanticsLabel: spokenLines?.join(' · '),
              style: theme.textTheme.bodySmall?.copyWith(color: quiet),
            ),
      trailing: opened
          ? Icon(
              Icons.check_circle_rounded,
              color: ItinereaColors.of(context).done,
              semanticLabel: AppLocalizations.of(context).navigatorOpened,
            )
          : null,
    );
  }
}

/// "Navigate" to a stop, with the small arrow that shows the other apps
/// (F1.12, flow FL5): the first time for its kind of means it asks which app,
/// then one tap opens it. For a stop without a position, the reason instead.
class NavigateButton extends ConsumerStatefulWidget {
  /// Creates the button to [stop], reached by [mode].
  const NavigateButton({
    required this.stop,
    required this.mode,
    this.label,
    super.key,
  });

  /// Where to go.
  final DayStop stop;

  /// How one gets there; null when it is not known.
  final LegMode? mode;

  /// Text of the button; null for "Navigate: Uffizi". Only that one is cut
  /// when it is too long: the full name is written elsewhere, and screen
  /// readers read it whole.
  final String? label;

  @override
  ConsumerState<NavigateButton> createState() => _NavigateButtonState();
}

class _NavigateButtonState extends ConsumerState<NavigateButton> {
  bool _busy = false;

  Future<void> _navigate(StopTarget target) async {
    if (_busy) return;
    _busy = true;
    try {
      final opener = ref.read(linkOpenerProvider);
      final app = await _chosen(target.kind);
      if (app != null &&
          await opener.openNavigator(
                navigateLink(app, target.kind, target.at),
              ) ==
              OpenOutcome.opened) {
        return;
      }
      if (mounted) await showNavigatorSheet(context, target, failed: app);
    } finally {
      _busy = false;
    }
  }

  /// The app chosen for [kind], if it can still be used here.
  Future<NavigatorApp?> _chosen(TravelKind kind) async {
    try {
      final choice = await ref.read(navigatorChoiceProvider.future);
      final app = await choice.appFor(kind);
      return app != null &&
              app.supports(kind) &&
              NavigatorApp.on(defaultTargetPlatform).contains(app)
          ? app
          : null;
    } on Exception {
      // The choice cannot be read: ask again.
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final stop = widget.stop;
    final at = stop.place?.coordinates;
    if (at == null) {
      return Text(
        l10n.navigateNoPosition(stop.name),
        style: theme.textTheme.bodySmall?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      );
    }
    final target = StopTarget(name: stop.name, at: at, mode: widget.mode);
    final label = widget.label;
    // With large text the icon would take the place of the name.
    final large = MediaQuery.textScalerOf(context).scale(1) > 1.3;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(
          child: FilledButton.tonalIcon(
            key: Key('navigate-${stop.slotId.value}'),
            onPressed: () => _navigate(target),
            icon: large ? null : const Icon(Icons.navigation_rounded),
            label: label == null
                ? Text(
                    l10n.navigateTo(stop.name),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  )
                : Text(label),
          ),
        ),
        IconButton(
          key: Key('navigateWith-${stop.slotId.value}'),
          tooltip: l10n.navigateChooseApp(stop.name),
          onPressed: () => showNavigatorSheet(context, target),
          icon: const Icon(Icons.arrow_drop_down_rounded),
        ),
      ],
    );
  }
}
