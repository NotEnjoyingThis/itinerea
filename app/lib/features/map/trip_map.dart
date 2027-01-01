// SPDX-License-Identifier: GPL-3.0-or-later

import 'dart:async';
import 'dart:math' show max, min;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart' show LatLng;
import 'package:material_ui/material_ui.dart';

import '../../core/models/cache.dart' show BoundingBox;
import '../../core/models/ids.dart';
import '../../core/models/place.dart';
import '../../core/net/http_transport.dart';
import '../../core/providers/map_places.dart';
import '../../core/providers/openfreemap_map.dart' show OpenFreeMap;
import '../../core/providers/service_providers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/window_size.dart';
import '../../core/widgets/honesty_label.dart';
import '../../l10n/generated/app_localizations.dart';
import '../day/add_stop_sheet.dart' show placeIcon;
import '../day/leg_repository.dart';
import '../day/stop_repository.dart';
import '../routes/route_edit.dart';
import '../trips/trip_plan.dart';
import '../trips/trip_providers.dart';
import '../trips/trip_repository.dart';
import 'layers_menu.dart';
import 'map_content.dart';
import 'map_layers.dart';
import 'place_card.dart';

/// The map under the stops and the routes (F1.7): the tiles of the service
/// for one theme, with what the map needs to know about them.
class BaseMap {
  /// Creates the base map drawn by [layer].
  const BaseMap({
    required this.layer,
    required this.offline,
    required this.attribution,
    this.watchOffline,
  });

  /// The layer of the tiles, inside the map.
  final Widget layer;

  /// True while the device seems offline: only the areas seen before show.
  final ValueListenable<bool> offline;

  /// Who to credit, always visible on the map (PRD 5.5).
  final String attribution;

  /// Told whether a label "Offline" is on screen, to check only then whether
  /// the network is back (see [OpenFreeMap.watchOffline]).
  final void Function(Object label, {required bool onScreen, bool atOnce})?
  watchOffline;
}

/// How the base map looks: for the light theme or the dark one, with the
/// names in the language of the app.
typedef MapLook = ({bool dark, String language});

/// The base map with a look. Tests replace it with a plain background: they
/// never reach the network.
final baseMapProvider = FutureProvider.autoDispose.family<BaseMap, MapLook>(
  (ref, look) async {
    final map = await ref.watch(openFreeMapProvider.future);
    final style = await map.style(dark: look.dark, language: look.language);
    return BaseMap(
      layer: map.layer(style),
      offline: map.offline,
      attribution: map.attribution,
      watchOffline: map.watchOffline,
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

/// What the maps of the app share: a camera that moves smoothly and frames
/// the same again when the map changes size, the base map with its credits,
/// or why it is not there, and the controls.
mixin _AppMap<T extends ConsumerStatefulWidget>
    on ConsumerState<T>, SingleTickerProviderStateMixin<T> {
  final _controller = MapController();
  late final AnimationController _move;
  // Camera at the start and at the end of a move.
  MapCamera? _from;
  MapCamera? _to;
  Size _size = Size.zero;
  // How to frame again what was framed last, and at which size it was; null
  // once the user has moved the map since.
  CameraFit? Function()? _framed;
  Size? _framedSize;

  @override
  void initState() {
    super.initState();
    _move = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 400),
    )..addListener(_step);
    // The layers hear of a new size with the camera from before, and ask for
    // the tiles of that view: they must hear of the new one after it.
    _controller.mapEventStream
        .where((event) => event.source == MapEventSource.nonRotatedSizeChange)
        .listen((_) => _resized());
  }

  @override
  void dispose() {
    _move.dispose();
    _controller.dispose();
    super.dispose();
  }

  /// The options of the map, open on [first].
  MapOptions _options({
    required MapCamera? first,
    VoidCallback? onMapReady,
    TapCallback? onTap,
    MapEventCallback? onEvent,
  }) => MapOptions(
    initialCenter: first?.center ?? const LatLng(30, 0),
    initialZoom: first?.zoom ?? 2,
    minZoom: 2,
    maxZoom: _maxZoom,
    backgroundColor: Theme.of(context).colorScheme.surfaceContainerHigh,
    // Plain while the tiles load (PRD 16.3, prova 1 bis).
    backgroundGridOptions: null,
    interactionOptions: const InteractionOptions(
      flags: InteractiveFlag.all & ~InteractiveFlag.rotate,
    ),
    // The hand of the user wins over a move under way.
    onPointerDown: (_, _) => _move.stop(),
    onMapReady: onMapReady,
    onTap: onTap,
    onMapEvent: (event) {
      if (_byUser(event)) _framed = null;
      onEvent?.call(event);
    },
  );

  /// Whether the user made this [event] move the map, with the hand, the
  /// mouse or the arrows.
  bool _byUser(MapEvent event) =>
      event is MapEventWithMove &&
      event.source != MapEventSource.mapController &&
      event.source != MapEventSource.nonRotatedSizeChange;

  /// The map has another size, as for a window made wider or a phone turned:
  /// it frames the same again.
  void _resized() {
    final framed = _framed;
    if (!mounted || framed == null || _size == _framedSize) return;
    // The keyboard on screen covers a part of the map for a while. Read from
    // the view: inside a Scaffold the MediaQuery hides it.
    if (_size.isEmpty || View.of(context).viewInsets.bottom > 0) return;
    _frame(framed, animate: false);
  }

  /// Frames what [fit] says, now and when the size of the map changes.
  void _frame(CameraFit? Function() fit, {bool animate = true}) {
    _framed = fit;
    _framedSize = _size;
    final target = fit()?.fit(_controller.camera);
    if (target != null) _go(target, animate: animate);
  }

  void _zoomBy(double delta) {
    final camera = _controller.camera;
    _moveTo(camera.withPosition(zoom: camera.clampZoom(camera.zoom + delta)));
  }

  /// Moves the map to [target] for the user, not to frame it: "+", "−",
  /// their keys and what zooms to the places.
  void _moveTo(MapCamera target) {
    _framed = null;
    _go(target);
  }

  /// Moves the camera to [target]: at once when animations are reduced.
  void _go(MapCamera target, {bool animate = true}) {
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
    // Ends exactly on b: the places show from zoom 14, not from 13.999….
    double between(double a, double b) => a * (1 - t) + b * t;
    _controller.move(
      LatLng(
        between(from.center.latitude, to.center.latitude),
        between(from.center.longitude, to.center.longitude),
      ),
      between(from.zoom, to.zoom),
    );
  }

  /// The keys of the map: "+" and "−". The arrows are of the package.
  Map<ShortcutActivator, VoidCallback> get _keys => {
    const CharacterActivator('+'): () => _zoomBy(1),
    const SingleActivator(LogicalKeyboardKey.numpadAdd): () => _zoomBy(1),
    const CharacterActivator('-'): () => _zoomBy(-1),
    const SingleActivator(LogicalKeyboardKey.numpadSubtract): () => _zoomBy(-1),
  };

  /// "+", "−" and the button that frames everything, named [frameLabel].
  Widget _buttons({required String frameLabel, required VoidCallback frame}) {
    final l10n = AppLocalizations.of(context);
    return _Floating(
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
            tooltip: frameLabel,
            onPressed: frame,
            icon: const Icon(Icons.fit_screen_rounded),
          ),
        ],
      ),
    );
  }

  /// The look of the base map now.
  MapLook get _look => (
    dark: Theme.of(context).brightness == Brightness.dark,
    language: Localizations.localeOf(context).languageCode,
  );

  /// What the base map with [look] says about itself: offline, or not
  /// available and why. It keeps [gap] above it.
  Widget _baseNotice(
    AsyncValue<BaseMap> base, {
    required MapLook look,
    double gap = 0,
  }) => switch (base) {
    AsyncData(:final value) => ValueListenableBuilder(
      valueListenable: value.offline,
      builder: (context, offline, _) => offline
          ? Padding(
              padding: EdgeInsets.only(top: gap),
              child: _OfflineLabel(
                key: const Key('mapOffline'),
                watch: value.watchOffline,
              ),
            )
          : const SizedBox.shrink(),
    ),
    AsyncError(:final error) => Padding(
      padding: EdgeInsets.only(top: gap),
      child: _Unavailable(
        offline:
            error is ServiceFailure &&
            error.kind == ServiceFailureKind.noConnection,
        onRetry: () => ref.invalidate(baseMapProvider(look)),
      ),
    ),
    _ => const SizedBox.shrink(),
  };
}

/// The highest zoom of the maps of the app.
const double _maxZoom = 19;

/// The camera of a map of [size] not on screen yet, to work out its first
/// frame: the fit of the map package would come after
/// [MapOptions.onMapReady] and undo a frame made there.
MapCamera _cameraOf(Size size) => MapCamera(
  crs: const Epsg3857(),
  center: const LatLng(30, 0),
  zoom: 2,
  rotation: 0,
  nonRotatedSize: size,
);

/// How the camera frames [points] within [padding], and no closer than
/// [maxZoom]. Points all at the same place show at [singleZoom].
CameraFit _fitPoints(
  List<Coordinates> points, {
  required EdgeInsets padding,
  double singleZoom = 14,
  double maxZoom = 16,
}) {
  final single = points.every(
    (point) => point.lat == points.first.lat && point.lon == points.first.lon,
  );
  return CameraFit.coordinates(
    coordinates: [for (final point in points) point.latLng],
    padding: padding,
    maxZoom: single ? singleZoom : maxZoom,
    minZoom: single ? singleZoom : 0,
  );
}

/// The area [camera] shows.
BoundingBox _areaOf(MapCamera camera) {
  final seen = camera.visibleBounds;
  final half = seen.longitudeWidth / 2;
  return BoundingBox(
    southWest: LatLng(seen.south, seen.longitudeCenter - half).coordinates,
    northEast: LatLng(seen.north, seen.longitudeCenter + half).coordinates,
  );
}

/// Asks which of [items] the user meant, as [tile] shows them: from the
/// bottom on phones, in a menu by the [marker] on wider screens. A long
/// list scrolls.
Future<T?> _chooseOne<T>(
  BuildContext context, {
  required BuildContext marker,
  required String title,
  required List<T> items,
  required Widget Function(T item, {VoidCallback? onTap}) tile,
}) {
  if (WindowSize.of(context) == WindowSize.compact) {
    return showModalBottomSheet<T>(
      context: context,
      showDragHandle: true,
      builder: (sheet) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Text(title, style: Theme.of(sheet).textTheme.titleMedium),
            ),
            for (final item in items)
              tile(item, onTap: () => Navigator.of(sheet).pop(item)),
          ],
        ),
      ),
    );
  }
  return showMenu<T>(
    context: context,
    position: _menuBy(marker),
    items: [
      PopupMenuItem(enabled: false, child: Text(title)),
      for (final item in items) PopupMenuItem(value: item, child: tile(item)),
    ],
  );
}

/// The map of a trip (F1.7, S06): the stops and the routes of the day open
/// in the list, or of every day. It follows the list (docs/DESIGN.md,
/// section 1): it frames and highlights the stop or the leg open, and a
/// marker opens its stop as its row does. It calculates nothing: it shows
/// the routes saved. Its layers show the places around, to add to a day.
class TripMap extends ConsumerStatefulWidget {
  /// Creates the map of the trip of [days], open on [day].
  const TripMap({
    required this.days,
    required this.segments,
    required this.day,
    required this.onOpenStop,
    required this.onOpenDay,
    required this.onOpenPlace,
    required this.onAddPlace,
    required this.layersMenu,
    this.destination,
    this.selectedSlot,
    this.selectedLeg,
    this.openPlace,
    this.addedHere = const {},
    this.coveredLeft = 0,
    super.key,
  });

  /// The days of the trip.
  final List<DaySummary> days;

  /// The segments of the trip, for the means of each day.
  final List<SegmentInfo> segments;

  /// The day open in the list.
  final DaySummary day;

  /// First destination of the trip with a position: the map shows it until a
  /// stop has a position, unless the user has moved the map.
  final PlaceSnapshot? destination;

  /// Stop open in the list: highlighted and framed.
  final EntityId? selectedSlot;

  /// Leg open in the list, by its two positions: highlighted and framed.
  final (EntityId, EntityId)? selectedLeg;

  /// Opens a stop of the open day, as its row does.
  final ValueChanged<DayStop> onOpenStop;

  /// Opens the day of the number given.
  final ValueChanged<int> onOpenDay;

  /// Place of a layer whose card is open.
  final MapPlace? openPlace;

  /// Opens the card of a place; with null closes it, or the details of a stop
  /// or a leg.
  final ValueChanged<MapPlace?> onOpenPlace;

  /// Adds a place to the open day or, with `askDay`, to another one.
  final Future<void> Function(PlaceSnapshot place, {required bool askDay})
  onAddPlace;

  /// The list of the layers, for who handles "back" around the map.
  final MenuController layersMenu;

  /// Stops added from this map: it does not frame the day again for them,
  /// so that the user can add more places around.
  final Set<EntityId> addedHere;

  /// Width of the map covered on the left by the details of a stop or a
  /// leg: the map frames what is beside them.
  final double coveredLeft;

  @override
  ConsumerState<TripMap> createState() => _TripMapState();
}

/// What the map shows: see [_TripMapState._content].
typedef _Content = ({
  DayOnMap open,
  List<DayOnMap> shown,
  PlaceSnapshot? destination,
});

class _TripMapState extends ConsumerState<TripMap>
    with SingleTickerProviderStateMixin, _AppMap {
  // T2: the list and the controls first, the map from the frame after,
  // framed clear of the controls just measured.
  bool _shown = false;
  bool _ready = false;
  // The days read last: shown while another day is read, so that the map
  // stays as it is.
  _Content? _last;
  bool _tripView = false;
  // What was framed last: the day, the view and how many stops; the stop or
  // the leg open. The map frames again when they change.
  Object? _framedView;
  Object? _framedSelection;
  // The destination framed last, and whether the user has moved the map since
  // it was framed whole: then a destination does not move it.
  Object? _framedDestination;
  bool _moved = false;

  final _topControls = GlobalKey();
  final _notice = GlobalKey();
  final _offlineRoom = GlobalKey();
  final _bottomLabels = GlobalKey();
  final _card = GlobalKey();

  late final MapLayers _layers = MapLayers()..addListener(_layersChanged);
  // Whether their list is open: then their message is there.
  bool _layersOpen = false;
  // Until the map stands still.
  Timer? _still;
  // The markers of the places, as shown last.
  List<PlaceGroup> _groups = const [];
  // Whether the base map is offline: back online, the places are read again.
  ValueListenable<bool>? _offline;
  // The card just opened may move the map to uncover its marker, until the
  // user moves it.
  bool _uncovers = false;

  /// How far the controls reach into the map from its top and from its
  /// bottom, the last time they were measured.
  var _reach = (top: 60.0, bottom: 0.0);

  @override
  void didUpdateWidget(TripMap oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.openPlace?.id != oldWidget.openPlace?.id) {
      _uncovers = widget.openPlace != null;
      _uncoverPlaceLater();
    }
  }

  @override
  void dispose() {
    _still?.cancel();
    _offline?.removeListener(_networkChanged);
    _layers.dispose();
    super.dispose();
  }

  void _layersChanged() => setState(() {});

  void _networkChanged() {
    if (!_offline!.value) _readPlaces();
  }

  /// The day open, and the days shown: in the trip view every day whose
  /// stops are read. With them the destination, only while no day of the trip
  /// has a stop on the map. Null until the days needed are read.
  _Content? _content() {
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
    var destination = open.stops.isEmpty ? widget.destination : null;
    if (destination != null) {
      final others = [
        for (final day in widget.days)
          if (day.id != widget.day.id) ref.watch(dayStopsProvider(day.id)),
      ];
      if (others.any((stops) => !stops.hasValue && !stops.hasError)) {
        return null;
      }
      final placed = others
          .expand((stops) => stops.value ?? const <DayStop>[])
          .any((stop) => stop.place?.coordinates != null);
      if (placed) destination = null;
    }
    return (
      open: open,
      shown: [
        for (final day in widget.days)
          if (day.id == widget.day.id) open else if (_tripView) ?dayOf(day),
      ],
      destination: destination,
    );
  }

  /// How the camera frames what [pointsToFrame] gives or, in a trip without
  /// stops on the map, its destination; null when nothing has a position.
  CameraFit? _fit(
    _Content content, {
    EntityId? stop,
    (EntityId, EntityId)? leg,
    double? zoom,
  }) {
    final destination = content.destination;
    final points = destination != null
        ? destinationToFrame(destination)
        : pointsToFrame(
            content.shown,
            open: content.open,
            trip: _tripView,
            stop: stop,
            leg: leg,
          );
    if (points.isEmpty) return null;
    return _fitPoints(
      points,
      // Around an area there are no markers to keep clear of the controls: it
      // only stays beside the details, a little inside the map.
      padding: destination == null
          ? _room()
          : EdgeInsets.fromLTRB(_coveredIn(_size.width) + 16, 16, 16, 16),
      // A stop alone keeps the zoom, unless the map is far away.
      singleZoom: destination != null
          ? 12
          : zoom == null || zoom < 12
          ? 14
          : zoom,
    );
  }

  /// The room around what the map frames: for the view and the labels at the
  /// top, the legends at the bottom, the zoom on the right. Across, if less
  /// than 120 px would be left, only a little; so down with less than [least]:
  /// that of a marker, as a phone on its side has little more.
  EdgeInsets _room({double least = 48}) {
    final covered = _coveredIn(_size.width);
    final clear = EdgeInsets.fromLTRB(
      covered + 40,
      _reach.top + 24,
      84,
      max(_reach.bottom, 24) + 24,
    );
    final across = _size.width - clear.horizontal >= 120;
    final down = _size.height - clear.vertical >= least;
    return EdgeInsets.fromLTRB(
      across ? clear.left : covered + 16,
      down ? clear.top : 16,
      across ? clear.right : 16,
      down ? clear.bottom : 16,
    );
  }

  /// The width the details cover on the left of a map [width] wide; none
  /// when they cover nearly all of it: the map and its controls ignore them.
  double _coveredIn(double width) =>
      width - widget.coveredLeft >= 240 ? widget.coveredLeft : 0;

  /// Measures [_reach], once the controls are laid out: with large text
  /// they grow. The room of "Offline" counts also while it does not show:
  /// what the map frames is the same when it comes and goes.
  void _measureControls() {
    final (top, bottom) = (_rectOf(_topControls), _rectOf(_bottomLabels));
    double heightOf(GlobalKey key) => _rectOf(key)?.height ?? 0;
    _reach = (
      top:
          (top?.bottom ?? 0) +
          max(0, heightOf(_offlineRoom) - heightOf(_notice)),
      bottom: bottom == null || bottom.isEmpty ? 0 : _size.height - bottom.top,
    );
  }

  /// Where the widget of [key] is on the map; null if it is not there.
  Rect? _rectOf(GlobalKey key) => switch ((
    context.findRenderObject(),
    key.currentContext?.findRenderObject(),
  )) {
    (final RenderBox map, final RenderBox box) when box.hasSize =>
      MatrixUtils.transformRect(
        box.getTransformTo(map),
        Offset.zero & box.size,
      ),
    _ => null,
  };

  /// Frames what is open in the list when it changed since the last time;
  /// otherwise the whole day or trip, when the day, the view or the stops
  /// changed. A destination only while the user has not moved the map.
  void _frameIfChanged(_Content content, {bool animate = true}) {
    if (!mounted || !_ready) return;
    final (:shown, :destination, open: _) = content;
    // The trip once every day is read: one move, not two.
    if (_tripView && shown.length < widget.days.length) return;
    _measureControls();
    final view = (
      widget.day.id,
      _tripView,
      shown
          .expand((day) => day.stops)
          .where((stop) => !widget.addedHere.contains(stop.stop.slotId))
          .length,
    );
    final selection = (
      widget.selectedSlot,
      widget.selectedLeg,
      widget.coveredLeft,
    );
    final selects = widget.selectedSlot != null || widget.selectedLeg != null;
    final newSelection = selection != _framedSelection && selects;
    final towards = switch (destination) {
      PlaceSnapshot(coordinates: final at?, :final extentKm) => (
        at.lat,
        at.lon,
        extentKm,
      ),
      _ => null,
    };
    final newDestination = towards != null && towards != _framedDestination;
    if ((newSelection || view != _framedView || newDestination) &&
        !(destination != null && _moved)) {
      _frameContent(
        stop: newSelection ? widget.selectedSlot : null,
        leg: newSelection ? widget.selectedLeg : null,
        zoom: _controller.camera.zoom,
        animate: animate,
      );
    }
    _framedView = view;
    _framedSelection = selection;
    _framedDestination = towards;
  }

  @override
  void _moveTo(MapCamera target) {
    _moved = true;
    super._moveTo(target);
  }

  /// Frames the whole day, or the trip, whatever is open in the list.
  void _frameAll() {
    _moved = false;
    _frameContent();
  }

  /// Frames [stop] or [leg], or the whole day or trip without them.
  void _frameContent({
    EntityId? stop,
    (EntityId, EntityId)? leg,
    double? zoom,
    bool animate = true,
  }) => _frame(() {
    _measureControls();
    return switch (_last) {
      final content? => _fit(content, stop: stop, leg: leg, zoom: zoom),
      null => null,
    };
  }, animate: animate);

  Future<void> _tapGroup(MarkerGroup group, BuildContext marker) async {
    final l10n = AppLocalizations.of(context);
    final stops = group.stops;
    final chosen = stops.length == 1
        ? stops.single
        : await _chooseOne(
            context,
            marker: marker,
            title: l10n.mapChooseStop,
            items: stops,
            tile: (stop, {onTap}) => ListTile(
              key: Key('mapChoose-${stop.stop.slotId.value}'),
              leading: _Badge(
                text: stop.openDay ? '${stop.number}' : null,
                openDay: stop.openDay,
              ),
              title: Text(stop.stop.name),
              subtitle: stop.openDay
                  ? null
                  : Text(l10n.dayNumber(stop.dayIndex)),
              onTap: onTap,
            ),
          );
    if (chosen == null || !mounted) return;
    if (chosen.openDay) {
      widget.onOpenStop(chosen.stop);
    } else {
      widget.onOpenDay(chosen.dayIndex);
    }
  }

  void _toggleLayer(PoiLayer layer) {
    final first = _layers.on.isEmpty;
    _layers.toggle(layer);
    if (first) _readPlaces();
    // The card of a place goes with its layer.
    if (widget.openPlace case final place?
        when !_layers.on.contains(place.kind.layer)) {
      widget.onOpenPlace(null);
    }
  }

  /// The places are read only once the map stands still.
  void _onEvent(MapEvent event) {
    if (event is! MapEventWithMove) return;
    if (_byUser(event)) {
      _uncovers = false;
      _moved = true;
    }
    if (_layers.on.isEmpty) return;
    _still?.cancel();
    _still = Timer(const Duration(milliseconds: 300), _readPlaces);
  }

  /// Reads the places in view, if a layer is on.
  void _readPlaces() {
    if (!mounted || !_ready) return;
    final poi = ref.read(poiProvider).value;
    if (poi == null) return;
    final camera = _controller.camera;
    unawaited(
      _layers.read(
        poi,
        _areaOf(camera),
        zoom: camera.zoom,
        language: Localizations.localeOf(context).languageCode,
      ),
    );
  }

  /// Zooms in where the map is, just enough for the places to show.
  void _zoomToPlaces() {
    final poi = ref.read(poiProvider).value;
    if (poi == null) return;
    final camera = _controller.camera;
    var zoom = max(camera.zoom, poi.minimumZoom.toDouble());
    while (zoom < _maxZoom &&
        !poi.covers(_areaOf(camera.withPosition(zoom: zoom)))) {
      zoom++;
    }
    _moveTo(camera.withPosition(zoom: camera.clampZoom(zoom)));
  }

  /// Opens the place of a marker. When it stands for several, asks which one
  /// or, if they are more than [_mostChoices], zooms in; it asks also then
  /// if zooming in would not part them.
  Future<void> _tapPlaces(PlaceGroup group, BuildContext marker) async {
    final l10n = AppLocalizations.of(context);
    final places = group.places;
    if (places.length > _mostChoices) {
      _measureControls();
      final camera = _controller.camera;
      final closer = _fitPoints(
        [for (final place in places) place.coordinates],
        // More than the places of a marker take, so that it zooms in.
        padding: _room(least: 120),
        maxZoom: _maxZoom,
      ).fit(camera);
      if (closer.zoom > camera.zoom &&
          groupPlaces(places, zoom: closer.zoom).length > 1) {
        return _moveTo(closer);
      }
    }
    final chosen = places.length == 1
        ? places.single
        : await _chooseOne(
            context,
            marker: marker,
            title: l10n.mapChoosePlace,
            items: [...places]
              ..sort(
                (a, b) => placeName(
                  l10n,
                  a,
                ).toLowerCase().compareTo(placeName(l10n, b).toLowerCase()),
              ),
            tile: (place, {onTap}) => Consumer(
              builder: (context, ref, _) => ListTile(
                key: Key('mapChoose-${place.id}'),
                leading: Icon(placeIcon(place.kind.tag)),
                title: Text(placeName(l10n, place)),
                subtitle: switch (placeDetail(ref, l10n, place)) {
                  final detail? => Text(detail),
                  null => null,
                },
                onTap: onTap,
              ),
            ),
          );
    if (chosen != null && mounted) widget.onOpenPlace(chosen);
  }

  /// Most places in the list of a marker, unless zooming in cannot part them.
  static const int _mostChoices = 8;

  /// The markers of the places of the layers. A place that is already one of
  /// the [stops] on the map shows only as a stop.
  List<PlaceGroup> _placeGroups(List<MapStop> stops) {
    final already = {for (final stop in stops) ?stop.stop.place?.osmId};
    return groupPlaces(
      _layers.places.where((place) => !already.contains(place.osmId)),
      zoom: _layers.zoom,
    );
  }

  /// Moves the map just enough to show the marker of the open place, if its
  /// card covers it: once the card is laid out.
  void _uncoverPlaceLater() =>
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final (card, place) = (_rectOf(_card), widget.openPlace);
        if (!mounted || !_uncovers || card == null || place == null) return;
        final camera = _controller.camera;
        final shown = _groups.where(
          (group) => group.places.any((other) => other.id == place.id),
        );
        final marker = Rect.fromCenter(
          center: camera.latLngToScreenOffset(
            (shown.firstOrNull?.places.first ?? place).coordinates.latLng,
          ),
          width: 48,
          height: 48,
        );
        if (!card.overlaps(marker)) return;
        final up = Offset(0, marker.bottom + 8 - card.top);
        // Not a move of the user.
        _go(
          camera.withPosition(
            center: camera.unprojectAtZoom(
              camera.projectAtZoom(camera.center) + up,
            ),
          ),
        );
      });

  /// What the layers say about the area; null when they say nothing.
  Widget? _layersNotice() => switch (_layers.notice) {
    final notice? => LayersNoticeLabel(
      notice,
      onZoomIn: _zoomToPlaces,
      onRetry: _readPlaces,
    ),
    null => null,
  };

  /// What the layers say, on the map. Without network the label above already
  /// says why some places are missing.
  Widget _noticeOnMap(ValueListenable<bool> offline) => ValueListenableBuilder(
    valueListenable: offline,
    builder: (context, offline, _) => switch (_layersNotice()) {
      final notice?
          when !(offline && _layers.notice == LayersNotice.incomplete) =>
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: _Floating(child: notice),
        ),
      _ => const SizedBox.shrink(),
    },
  );

  /// The card of [place], at most half as high as the map and clear of the
  /// controls. It grows when the opening hours come.
  Widget _placeCard(MapPlace place) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: ConstrainedBox(
      constraints: BoxConstraints(
        maxWidth: 420,
        maxHeight: min(
          _size.height / 2,
          max(160, _size.height - _reach.top - _reach.bottom - 16),
        ),
      ),
      child: NotificationListener<SizeChangedLayoutNotification>(
        onNotification: (_) {
          _uncoverPlaceLater();
          return true;
        },
        child: SizeChangedLayoutNotifier(
          child: _Floating(
            key: _card,
            child: PlaceCard(
              key: ValueKey(place.id),
              place: place,
              dayIndex: widget.day.index,
              otherDays: widget.days.length > 1,
              onAdd: widget.onAddPlace,
              onClose: () => widget.onOpenPlace(null),
            ),
          ),
        ),
      ),
    ),
  );

  List<Polyline> _polylines(List<MapLine> lines) {
    bool isSelected(MapLine line) =>
        line.openDay && (line.from, line.to) == widget.selectedLeg;
    return [
      for (final line in lines)
        if (!line.openDay) _polyline(context, line),
      if (!_tripView)
        for (final line in lines)
          if (isSelected(line))
            for (final other in line.alternatives)
              _alternative(context, other.points),
      for (final line in lines)
        if (line.openDay && !isSelected(line)) _polyline(context, line),
      for (final line in lines)
        if (isSelected(line)) _polyline(context, line, selected: true),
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
    final (:open, :shown, :destination) = content;
    final look = _look;
    final base = ref.watch(baseMapProvider(look));
    // The places are in the tiles of the base map: they are read when it
    // comes, also with "Try again".
    ref
      ..watch(poiProvider)
      ..listen(baseMapProvider(look), (_, base) {
        if (base.hasValue) _readPlaces();
      });
    if (base.value?.offline case final offline when offline != _offline) {
      _offline?.removeListener(_networkChanged);
      _offline = offline?..addListener(_networkChanged);
    }
    final stops = [for (final day in shown) ...day.stops];
    final lines = [for (final day in shown) ...day.lines];
    _groups = _placeGroups(stops);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (!_shown) {
        _measureControls();
        setState(() => _shown = true);
      } else if (fresh != null) {
        _frameIfChanged(content);
      }
    });

    return Semantics(
      container: true,
      explicitChildNodes: true,
      label: _tripView
          ? l10n.mapTripLabel(stops.length)
          : l10n.mapDayLabel(widget.day.index, open.stops.length),
      child: CallbackShortcuts(
        bindings: _keys,
        child: LayoutBuilder(
          builder: (context, constraints) {
            _size = constraints.biggest;
            final covered = _coveredIn(_size.width);
            final first = _size.isEmpty
                ? null
                : _fit(
                    content,
                    stop: widget.selectedSlot,
                    leg: widget.selectedLeg,
                  )?.fit(_cameraOf(_size));
            return Stack(
              children: [
                if (!_shown)
                  SizedBox.expand(child: ColoredBox(color: background))
                else
                  FlutterMap(
                    mapController: _controller,
                    options: _options(
                      first: first,
                      onMapReady: () {
                        _ready = true;
                        _framedView = null;
                        // Settles on the controls just measured, unseen.
                        _frameIfChanged(content, animate: false);
                      },
                      // Closes what is open over the map: the card of a
                      // place, or the details of a stop or a leg.
                      onTap:
                          widget.openPlace == null &&
                              widget.selectedSlot == null &&
                              widget.selectedLeg == null
                          ? null
                          : (_, _) => widget.onOpenPlace(null),
                      onEvent: _onEvent,
                    ),
                    children: [
                      ?base.value?.layer,
                      PolylineLayer(polylines: _polylines(lines)),
                      if (destination?.coordinates != null)
                        _DestinationMarker(destination!),
                      if (_groups.isNotEmpty)
                        _FromZoom(
                          placesZoom.toDouble(),
                          child: _PlaceMarkers(
                            groups: _groups,
                            open: widget.openPlace?.id,
                            onTap: _tapPlaces,
                          ),
                        ),
                      _Markers(
                        stops: stops,
                        selected: widget.selectedSlot,
                        onTap: _tapGroup,
                      ),
                      if (base.value case final base?)
                        _Credits(base.attribution),
                    ],
                  ),
                Positioned(
                  left: covered + 12,
                  right: 72,
                  bottom: _aboveCredits(context),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (widget.openPlace case final place?) _placeCard(place),
                      Column(
                        key: _bottomLabels,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (open.lines.any((line) => !line.route))
                            const _StraightLegend(),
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
                    ],
                  ),
                ),
                // Over the labels: with large text they may meet.
                Positioned(
                  top: 12,
                  left: covered + 12,
                  right: 12,
                  child: Column(
                    key: _topControls,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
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
                          _Floating(
                            child: LayersButton(
                              menu: widget.layersMenu,
                              on: _layers.on,
                              onToggle: _toggleLayer,
                              onOpen: (open) =>
                                  setState(() => _layersOpen = open),
                              notice: base.hasValue ? _layersNotice() : null,
                            ),
                          ),
                        ],
                      ),
                      KeyedSubtree(
                        key: _notice,
                        child: _baseNotice(base, look: look, gap: 8),
                      ),
                      if (base.value case final base? when !_layersOpen)
                        _noticeOnMap(base.offline),
                      // Never seen: only measured.
                      Offstage(
                        child: Padding(
                          key: _offlineRoom,
                          padding: const EdgeInsets.only(top: 8),
                          child: const _OfflineLabel(),
                        ),
                      ),
                    ],
                  ),
                ),
                Positioned(
                  right: 12,
                  bottom: _aboveCredits(context) + 8,
                  child: _buttons(
                    frameLabel: _tripView
                        ? l10n.mapFrameTrip
                        : l10n.mapFrameDay,
                    frame: _frameAll,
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

/// Its [child] only from [zoom] up: when the user zooms out, the markers of
/// the places would pile up before the map stands still.
class _FromZoom extends StatelessWidget {
  const _FromZoom(this.zoom, {required this.child});

  final double zoom;
  final Widget child;

  @override
  Widget build(BuildContext context) =>
      MapCamera.of(context).zoom < zoom ? const SizedBox.shrink() : child;
}

/// The marker of the destination of a trip without a stop on the map: its
/// name at the centre of the area (F1.7). In the colours of the app, unlike
/// the stops. It does nothing: what is under it gets the taps.
class _DestinationMarker extends StatelessWidget {
  const _DestinationMarker(this.destination);

  /// The destination: it has a position.
  final PlaceSnapshot destination;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return IgnorePointer(
      child: MarkerLayer(
        markers: [
          Marker(
            point: destination.coordinates!.latLng,
            // At most what the details leave free on the narrowest map, and
            // room for two lines of very large text.
            width: 208,
            height: 160,
            child: Center(
              child: Semantics(
                container: true,
                label: AppLocalizations.of(context)
                    .mapDestinationLabel(destination.name),
                child: ExcludeSemantics(
                  child: _Floating(
                    key: const Key('mapDestination'),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(8, 6, 12, 6),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        spacing: 6,
                        children: [
                          Icon(
                            Icons.place_rounded,
                            size: 20,
                            color: theme.colorScheme.primary,
                          ),
                          Flexible(
                            child: Text(
                              destination.name,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.labelLarge,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The markers of the places of the layers, under those of the stops (F1.7).
/// They are built when the places or their groups change: while the map moves
/// it only carries them along.
class _PlaceMarkers extends StatelessWidget {
  const _PlaceMarkers({
    required this.groups,
    required this.open,
    required this.onTap,
  });

  final List<PlaceGroup> groups;

  /// The place whose card is open.
  final String? open;
  final void Function(PlaceGroup group, BuildContext marker) onTap;

  @override
  Widget build(BuildContext context) => MarkerLayer(
    markers: [
      for (final group in groups)
        Marker(
          key: ValueKey(group.places.first.id),
          point: group.places.first.coordinates.latLng,
          width: 112,
          height: 64,
          child: _PlaceButton(
            group: group,
            selected: group.places.any((place) => place.id == open),
            onTap: onTap,
          ),
        ),
    ],
  );
}

/// The marker of a place of a layer: a square with the icon of its kind, in
/// neutral colours so that the stops stand out; for several places close to
/// each other, how many and the icon of their layer if they share it. Its
/// touch area is at least 48 by 48.
class _PlaceButton extends ConsumerWidget {
  const _PlaceButton({
    required this.group,
    required this.selected,
    required this.onTap,
  });

  final PlaceGroup group;
  final bool selected;
  final void Function(PlaceGroup group, BuildContext marker) onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final colors = Theme.of(context).colorScheme;
    final places = group.places;
    final first = places.first;
    final alone = places.length == 1;
    final layer = group.layer;
    final icon = alone
        ? placeIcon(first.kind.tag)
        : layer == null
        ? null
        : layerIcon(layer);
    final color = selected ? colors.onPrimary : colors.onSurfaceVariant;
    return Center(
      child: Semantics(
        container: true,
        button: true,
        selected: selected,
        label: alone
            ? switch (placeDetail(ref, l10n, first)) {
                final detail? => l10n.mapPlaceLabel(
                  placeName(l10n, first),
                  detail,
                ),
                null => placeName(l10n, first),
              }
            : l10n.mapPlaceGroupLabel(
                places.length,
                {
                  for (final place in places)
                    l10n.mapLayer(place.kind.layer.name),
                }.join(', '),
              ),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            key: Key(alone ? 'mapPlace-${first.id}' : 'mapPlaces-${first.id}'),
            customBorder: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(AppTheme.radiusMedium),
            ),
            onTap: () => onTap(group, context),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
              child: ExcludeSemantics(
                child: Center(
                  widthFactor: 1,
                  heightFactor: 1,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: selected ? colors.primary : colors.surface,
                      borderRadius: BorderRadius.circular(AppTheme.radiusSmall),
                      border: Border.all(color: colors.outline),
                    ),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(
                        minWidth: 28,
                        minHeight: 28,
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 5),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          mainAxisAlignment: MainAxisAlignment.center,
                          spacing: 3,
                          children: [
                            if (icon != null)
                              Icon(icon, size: 18, color: color),
                            if (!alone)
                              Text(
                                '${places.length}',
                                style: Theme.of(context).textTheme.labelMedium
                                    ?.copyWith(
                                      fontWeight: FontWeight.w700,
                                      color: color,
                                    ),
                              ),
                          ],
                        ),
                      ),
                    ),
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

/// What is dragged on the map of a route and where it is: a waypoint, one of
/// a list, or the handle of a section, by its index.
typedef _Dragged = ({List<Coordinates> of, bool handle, int index, LatLng at});

/// The map of the screen that edits the route of a leg (S07, F1.5): the
/// route, its two stops and its waypoints, over the routes of the other plans
/// of the leg (F1.6).
///
/// A waypoint, or the handle in the middle of a section of the route, is
/// dragged. For who cannot drag (WCAG 2.5.7), a tap on the map offers "Go
/// through here", and the crosshair at its centre "Add point here", with the
/// keyboard too. A waypoint tapped opens its menu, to remove it. The map
/// changes nothing by itself: it says what the user asked for.
class EditRouteMap extends ConsumerStatefulWidget {
  /// Creates the map of the route of [leg].
  const EditRouteMap({
    required this.leg,
    required this.segment,
    required this.number,
    required this.step,
    required this.canAdd,
    required this.calculating,
    required this.tapped,
    required this.onTapped,
    required this.onAdd,
    required this.onMove,
    required this.onRemove,
    super.key,
  });

  /// The leg: both its stops have a position.
  final DayLeg leg;

  /// Segment of the day of the leg.
  final SegmentInfo segment;

  /// Number of its first stop in the day, from 1.
  final int number;

  /// The route as the user left it: its waypoints, and its way once known.
  final RouteStep step;

  /// True while another waypoint can be added.
  final bool canAdd;

  /// True while the route of [step] is being calculated.
  final bool calculating;

  /// Where "Go through here" is offered; null for nowhere.
  final Coordinates? tapped;

  /// Offers "Go through here" at a point, or no longer with null.
  final ValueChanged<Coordinates?> onTapped;

  /// Adds a waypoint, in its place among the others.
  final void Function(int index, Coordinates point) onAdd;

  /// Moves a waypoint.
  final void Function(int index, Coordinates point) onMove;

  /// Removes a waypoint.
  final ValueChanged<int> onRemove;

  @override
  ConsumerState<EditRouteMap> createState() => _EditRouteMapState();
}

class _EditRouteMapState extends ConsumerState<EditRouteMap>
    with SingleTickerProviderStateMixin, _AppMap {
  // Read once per step: a route has thousands of points.
  late List<Coordinates> _line;
  late List<Coordinates> _middles;
  // The routes of the other plans of the leg (F1.6), as when it opened.
  late final _others = [
    for (final route in widget.leg.alternativeRoutes(widget.segment))
      route.points,
  ];
  late final MapCamera _first = _fit().fit(_cameraOf(_size));

  // The point under a finger or the mouse: one at a time. It becomes
  // [_dragged] once it moves; released before, it was a tap.
  ({
    int pointer,
    List<Coordinates> of,
    bool handle,
    int index,
    Offset down,
    Offset fromCentre,
    BuildContext marker,
  })?
  _held;
  final _dragged = ValueNotifier<_Dragged?>(null);

  /// The two stops, with the waypoints between them.
  List<Coordinates> get _stations => [
    widget.leg.from.place!.coordinates!,
    ...widget.step.waypoints,
    widget.leg.to.place!.coordinates!,
  ];

  @override
  void initState() {
    super.initState();
    _readStep();
  }

  @override
  void didUpdateWidget(EditRouteMap old) {
    super.didUpdateWidget(old);
    if (!identical(widget.step, old.step)) _readStep();
  }

  @override
  void dispose() {
    _dragged.dispose();
    super.dispose();
  }

  void _readStep() {
    _line = widget.step.route?.points ?? _stations;
    _middles = sectionMiddles(_line, widget.step.waypoints);
  }

  CameraFit _fit() {
    // Clear of the labels at the top, of "Add point here" at the bottom and
    // of the zoom on the right, when there is room.
    const clear = EdgeInsets.fromLTRB(40, 60, 84, 96);
    final roomy =
        _size.width - clear.horizontal >= 120 &&
        _size.height - clear.vertical >= 120;
    return _fitPoints([
      ..._stations,
      ..._line,
    ], padding: roomy ? clear : const EdgeInsets.all(16));
  }

  void _addAt(Coordinates point) =>
      widget.onAdd(waypointIndex(_line, widget.step.waypoints, point), point);

  void _hold(
    PointerDownEvent event,
    BuildContext marker, {
    required bool handle,
    required int index,
  }) {
    if (_held != null || event.buttons != kPrimaryButton) return;
    final box = marker.findRenderObject()! as RenderBox;
    _held = (
      pointer: event.pointer,
      of: widget.step.waypoints,
      handle: handle,
      index: index,
      down: event.position,
      fromCentre:
          event.position - box.localToGlobal(box.size.center(Offset.zero)),
      marker: marker,
    );
  }

  void _drag(PointerMoveEvent event) {
    final held = _held;
    if (!mounted || held == null || event.pointer != held.pointer) return;
    // The waypoints changed under the finger, with "Undo": it lets go.
    if (!identical(held.of, widget.step.waypoints)) return;
    if (_dragged.value == null) {
      final slop = max(computeHitSlop(event.kind, null), 4);
      if ((event.position - held.down).distance <= slop) return;
      if (widget.tapped != null) widget.onTapped(null);
    }
    final map = context.findRenderObject()! as RenderBox;
    final at = map.globalToLocal(event.position - held.fromCentre);
    _dragged.value = (
      of: held.of,
      handle: held.handle,
      index: held.index,
      // Never out of the map, where nobody could take it again.
      at: _controller.camera.screenOffsetToLatLng(
        Offset(
          at.dx.clamp(0.0, map.size.width),
          at.dy.clamp(0.0, map.size.height),
        ),
      ),
    );
  }

  void _release(PointerEvent event) {
    final held = _held;
    if (!mounted || held == null || event.pointer != held.pointer) return;
    final dragged = _dragged.value;
    _held = null;
    _dragged.value = null;
    if (event is PointerCancelEvent ||
        !identical(held.of, widget.step.waypoints)) {
      return;
    }
    switch ((dragged, held.handle)) {
      case (null, true):
        // As a tap on the route there.
        widget.onTapped(_middles[held.index]);
      case (null, false):
        if (held.marker.mounted) unawaited(_openMenu(held.index, held.marker));
      case (final dragged?, true):
        widget.onAdd(held.index, dragged.at.coordinates);
      case (final dragged?, false):
        widget.onMove(held.index, dragged.at.coordinates);
    }
  }

  Future<void> _openMenu(int index, BuildContext marker) async {
    final of = widget.step.waypoints;
    final remove = await showMenu<bool>(
      context: context,
      position: _menuBy(marker),
      items: [
        PopupMenuItem(
          key: const Key('editRouteRemoveWaypoint'),
          value: true,
          child: Text(AppLocalizations.of(context).editRouteRemoveWaypoint),
        ),
      ],
    );
    // The waypoints can change under the menu, when the saved route does.
    if ((remove ?? false) && mounted && identical(of, widget.step.waypoints)) {
      widget.onRemove(index);
    }
  }

  /// A point of the map that can be dragged, with a touch area of 48 by 48.
  Marker _grip(
    MapCamera camera, {
    required bool handle,
    required int index,
    required LatLng at,
    required Widget Function(BuildContext marker) child,
  }) => Marker(
    key: _markerKey(camera, '$handle-$index'),
    point: at,
    width: 48,
    height: 48,
    child: Builder(
      builder: (marker) => Listener(
        onPointerDown: (event) =>
            _hold(event, marker, handle: handle, index: index),
        onPointerMove: _drag,
        onPointerUp: _release,
        onPointerCancel: _release,
        // Takes the pointer from the map as soon as it goes down: the map
        // would move, as its own recognizers win over those of its markers.
        child: RawGestureDetector(
          behavior: HitTestBehavior.opaque,
          gestures: {
            EagerGestureRecognizer:
                GestureRecognizerFactoryWithHandlers<EagerGestureRecognizer>(
                  EagerGestureRecognizer.new,
                  (_) {},
                ),
          },
          child: child(marker),
        ),
      ),
    ),
  );

  /// The stops, the waypoints and the handles, with what is dragged where
  /// the finger is.
  Widget _points(BuildContext context, _Dragged? dragged, Widget? _) {
    final l10n = AppLocalizations.of(context);
    final camera = MapCamera.of(context);
    final waypoints = widget.step.waypoints;
    final stations = _stations;
    final drag = identical(dragged?.of, waypoints) ? dragged : null;
    LatLng? draggedTo({required bool handle, required int index}) =>
        drag != null && drag.handle == handle && drag.index == index
        ? drag.at
        : null;
    Offset onScreen(Coordinates point) =>
        camera.latLngToScreenOffset(point.latLng);
    final taken = [for (final point in stations) onScreen(point)];
    // A handle over a stop or a waypoint would only be in the way.
    bool crowded(Coordinates middle) =>
        taken.any((other) => (other - onScreen(middle)).distance < 32);

    Marker stop(int number, DayStop stop) => Marker(
      key: _markerKey(camera, 'stop-$number'),
      point: stop.place!.coordinates!.latLng,
      width: _badgeRoom.width,
      height: _badgeRoom.height,
      child: Semantics(
        container: true,
        label: l10n.mapStopLabel(number, stop.name),
        excludeSemantics: true,
        child: Center(child: _Badge(text: '$number', openDay: true)),
      ),
    );

    return Stack(
      fit: StackFit.expand,
      children: [
        if (drag != null)
          PolylineLayer(
            polylines: [
              _polyline(
                context,
                _lineThrough([
                  stations[drag.index],
                  drag.at.coordinates,
                  stations[drag.index + (drag.handle ? 1 : 2)],
                ], route: false),
              ),
            ],
          ),
        // Not for screen readers: "Add point here" does the same.
        ExcludeSemantics(
          child: MarkerLayer(
            markers: [
              for (final (index, middle) in _middles.indexed)
                if (draggedTo(handle: true, index: index) case final at?)
                  _grip(
                    camera,
                    handle: true,
                    index: index,
                    at: at,
                    child: (_) => const _RoutePoint.dragged(),
                  )
                else if (widget.canAdd && !crowded(middle))
                  _grip(
                    camera,
                    handle: true,
                    index: index,
                    at: middle.latLng,
                    child: (_) => MouseRegion(
                      key: Key('editRouteHandle-$index'),
                      cursor: SystemMouseCursors.grab,
                      child: const _RoutePoint.handle(),
                    ),
                  ),
            ],
          ),
        ),
        IgnorePointer(
          child: MarkerLayer(
            markers: [
              stop(widget.number, widget.leg.from),
              stop(widget.number + 1, widget.leg.to),
            ],
          ),
        ),
        MarkerLayer(
          markers: [
            for (final (index, waypoint) in waypoints.indexed)
              _grip(
                camera,
                handle: false,
                index: index,
                at: draggedTo(handle: false, index: index) ?? waypoint.latLng,
                child: (marker) => Semantics(
                  container: true,
                  button: true,
                  label: l10n.editRouteWaypoint(index + 1, waypoints.length),
                  child: Material(
                    type: MaterialType.transparency,
                    // Pointers go to the grip around it; the keyboard here.
                    child: InkWell(
                      key: Key('editRouteWaypoint-$index'),
                      customBorder: const CircleBorder(),
                      mouseCursor: SystemMouseCursors.grab,
                      onTap: () => _openMenu(index, marker),
                      child: draggedTo(handle: false, index: index) == null
                          ? const _RoutePoint()
                          : const _RoutePoint.dragged(),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }

  MapLine _lineThrough(List<Coordinates> points, {required bool route}) =>
      MapLine(
        from: widget.leg.from.slotId,
        to: widget.leg.to.slotId,
        points: points,
        route: route,
        openDay: true,
      );

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final look = _look;
    final base = ref.watch(baseMapProvider(look));
    final onRoads = widget.step.route != null;
    return Semantics(
      container: true,
      explicitChildNodes: true,
      label: l10n.editRouteMapLabel(widget.leg.from.name, widget.leg.to.name),
      child: CallbackShortcuts(
        bindings: _keys,
        child: LayoutBuilder(
          builder: (context, constraints) {
            _size = constraints.biggest;
            if (_framedSize == null && !_size.isEmpty) {
              // As it opens.
              _framed = _fit;
              _framedSize = _size;
            }
            return FlutterMap(
              mapController: _controller,
              options: _options(
                first: _size.isEmpty ? null : _first,
                onTap: (_, at) {
                  if (widget.canAdd) widget.onTapped(at.coordinates);
                },
              ),
              // The controls too are inside the map: with one of them
              // focused, the arrows still move it.
              children: [
                ?base.value?.layer,
                PolylineLayer(
                  polylines: [
                    for (final other in _others) _alternative(context, other),
                    _polyline(
                      context,
                      _lineThrough(_line, route: onRoads),
                      selected: true,
                    ),
                  ],
                ),
                ValueListenableBuilder(
                  valueListenable: _dragged,
                  builder: _points,
                ),
                IgnorePointer(
                  child: Center(
                    child: Icon(
                      Icons.location_searching_rounded,
                      key: const Key('editRouteCrosshair'),
                      size: 32,
                      color: theme.colorScheme.onSurface,
                      shadows: [
                        for (final _ in [1, 2, 3])
                          Shadow(
                            color: theme.colorScheme.surface,
                            blurRadius: 4,
                          ),
                      ],
                    ),
                  ),
                ),
                Align(
                  alignment: Alignment.topLeft,
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 8,
                      children: [
                        _baseNotice(base, look: look),
                        if (!onRoads && !widget.calculating)
                          const _StraightLegend(),
                      ],
                    ),
                  ),
                ),
                Align(
                  alignment: Alignment.bottomCenter,
                  child: Padding(
                    // Under the crosshair where there is room; on phones
                    // clear of the zoom.
                    padding: EdgeInsets.fromLTRB(
                      _size.width < 480 ? 12 : 72,
                      0,
                      72,
                      _aboveCredits(context),
                    ),
                    child: _Floating(
                      child: widget.canAdd
                          ? TextButton.icon(
                              key: const Key('editRouteAddHere'),
                              onPressed: () =>
                                  _addAt(_controller.camera.center.coordinates),
                              icon: const Icon(Icons.add_location_alt_outlined),
                              label: Text(l10n.editRouteAddHere),
                            )
                          : Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 8,
                              ),
                              child: Text(
                                l10n.editRouteMaxWaypoints(maxWaypoints),
                                key: const Key('editRouteMaxWaypoints'),
                                style: theme.textTheme.labelMedium,
                              ),
                            ),
                    ),
                  ),
                ),
                Align(
                  alignment: Alignment.bottomRight,
                  child: Padding(
                    padding: EdgeInsets.only(
                      right: 12,
                      bottom: _aboveCredits(context) + 8,
                    ),
                    child: _buttons(
                      frameLabel: l10n.mapFrameRoute,
                      frame: () => _frame(_fit),
                    ),
                  ),
                ),
                if (base.value case final base?) _Credits(base.attribution),
                if (widget.tapped case final at?)
                  _PassHere(
                    at: at.latLng,
                    onPass: () => _addAt(at),
                    onClose: () => widget.onTapped(null),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// A waypoint on the map: a white circle with the edge in the colour of the
/// route (docs/DESIGN.md, section 6). The handle of a section is smaller and
/// lighter; what is dragged is bigger.
class _RoutePoint extends StatelessWidget {
  const _RoutePoint() : size = 22, opacity = 1;
  const _RoutePoint.handle() : size = 16, opacity = 0.75;
  const _RoutePoint.dragged() : size = 28, opacity = 1;

  final double size;
  final double opacity;

  @override
  Widget build(BuildContext context) => Center(
    child: Container(
      width: size,
      height: size,
      decoration: ShapeDecoration(
        color: Colors.white.withValues(alpha: opacity),
        shape: CircleBorder(
          side: BorderSide(
            color: ItinereaColors.of(context).route.withValues(alpha: opacity),
            width: 4,
          ),
        ),
        // Through a lighter point the shadow would show.
        shadows: opacity < 1 ? null : kElevationToShadow[2],
      ),
    ),
  );
}

/// "Go through here", next to the point of the map the user tapped: the
/// waypoint is added only by its button.
class _PassHere extends StatelessWidget {
  const _PassHere({
    required this.at,
    required this.onPass,
    required this.onClose,
  });

  final LatLng at;
  final VoidCallback onPass;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final camera = MapCamera.of(context);
    // On the copy of the world in the middle of the map.
    final world = camera.getWorldWidthAtZoom();
    final there = camera.latLngToScreenOffset(at);
    final point = there.translate(
      -world * ((there.dx - camera.size.width / 2) / world).round(),
      0,
    );
    if (!(Offset.zero & camera.size).contains(point)) {
      return const SizedBox.shrink();
    }
    return Stack(
      fit: StackFit.expand,
      children: [
        // Light, as a handle: it is not a waypoint yet.
        Positioned(
          left: point.dx - 8,
          top: point.dy - 8,
          child: const IgnorePointer(child: _RoutePoint.handle()),
        ),
        CustomSingleChildLayout(
          delegate: _ByPoint(point),
          child: _Floating(
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(
                  child: TextButton.icon(
                    key: const Key('editRoutePassHere'),
                    onPressed: onPass,
                    icon: const Icon(Icons.add_location_alt_outlined),
                    label: Text(l10n.editRoutePassHere),
                  ),
                ),
                IconButton(
                  key: const Key('editRoutePassHereClose'),
                  tooltip: l10n.actionClose,
                  onPressed: onClose,
                  icon: const Icon(Icons.close_rounded),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// Places its child over a point of the map, or under it near the top, and
/// always inside the map.
class _ByPoint extends SingleChildLayoutDelegate {
  const _ByPoint(this.point);

  static const double _margin = 8;
  static const double _gap = 18;

  final Offset point;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      constraints.loosen().deflate(const EdgeInsets.all(_margin));

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    final over = point.dy - _gap - childSize.height;
    return Offset(
      (point.dx - childSize.width / 2).clamp(
        _margin,
        size.width - childSize.width - _margin,
      ),
      over >= _margin
          ? over
          : min(point.dy + _gap, size.height - childSize.height - _margin),
    );
  }

  @override
  bool shouldRelayout(_ByPoint old) => old.point != point;
}

/// [line] as the map draws it: along the roads or straight and dashed, in
/// the colour of the route for the open day, and stronger if [selected].
Polyline _polyline(
  BuildContext context,
  MapLine line, {
  bool selected = false,
}) {
  final theme = Theme.of(context);
  final strong = selected || (line.openDay && line.route);
  return Polyline(
    points: [for (final point in line.points) point.latLng],
    color: strong
        ? ItinereaColors.of(context).route
        : theme.colorScheme.outline,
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

/// The route of a plan not in use along [points] (F1.6): thin and grey, as
/// those of the other days.
Polyline _alternative(BuildContext context, List<Coordinates> points) =>
    Polyline(
      points: [for (final point in points) point.latLng],
      color: Theme.of(context).colorScheme.outline,
      strokeWidth: 3,
    );

/// The room of the marker of a stop: enough for its numbers with the text
/// of the system enlarged.
const _badgeRoom = Size(160, 96);

/// The key of the marker [id]. None while the map shows the world more than
/// once, as zoomed out on a wide screen: the package draws a marker again on
/// each copy with the same key, which is an error.
Key? _markerKey(MapCamera camera, String id) =>
    camera.size.width + _badgeRoom.width >= camera.getWorldWidthAtZoom()
    ? null
    : ValueKey(id);

/// Where a menu opens by a [marker] of the map.
RelativeRect _menuBy(BuildContext marker) {
  final box = marker.findRenderObject()! as RenderBox;
  final overlay = Overlay.of(marker).context.findRenderObject()! as RenderBox;
  return RelativeRect.fromRect(
    box.localToGlobal(Offset.zero, ancestor: overlay) & box.size,
    Offset.zero & overlay.size,
  );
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
      key: _markerKey(camera, group.stops.first.stop.slotId.value),
      point: group.stops.first.point.latLng,
      width: _badgeRoom.width,
      height: _badgeRoom.height,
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
                child: ExcludeSemantics(
                  child: _Badge(
                    text: numbers.isEmpty
                        ? (more > 1 ? '$more' : null)
                        : [
                            numbers.join(', '),
                            if (more > 0) '+$more',
                          ].join(' '),
                    openDay: group.openDay,
                    selected: selected,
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
  const _Floating({required this.child, super.key});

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

/// What a dashed line means: straight, not the road (T4).
class _StraightLegend extends StatelessWidget {
  const _StraightLegend();

  @override
  Widget build(BuildContext context) => _Floating(
    child: Padding(
      padding: const EdgeInsets.all(4),
      child: HonestyLabel(AppLocalizations.of(context).mapStraightLegend),
    ),
  );
}

/// How far from the bottom of a map its labels and buttons stay, clear of the
/// [_Credits] at any size of the text.
double _aboveCredits(BuildContext context) =>
    12 + MediaQuery.textScalerOf(context).scale(16);

/// Who to credit for the base map, in a corner of the map (PRD 5.5): always
/// in full, on one line.
class _Credits extends StatelessWidget {
  const _Credits(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SimpleAttributionLayer(
      backgroundColor: theme.colorScheme.surface,
      foregroundColor: theme.colorScheme.onSurfaceVariant,
      builder: (context) => FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(text, style: theme.textTheme.labelSmall),
      ),
    );
  }
}

/// "Offline: only the areas already seen are shown" (PRD 9.1). It goes on
/// its own when the network is back: it says when it is on screen, as only
/// then the network is checked.
class _OfflineLabel extends StatefulWidget {
  const _OfflineLabel({this.watch, super.key});

  /// See [BaseMap.watchOffline].
  final void Function(Object label, {required bool onScreen, bool atOnce})?
  watch;

  @override
  State<_OfflineLabel> createState() => _OfflineLabelState();
}

class _OfflineLabelState extends State<_OfflineLabel> {
  late final AppLifecycleListener _lifecycle;
  bool _uncovered = false;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
      onHide: () => widget.watch?.call(this, onScreen: false),
      onShow: () =>
          widget.watch?.call(this, onScreen: _uncovered, atOnce: _uncovered),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Neither behind the days, on a phone, nor under another page: Flutter
    // stops the animations of a page that another one covers whole.
    _uncovered = Visibility.of(context) && TickerMode.valuesOf(context).enabled;
    widget.watch?.call(this, onScreen: _uncovered);
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    widget.watch?.call(this, onScreen: false);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final color = ItinereaColors.of(context).offline;
    final theme = Theme.of(context);
    return Material(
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

extension on LatLng {
  /// The world repeats sideways on the map: a point on a copy of it is the
  /// same point of the Earth.
  Coordinates get coordinates => Coordinates(
    lat: latitude,
    lon: longitude.abs() <= 180 ? longitude : (longitude + 180) % 360 - 180,
  );
}
