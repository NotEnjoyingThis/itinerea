// SPDX-License-Identifier: GPL-3.0-or-later

import 'dart:math' show max;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart' show LatLng;
import 'package:material_ui/material_ui.dart';

import '../../core/models/ids.dart';
import '../../core/models/place.dart';
import '../../core/net/http_transport.dart';
import '../../core/providers/service_providers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/window_size.dart';
import '../../core/widgets/honesty_label.dart';
import '../../l10n/generated/app_localizations.dart';
import '../day/stop_repository.dart';
import '../trips/trip_plan.dart';
import '../trips/trip_providers.dart';
import '../trips/trip_repository.dart';
import 'map_content.dart';

/// The map under the stops and the routes (F1.7): the tiles of the service
/// for one theme, with what the map needs to know about them.
class BaseMap {
  /// Creates the base map drawn by [layer].
  const BaseMap({
    required this.layer,
    required this.offline,
    required this.attribution,
  });

  /// The layer of the tiles, inside the map.
  final Widget layer;

  /// True while the device seems offline: only the areas seen before show.
  final ValueListenable<bool> offline;

  /// Who to credit, always visible on the map (PRD 5.5).
  final String attribution;
}

/// The base map for the light theme (false) or the dark one (true). Tests
/// replace it with a plain background: they never reach the network.
final baseMapProvider = FutureProvider.autoDispose.family<BaseMap, bool>(
  (ref, dark) async {
    final map = await ref.watch(openFreeMapProvider.future);
    final style = await map.style(dark: dark);
    return BaseMap(
      layer: map.layer(style),
      offline: map.offline,
      attribution: map.attribution,
    );
  },
  // Read once when the map opens, again with "Try again": never retried on
  // its own, which would ask a busy service again and again (PRD 5.4).
  retry: (_, _) => null,
);

/// True for the errors the map package throws, and leaves unhandled, when it
/// stops loading tiles gone out of view (PRD 16.3, prova 1): they are not
/// failures.
// shortcut: matches the class by its name, as executor_lib is not a direct
// dependency; use `is CancellationException` if it becomes one.
bool isCancelledMapLoad(Object error) =>
    error.runtimeType.toString() == 'CancellationException';

/// The map of a trip (F1.7, S06): the stops and the routes of the day open
/// in the list, or of every day. It follows the list (docs/DESIGN.md,
/// section 1): it frames and highlights the stop or the leg open, and a
/// marker opens its stop as its row does. It calculates nothing: it shows
/// the routes saved.
class TripMap extends ConsumerStatefulWidget {
  /// Creates the map of the trip of [days], open on [day].
  const TripMap({
    required this.days,
    required this.segments,
    required this.day,
    required this.onOpenStop,
    required this.onOpenDay,
    this.selectedSlot,
    this.selectedLeg,
    this.coveredLeft = 0,
    super.key,
  });

  /// The days of the trip.
  final List<DaySummary> days;

  /// The segments of the trip, for the means of each day.
  final List<SegmentInfo> segments;

  /// The day open in the list.
  final DaySummary day;

  /// Stop open in the list: highlighted and framed.
  final EntityId? selectedSlot;

  /// Leg open in the list, by its two positions: highlighted and framed.
  final (EntityId, EntityId)? selectedLeg;

  /// Opens a stop of the open day, as its row does.
  final ValueChanged<DayStop> onOpenStop;

  /// Opens the day of the number given.
  final ValueChanged<int> onOpenDay;

  /// Width of the map covered on the left by the details of a stop or a
  /// leg: the map frames what is beside them.
  final double coveredLeft;

  @override
  ConsumerState<TripMap> createState() => _TripMapState();
}

class _TripMapState extends ConsumerState<TripMap>
    with SingleTickerProviderStateMixin {
  final _controller = MapController();
  late final _move = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 400),
  )..addListener(_step);
  // Camera at the start and at the end of a move.
  MapCamera? _from;
  MapCamera? _to;
  // T2: the list and the controls first, the map from the frame after,
  // framed clear of the controls just measured.
  bool _shown = false;
  bool _ready = false;
  // The days read last: shown while another day is read, so that the map
  // stays as it is.
  (DayOnMap, List<DayOnMap>)? _last;
  bool _tripView = false;
  Size _size = Size.zero;
  // What was framed last: the day, the view and how many stops; the stop or
  // the leg open. The map frames again when they change.
  Object? _framedView;
  Object? _framedSelection;

  final _topControls = GlobalKey();
  final _bottomLabels = GlobalKey();

  /// How far the controls reach into the map from its top and from its
  /// bottom, the last time they were measured.
  var _reach = (top: 60.0, bottom: 0.0);

  @override
  void dispose() {
    _move.dispose();
    _controller.dispose();
    super.dispose();
  }

  /// The day open, and the days shown: in the trip view every day whose
  /// stops are read. Null until the open day is read.
  (DayOnMap, List<DayOnMap>)? _content() {
    DayOnMap? dayOf(DaySummary day) {
      final stops = ref.watch(dayStopsProvider(day.id)).value;
      final legs = ref.watch(dayLegsProvider(day.id)).value;
      if (stops == null || legs == null) return null;
      return DayOnMap.of(
        dayId: day.id,
        dayIndex: day.index,
        stops: stops,
        legs: legs,
        segment: Segments.ofDay(widget.segments, day.index),
        open: day.id == widget.day.id,
      );
    }

    final open = dayOf(widget.day);
    if (open == null) return null;
    return (
      open,
      [
        for (final day in widget.days)
          if (day.id == widget.day.id) open else if (_tripView) ?dayOf(day),
      ],
    );
  }

  /// How the camera frames what [pointsToFrame] gives; null when nothing
  /// has a position.
  CameraFit? _fit(
    DayOnMap open,
    List<DayOnMap> shown, {
    required bool selection,
    double? zoom,
  }) {
    final points = pointsToFrame(
      shown,
      open: open,
      trip: _tripView,
      stop: selection ? widget.selectedSlot : null,
      leg: selection ? widget.selectedLeg : null,
    );
    if (points.isEmpty) return null;
    final single = points.every(
      (point) => point.lat == points.first.lat && point.lon == points.first.lon,
    );
    // A stop alone keeps the zoom, unless the map is far away.
    final singleZoom = zoom == null || zoom < 12 ? 14.0 : zoom;
    final covered = _coveredIn(_size.width);
    // Clear of the controls: the view and the offline label at the top,
    // the legends at the bottom, the zoom on the right.
    final clear = EdgeInsets.fromLTRB(
      covered + 40,
      _reach.top + 24,
      84,
      max(_reach.bottom, 24) + 24,
    );
    final roomy =
        _size.width - clear.horizontal >= 120 &&
        _size.height - clear.vertical >= 120;
    return CameraFit.coordinates(
      coordinates: [for (final point in points) point.latLng],
      padding: roomy ? clear : EdgeInsets.fromLTRB(covered + 16, 16, 16, 16),
      maxZoom: single ? singleZoom : 16,
      minZoom: single ? singleZoom : 0,
    );
  }

  /// The width the details cover on the left of a map [width] wide; none
  /// when they cover nearly all of it: the map and its controls ignore them.
  double _coveredIn(double width) =>
      width - widget.coveredLeft >= 240 ? widget.coveredLeft : 0;

  /// Measures [_reach], once the controls are laid out: with large text
  /// they grow.
  void _measureControls() {
    final map = context.findRenderObject();
    if (map is! RenderBox || !map.hasSize) return;
    Rect? rectOf(GlobalKey key) =>
        switch (key.currentContext?.findRenderObject()) {
          final RenderBox box when box.hasSize => MatrixUtils.transformRect(
            box.getTransformTo(map),
            Offset.zero & box.size,
          ),
          _ => null,
        };
    final (top, bottom) = (rectOf(_topControls), rectOf(_bottomLabels));
    _reach = (
      top: top?.bottom ?? 0,
      bottom: bottom == null || bottom.isEmpty
          ? 0
          : map.size.height - bottom.top,
    );
  }

  /// Frames what is open in the list when it changed since the last time;
  /// otherwise the whole day or trip, when the day, the view or the stops
  /// changed.
  void _frameIfChanged(
    DayOnMap open,
    List<DayOnMap> shown, {
    bool animate = true,
  }) {
    if (!mounted || !_ready) return;
    // The trip once every day is read: one move, not two.
    if (_tripView && shown.length < widget.days.length) return;
    _measureControls();
    final view = (
      widget.day.id,
      _tripView,
      shown.fold(0, (count, day) => count + day.stops.length),
    );
    final selection = (
      widget.selectedSlot,
      widget.selectedLeg,
      widget.coveredLeft,
    );
    final selects = widget.selectedSlot != null || widget.selectedLeg != null;
    final newSelection = selection != _framedSelection && selects;
    if (newSelection || view != _framedView) {
      final camera = _controller.camera;
      final fit = _fit(open, shown, selection: newSelection, zoom: camera.zoom);
      if (fit != null) _moveTo(fit.fit(camera), animate: animate);
    }
    _framedView = view;
    _framedSelection = selection;
  }

  /// Frames the whole day, or the trip, whatever is open in the list.
  void _frameAll(DayOnMap open, List<DayOnMap> shown) {
    _measureControls();
    final fit = _fit(open, shown, selection: false);
    if (fit != null) _moveTo(fit.fit(_controller.camera));
  }

  void _zoomBy(double delta) {
    final camera = _controller.camera;
    _moveTo(camera.withPosition(zoom: (camera.zoom + delta).clamp(2, 19)));
  }

  /// Moves the camera to [target]: at once when animations are reduced.
  void _moveTo(MapCamera target, {bool animate = true}) {
    if (!animate || MediaQuery.disableAnimationsOf(context)) {
      _move.stop();
      _controller.move(target.center, target.zoom);
      return;
    }
    _from = _controller.camera;
    _to = target;
    _move.forward(from: 0);
  }

  void _step() {
    final (from, to) = (_from, _to);
    if (from == null || to == null) return;
    final t = Curves.easeOutCubic.transform(_move.value);
    double between(double a, double b) => a + (b - a) * t;
    _controller.move(
      LatLng(
        between(from.center.latitude, to.center.latitude),
        between(from.center.longitude, to.center.longitude),
      ),
      between(from.zoom, to.zoom),
    );
  }

  Future<void> _tapGroup(MarkerGroup group, BuildContext marker) async {
    final stops = group.stops;
    final chosen = stops.length == 1
        ? stops.single
        : await _choose(stops, marker);
    if (chosen == null || !mounted) return;
    if (chosen.openDay) {
      widget.onOpenStop(chosen.stop);
    } else {
      widget.onOpenDay(chosen.dayIndex);
    }
  }

  /// Asks which of [stops] to open: from the bottom on phones, in a menu by
  /// the [marker] on wider screens.
  Future<MapStop?> _choose(List<MapStop> stops, BuildContext marker) {
    final l10n = AppLocalizations.of(context);
    Widget tile(MapStop stop, {VoidCallback? onTap}) => ListTile(
      key: Key('mapChoose-${stop.stop.slotId.value}'),
      leading: _Badge(
        text: stop.openDay ? '${stop.number}' : null,
        openDay: stop.openDay,
      ),
      title: Text(stop.stop.name),
      subtitle: stop.openDay ? null : Text(l10n.dayNumber(stop.dayIndex)),
      onTap: onTap,
    );
    if (WindowSize.of(context) == WindowSize.compact) {
      return showModalBottomSheet<MapStop>(
        context: context,
        showDragHandle: true,
        builder: (sheet) => SafeArea(
          child: ListView(
            shrinkWrap: true,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: Text(
                  l10n.mapChooseStop,
                  style: Theme.of(sheet).textTheme.titleMedium,
                ),
              ),
              for (final stop in stops)
                tile(stop, onTap: () => Navigator.of(sheet).pop(stop)),
            ],
          ),
        ),
      );
    }
    final box = marker.findRenderObject()! as RenderBox;
    final overlay =
        Overlay.of(context).context.findRenderObject()! as RenderBox;
    return showMenu<MapStop>(
      context: context,
      position: RelativeRect.fromRect(
        box.localToGlobal(Offset.zero, ancestor: overlay) & box.size,
        Offset.zero & overlay.size,
      ),
      items: [
        PopupMenuItem(enabled: false, child: Text(l10n.mapChooseStop)),
        for (final stop in stops)
          PopupMenuItem(
            value: stop,
            padding: EdgeInsets.zero,
            child: tile(stop),
          ),
      ],
    );
  }

  List<Polyline> _polylines(List<MapLine> lines) {
    final theme = Theme.of(context);
    final route = ItinereaColors.of(context).route;
    Polyline polyline(MapLine line, {bool selected = false}) {
      final strong = selected || (line.openDay && line.route);
      return Polyline(
        points: [for (final point in line.points) point.latLng],
        color: strong ? route : theme.colorScheme.outline,
        strokeWidth: selected
            ? 7
            : line.openDay
            ? (line.route ? 5 : 3)
            : (line.route ? 3 : 2),
        // A light edge, so that the route stands out on the roads.
        borderStrokeWidth: strong && line.route ? 1.5 : 0,
        borderColor: theme.colorScheme.surface,
        pattern: line.route
            ? const StrokePattern.solid()
            // Not const: its assert reads the list.
            : StrokePattern.dashed(segments: const [8, 6]),
      );
    }

    bool isSelected(MapLine line) =>
        line.openDay && (line.from, line.to) == widget.selectedLeg;
    return [
      for (final line in lines)
        if (!line.openDay) polyline(line),
      for (final line in lines)
        if (line.openDay && !isSelected(line)) polyline(line),
      for (final line in lines)
        if (isSelected(line)) polyline(line, selected: true),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = AppLocalizations.of(context);
    final background = theme.colorScheme.surfaceContainerHigh;
    final fresh = _content();
    final content = fresh ?? _last;
    if (content == null) return ColoredBox(color: background);
    _last = content;
    final (open, shown) = content;
    final dark = theme.brightness == Brightness.dark;
    final base = ref.watch(baseMapProvider(dark));
    final stops = [for (final day in shown) ...day.stops];
    final lines = [for (final day in shown) ...day.lines];
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (!_shown) {
        _measureControls();
        setState(() => _shown = true);
      } else if (fresh != null) {
        _frameIfChanged(open, shown);
      }
    });

    return Semantics(
      container: true,
      explicitChildNodes: true,
      label: _tripView
          ? l10n.mapTripLabel(stops.length)
          : l10n.mapDayLabel(widget.day.index, open.stops.length),
      child: CallbackShortcuts(
        bindings: {
          const CharacterActivator('+'): () => _zoomBy(1),
          const SingleActivator(LogicalKeyboardKey.numpadAdd): () => _zoomBy(1),
          const CharacterActivator('-'): () => _zoomBy(-1),
          const SingleActivator(LogicalKeyboardKey.numpadSubtract): () =>
              _zoomBy(-1),
        },
        child: LayoutBuilder(
          builder: (context, constraints) {
            _size = constraints.biggest;
            final covered = _coveredIn(_size.width);
            // Worked out here: the fit of the map package would come after
            // [MapOptions.onMapReady] and undo the frame measured there.
            final first = _size.isEmpty
                ? null
                : _fit(open, shown, selection: true)?.fit(
                    MapCamera(
                      crs: const Epsg3857(),
                      center: const LatLng(30, 0),
                      zoom: 2,
                      rotation: 0,
                      nonRotatedSize: _size,
                    ),
                  );
            return Stack(
              children: [
                if (!_shown)
                  SizedBox.expand(child: ColoredBox(color: background))
                else
                  FlutterMap(
                    mapController: _controller,
                    options: MapOptions(
                      initialCenter: first?.center ?? const LatLng(30, 0),
                      initialZoom: first?.zoom ?? 2,
                      minZoom: 2,
                      maxZoom: 19,
                      backgroundColor: background,
                      // Plain while the tiles load (PRD 16.3, prova 1 bis).
                      backgroundGridOptions: null,
                      interactionOptions: const InteractionOptions(
                        flags: InteractiveFlag.all & ~InteractiveFlag.rotate,
                      ),
                      // The hand of the user wins over a move under way.
                      onPointerDown: (_, _) => _move.stop(),
                      onMapReady: () {
                        _ready = true;
                        _framedView = null;
                        // Settles on the controls just measured, unseen.
                        _frameIfChanged(open, shown, animate: false);
                      },
                    ),
                    children: [
                      ?base.value?.layer,
                      PolylineLayer(polylines: _polylines(lines)),
                      _Markers(
                        stops: stops,
                        selected: widget.selectedSlot,
                        onTap: _tapGroup,
                      ),
                      if (base.value case final base?)
                        SimpleAttributionLayer(
                          backgroundColor: theme.colorScheme.surface,
                          foregroundColor: theme.colorScheme.onSurfaceVariant,
                          builder: (context) => Text(
                            base.attribution,
                            style: theme.textTheme.labelSmall,
                          ),
                        ),
                    ],
                  ),
                Positioned(
                  top: 12,
                  left: covered + 12,
                  right: 12,
                  child: Column(
                    key: _topControls,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _Floating(
                        child: SegmentedButton<bool>(
                          key: const Key('mapView'),
                          segments: [
                            ButtonSegment(
                              value: false,
                              label: Text(l10n.mapViewDay),
                            ),
                            ButtonSegment(
                              value: true,
                              label: Text(l10n.mapViewTrip),
                            ),
                          ],
                          selected: {_tripView},
                          showSelectedIcon: false,
                          onSelectionChanged: (choice) =>
                              setState(() => _tripView = choice.single),
                        ),
                      ),
                      const SizedBox(height: 8),
                      switch (base) {
                        AsyncData(:final value) => ValueListenableBuilder(
                          valueListenable: value.offline,
                          builder: (context, offline, _) => offline
                              ? const _OfflineLabel()
                              : const SizedBox.shrink(),
                        ),
                        AsyncError(:final error) => _Unavailable(
                          offline:
                              error is ServiceFailure &&
                              error.kind == ServiceFailureKind.noConnection,
                          onRetry: () => ref.invalidate(baseMapProvider(dark)),
                        ),
                        _ => const SizedBox.shrink(),
                      },
                    ],
                  ),
                ),
                Positioned(
                  left: covered + 12,
                  right: 72,
                  bottom: 28,
                  child: Column(
                    key: _bottomLabels,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (open.lines.any((line) => !line.route))
                        _Floating(
                          child: Padding(
                            padding: const EdgeInsets.all(4),
                            child: HonestyLabel(l10n.mapStraightLegend),
                          ),
                        ),
                      if (open.unplaced > 0)
                        Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: _Floating(
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 6,
                              ),
                              child: Text(
                                l10n.mapUnplaced(open.unplaced),
                                key: const Key('mapUnplaced'),
                                style: theme.textTheme.labelMedium,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                Positioned(
                  right: 12,
                  bottom: 36,
                  child: _Floating(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          key: const Key('mapZoomIn'),
                          tooltip: l10n.mapZoomIn,
                          onPressed: () => _zoomBy(1),
                          icon: const Icon(Icons.add_rounded),
                        ),
                        IconButton(
                          key: const Key('mapZoomOut'),
                          tooltip: l10n.mapZoomOut,
                          onPressed: () => _zoomBy(-1),
                          icon: const Icon(Icons.remove_rounded),
                        ),
                        IconButton(
                          key: const Key('mapFrame'),
                          tooltip: _tripView
                              ? l10n.mapFrameTrip
                              : l10n.mapFrameDay,
                          onPressed: () => _frameAll(open, shown),
                          icon: const Icon(Icons.fit_screen_rounded),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// The markers of the stops, grouped as the camera of the map shows them.
class _Markers extends StatelessWidget {
  const _Markers({
    required this.stops,
    required this.selected,
    required this.onTap,
  });

  final List<MapStop> stops;
  final EntityId? selected;
  final void Function(MarkerGroup group, BuildContext marker) onTap;

  @override
  Widget build(BuildContext context) {
    final camera = MapCamera.of(context);
    final groups = groupMarkers(
      stops,
      (point) => camera.latLngToScreenOffset(point.latLng),
    );
    bool isSelected(MarkerGroup group) =>
        group.stops.any((stop) => stop.openDay && stop.stop.slotId == selected);
    Marker marker(MarkerGroup group) => Marker(
      key: ValueKey(group.stops.first.stop.slotId.value),
      point: group.stops.first.point.latLng,
      // Room for the numbers with the text of the system enlarged.
      width: 160,
      height: 96,
      child: _MarkerButton(
        group: group,
        selected: isSelected(group),
        onTap: onTap,
      ),
    );
    // The open day above the others, the selected stop above all.
    return MarkerLayer(
      markers: [
        for (final group in groups.reversed)
          if (!isSelected(group)) marker(group),
        for (final group in groups)
          if (isSelected(group)) marker(group),
      ],
    );
  }
}

/// A marker: the number of a stop, the numbers of stops close together, or a
/// small dot for a stop of another day. Its touch area is at least 48 by 48.
class _MarkerButton extends StatelessWidget {
  const _MarkerButton({
    required this.group,
    required this.selected,
    required this.onTap,
  });

  final MarkerGroup group;
  final bool selected;
  final void Function(MarkerGroup group, BuildContext marker) onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final stops = group.stops;
    final first = stops.first;
    final (:numbers, :more) = group.badge;
    final label = stops.length > 1
        ? l10n.mapGroupLabel(
            stops.length,
            stops.map((stop) => stop.stop.name).join(', '),
          )
        : first.openDay
        ? l10n.mapStopLabel(first.number, first.stop.name)
        : l10n.mapOtherDayStopLabel(
            first.dayIndex,
            first.number,
            first.stop.name,
          );
    return Center(
      child: Semantics(
        container: true,
        button: true,
        selected: selected,
        label: label,
        onTap: () => onTap(group, context),
        excludeSemantics: true,
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            key: Key(
              stops.length > 1
                  ? 'mapGroup-${first.stop.slotId.value}'
                  : 'mapStop-${first.stop.slotId.value}',
            ),
            customBorder: const StadiumBorder(),
            onTap: () => onTap(group, context),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
              child: Center(
                widthFactor: 1,
                heightFactor: 1,
                child: _Badge(
                  text: numbers.isEmpty
                      ? (more > 1 ? '$more' : null)
                      : [numbers.join(', '), if (more > 0) '+$more'].join(' '),
                  openDay: group.openDay,
                  selected: selected,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The look of a marker: lampone for the open day, grey for the others, a
/// small dot without [text].
class _Badge extends StatelessWidget {
  const _Badge({
    required this.text,
    required this.openDay,
    this.selected = false,
  });

  final String? text;
  final bool openDay;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = openDay
        ? ItinereaColors.of(context).route
        : theme.colorScheme.outline;
    final edge = BorderSide(
      color: theme.colorScheme.surface,
      width: selected ? 3 : 2,
    );
    final text = this.text;
    if (text == null) {
      return DecoratedBox(
        decoration: ShapeDecoration(
          color: color,
          shape: CircleBorder(side: edge),
        ),
        child: const SizedBox.square(dimension: 14),
      );
    }
    final size = selected ? 36.0 : 28.0;
    return Container(
      constraints: BoxConstraints(minWidth: size, minHeight: size),
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: ShapeDecoration(
        color: color,
        shape: StadiumBorder(side: edge),
        shadows: selected ? kElevationToShadow[2] : null,
      ),
      child: Center(
        widthFactor: 1,
        heightFactor: 1,
        child: Text(
          text,
          style: theme.textTheme.labelMedium?.copyWith(
            fontWeight: FontWeight.w700,
            color: _textOn(color),
          ),
        ),
      ),
    );
  }

  /// Black or white, whichever contrasts more with [color].
  static Color _textOn(Color color) {
    final light = color.computeLuminance() + 0.05;
    return light / 0.05 >= 1.05 / light ? Colors.black : Colors.white;
  }
}

/// A control floating on the map: a surface with a light shadow.
class _Floating extends StatelessWidget {
  const _Floating({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Material(
    color: Theme.of(context).colorScheme.surface,
    elevation: 1,
    borderRadius: BorderRadius.circular(AppTheme.radiusMedium),
    clipBehavior: Clip.antiAlias,
    child: child,
  );
}

/// "Offline: only the areas already seen are shown" (PRD 9.1).
class _OfflineLabel extends StatelessWidget {
  const _OfflineLabel();

  @override
  Widget build(BuildContext context) {
    final color = ItinereaColors.of(context).offline;
    final theme = Theme.of(context);
    return Material(
      key: const Key('mapOffline'),
      color: theme.colorScheme.surface,
      shape: StadiumBorder(side: BorderSide(color: color)),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.cloud_off_rounded, size: 18, color: color),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                AppLocalizations.of(context).mapOffline,
                style: theme.textTheme.labelMedium?.copyWith(color: color),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// In place of the tiles, when the map cannot be shown: why, and "Try
/// again". The stops stay, on a plain background (PRD 7.7).
class _Unavailable extends StatelessWidget {
  const _Unavailable({required this.offline, required this.onRetry});

  final bool offline;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    return _Floating(
      child: Padding(
        key: const Key('mapUnavailable'),
        padding: const EdgeInsets.fromLTRB(12, 6, 4, 6),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              offline ? Icons.cloud_off_rounded : Icons.map_outlined,
              size: 18,
              color: theme.colorScheme.onSurfaceVariant,
            ),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                offline ? l10n.mapUnavailableOffline : l10n.mapUnavailable,
                style: theme.textTheme.labelMedium,
              ),
            ),
            TextButton(onPressed: onRetry, child: Text(l10n.retry)),
          ],
        ),
      ),
    );
  }
}

extension on Coordinates {
  LatLng get latLng => LatLng(lat, lon);
}
