// SPDX-License-Identifier: GPL-3.0-or-later

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' show max, min;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:vector_map_tiles/vector_map_tiles.dart' as vmt;
import 'package:vector_tile_renderer/vector_tile_renderer.dart' as vtr;

import '../models/cache.dart';
import '../net/http_transport.dart';
import '../time/saved_dates.dart';
import 'map_places.dart';
import 'providers.dart';
import 'service_provider.dart';

/// The base map of OpenFreeMap (PRD 4.6, F1.7), drawn by vector_map_tiles.
///
/// Every request goes through the transport of the app, with its User-Agent
/// and its limits (PRD 13). The style, its TileJSON and its icons are kept in
/// [styleFolder] and read again at most once a day; without network the copy
/// kept is used. The tiles are kept by the package in [tileFolder]: only
/// those of the area looked at, never downloaded in advance (terms of
/// OpenFreeMap). Only an answer 200 or 404 is kept; any other answer throws,
/// and the package asks for the tile again when it is in view again.
///
/// Only this file and features/map/trip_map.dart use the map packages, so
/// that changing them touches nothing else. vector_map_tiles is a beta,
/// pinned (R14, PRD 16.1): [_SourceTiles] implements one of its interfaces
/// and names its files as it does, to be checked again at every update.
class OpenFreeMap implements MapTileProvider {
  /// Creates the map, keeping its files in [styleFolder] and [tileFolder].
  OpenFreeMap({
    required this._transport,
    required this.styleFolder,
    required this.tileFolder,
    this._now = DateTime.now,
  });

  /// The service run by the OpenFreeMap project.
  static final Uri defaultBaseUrl = Uri.parse('https://tiles.openfreemap.org/');

  /// Largest size of the tiles kept on the device.
  static const int tileCacheMaxBytes = 100 * 1024 * 1024;

  /// How long a tile kept on the device is used before asking for it again.
  static const Duration tileCacheTtl = Duration(days: 30);

  /// How long a style kept on the device is used before reading it again.
  static const Duration styleMaxAge = Duration(days: 1);

  /// How long the tile address of a TileJSON is trusted for a missing tile:
  /// the time the service itself gives to the TileJSON (max-age=3600).
  static const Duration tileJsonMaxAge = Duration(hours: 1);

  /// No tile is asked for this long after the service asked to slow down:
  /// only the tiles kept are shown.
  static const Duration busyPause = Duration(seconds: 30);

  /// How many of the last tiles to arrive are held in memory: the package
  /// may still be writing their files.
  static const int latestTiles = 32;

  /// How long to wait before each check whether the network is back; the last
  /// one from then on (PRD 5.4, the exception for "Offline").
  static const List<Duration> offlineWaits = [
    Duration(seconds: 15),
    Duration(seconds: 30),
    Duration(seconds: 60),
  ];

  /// How long the network must last for the waits to start over.
  static const Duration steadyNetwork = Duration(minutes: 5);

  /// The source of the tiles that hold the places, in both styles.
  static const String _placesSource = 'openmaptiles';

  final HttpTransport _transport;
  final DateTime Function() _now;
  final ValueNotifier<bool> _offline = ValueNotifier(false);
  final ValueNotifier<int> _remade = ValueNotifier(0);
  DateTime? _pausedUntil;

  // The last tiles that did not come for lack of network, by the name of
  // their file, and whether the layer lacks some.
  final Map<String, (_SourceTiles, vmt.TileIdentity)> _missing = {};
  bool _incomplete = false;
  Timer? _resume;

  // The labels "Offline" on screen, and the check they wait for: when it is
  // due, how many were made, and since when the network has been back.
  final Set<Object> _labels = {};
  Timer? _wait;
  DateTime? _dueAt;
  bool _checking = false;
  int _checks = 0;
  DateTime? _backAt;

  // The sources of the last style read, by name.
  final Map<String, _SourceTiles> _sources = {};
  // Tiles on their way and the last ones to arrive, by the name of their
  // file: the map and the places ask the service once for both.
  final Map<String, Future<Uint8List>> _arriving = {};
  final Map<String, Uint8List> _arrived = {};
  // The places of the tiles read last, by tile and language.
  final Map<(({int x, int y}), String), List<MapPlace>> _places = {};

  /// Folder of the style, its TileJSON and its icons.
  final Directory styleFolder;

  /// Folder of the tiles, managed by the package.
  final Directory tileFolder;

  /// True when the last request found no network, false after an answer. While
  /// a tile is missing for lack of network, only a tile that comes counts as
  /// an answer: on a weak network the small files pass and the tiles do not.
  ValueListenable<bool> get offline => _offline;

  /// How many times the [layer] has been made again, to ask for the tiles
  /// that had not come for lack of network.
  ValueListenable<int> get remade => _remade;

  @override
  String get id => 'openfreemap';

  @override
  ServiceCategory get category => ServiceCategory.mapTiles;

  // TODO(M6 F1.15): the address chosen in the settings (PRD 4.6).
  @override
  Uri get baseUrl => defaultBaseUrl;

  @override
  Uri styleUrl({required bool dark}) =>
      baseUrl.resolve(dark ? 'styles/dark' : 'styles/liberty');

  @override
  String get attribution =>
      'OpenFreeMap © OpenMapTiles Data from OpenStreetMap';

  /// The layer drawing the tiles of [style], kept in [tileFolder] up to
  /// [tileCacheMaxBytes], for [tileCacheTtl]. The package asks for a tile
  /// that failed only once it has been out of view: when the network is back
  /// the layer is made again, if some did not come.
  Widget layer(vmt.Style style) => _RemadeLayer(
    remade: _remade,
    layer: (remade) => vmt.VectorTileLayer(
      // Caches of its own for each style.
      key: ValueKey('${style.theme.id}-${style.theme.version}-$remade'),
      theme: style.theme,
      sprites: style.sprites,
      tileProviders: style.providers,
      cacheFolder: () async => _packageType(tileFolder),
      fileCacheTtl: tileCacheTtl,
      fileCacheMaximumSizeInBytes: tileCacheMaxBytes,
    ),
  );

  /// Checks whether the network is back while [label], the "Offline" of a
  /// map, is [onScreen]: after each of [offlineWaits], or [atOnce] when the
  /// app comes back to the foreground. One check at a time, whatever the
  /// labels.
  void watchOffline(
    Object label, {
    required bool onScreen,
    bool atOnce = false,
  }) {
    onScreen ? _labels.add(label) : _labels.remove(label);
    if (atOnce && _offline.value && !_checking) _dueAt = _now();
    _planCheck();
  }

  void _planCheck() {
    _wait?.cancel();
    if (!_offline.value || _labels.isEmpty || _checking) return;
    final wait = offlineWaits[min(_checks, offlineWaits.length - 1)];
    final now = _now();
    final left = (_dueAt ??= now.add(wait)).difference(now);
    // Never longer than the wait, if the clock was put back meanwhile.
    _wait = Timer(left > wait ? wait : left, _check);
  }

  /// Asks for a tile that is missing: it serves the map too, and says whether
  /// the tiles pass. For the TileJSON, a small file, when none is. For
  /// nothing while the service has asked to slow down.
  Future<void> _check() async {
    _checking = true;
    _checks++;
    _dueAt = null;
    final missing = _missing.entries.lastOrNull;
    try {
      if (_paused) return;
      if (missing == null) {
        final tileJson = _sources.values.firstOrNull?.tileJson;
        await _get(tileJson ?? styleUrl(dark: false), json: true);
      } else {
        final (source, tile) = missing.value;
        await source.provide(tile);
      }
    } on _NoNetwork {
      // Still offline, as the label says.
    } on ServiceFailure {
      // The same, for the TileJSON.
    } on vmt.ProviderException {
      // The service cannot give this tile: the next check asks for another.
      _missing.remove(missing?.key);
    } finally {
      _checking = false;
      _planCheck();
    }
  }

  /// The network is back.
  void _online() {
    if (_offline.value) {
      _backAt = _now();
      _dueAt = null;
      _missing.clear();
      _offline.value = false;
      _planCheck();
    }
    _completeLayer();
  }

  /// There is no network; [tile] of [source] did not come for this.
  void _lost([_SourceTiles? source, vmt.TileIdentity? tile]) {
    if (source != null && tile != null) {
      final file = source._fileOf(tile);
      _missing
        ..remove(file)
        ..[file] = (source, tile);
      if (_missing.length > latestTiles) _missing.remove(_missing.keys.first);
      _incomplete = true;
    }
    if (_offline.value) return;
    if (_backAt case final backAt?) {
      final lasted = ageOf(backAt, now: _now());
      if (lasted != null && lasted >= steadyNetwork) _checks = 0;
    }
    _offline.value = true;
    _planCheck();
  }

  /// Makes the layer again if it lacks some tiles and the network is back:
  /// once, when no other tile is on its way. While the service asks to slow
  /// down the tiles would not come: at the end of the pause.
  void _completeLayer() {
    _resume?.cancel();
    if (!_incomplete || _offline.value || _arriving.isNotEmpty) return;
    if (_paused) {
      _resume = Timer(_pausedUntil!.difference(_now()), _completeLayer);
      return;
    }
    _incomplete = false;
    _remade.value++;
  }

  /// The style for the light or the [dark] theme, ready for the package, with
  /// the names in [language] where OpenStreetMap has them (PRD 14.4).
  ///
  /// Throws a [ServiceFailure] when the style was never kept and the service
  /// cannot be reached, or when what it sent cannot be used.
  Future<vmt.Style> style({
    required bool dark,
    required String language,
  }) async {
    final text = await _read(styleUrl(dark: dark), _isJsonObject);
    final style = jsonDecode(
      utf8.decode(text.bytes),
      // The style asks for the English name, then the local one; and for the
      // name in Latin letters, English too, beside one in another alphabet.
      reviver: (_, value) => switch (value) {
        ['get', 'name_en'] => ['get', 'name:$language'],
        ['get', 'name:latin'] => [
          'coalesce',
          ['get', 'name:$language'],
          value,
        ],
        _ => value,
      },
    );
    if (style case {
      'layers': final List<Object?> layers,
      'sources': final Map<String, Object?> sources,
    }) {
      style
        // The relief (a raster source drawn only below zoom 7) is left out:
        // the package keeps a failed relief image for the whole session and
        // leaves the area blank, and the maps for offline use (F2.8) have no
        // relief, so the map looks the same online and offline.
        ..['layers'] = _placesFirst([
          for (final layer in layers)
            if (layer is Map && layer['type'] != 'raster') layer,
        ])
        // Each style needs an id of its own, or the package mixes up their
        // caches (PRD 16.3, prova 1). The version follows the content and the
        // language: the images of the tiles are drawn again when they change.
        ..['id'] = 'openfreemap-${dark ? 'dark' : 'liberty'}'
        ..['metadata'] = {'version': '${_versionOf(text.bytes)}-$language'};
      final theme = vtr.ThemeReader().read(style as Map<String, dynamic>);
      final providers = <String, vmt.VectorTileProvider>{};
      for (final name in theme.tileSources) {
        if (sources[name]
            case {'type': 'vector'} && final Map<Object?, Object?> source) {
          providers[name] = _sources[name] = await _sourceTiles(name, source);
        }
      }
      if (providers.isNotEmpty) {
        return vmt.Style(
          theme: theme,
          providers: vmt.TileProviders(providers),
          sprites: await _sprites(style['sprite']),
        );
      }
    }
    throw const ServiceFailure(ServiceFailureKind.badResponse, 'style');
  }

  /// The [layers] of a style, with the names of the places before any other
  /// label up to zoom 11, from the most important to the least. Where two
  /// labels touch, the package keeps the one it draws first, while the style
  /// is written for MapLibre, which starts from the last. From zoom 12 the
  /// order stays that of the style, or names of streets would go missing.
  static List<Map<Object?, Object?>> _placesFirst(
    List<Map<Object?, Object?>> layers,
  ) {
    const last = 11;
    bool isLabel(Map<Object?, Object?> layer) => switch (layer) {
      {'type': 'symbol', 'layout': {'text-field': _?}} => true,
      _ => false,
    };
    bool isPlace(Map<Object?, Object?> layer) =>
        layer['source-layer'] == 'place';
    num zoom(Object? value, num otherwise) => value is num ? value : otherwise;
    final labels = layers.where(isLabel).toList();
    return [
      for (final layer in layers)
        if (isLabel(layer))
          {...layer, 'minzoom': max(zoom(layer['minzoom'], 0), last + 1)}
        else
          layer,
      for (final layer in [
        ...labels.reversed.where(isPlace),
        ...labels.where((layer) => !isPlace(layer)),
      ])
        {...layer, 'maxzoom': min(zoom(layer['maxzoom'], last), last)},
    ];
  }

  /// The tiles of the vector [source] of the style called [name], at the
  /// address given by its TileJSON.
  Future<_SourceTiles> _sourceTiles(
    String name,
    Map<Object?, Object?> source,
  ) async {
    var tileJson = source;
    Uri? tileJsonUrl;
    var readAt = _now();
    if (source['url'] case final String url) {
      tileJsonUrl = Uri.parse(url);
      final copy = await _read(tileJsonUrl, _isJsonObject);
      tileJson = jsonDecode(utf8.decode(copy.bytes)) as Map<Object?, Object?>;
      readAt = copy.readAt;
    }
    return _SourceTiles(
      this,
      name,
      tileJson: tileJsonUrl,
      template: _templateOf(tileJson),
      readAt: readAt,
      // The defaults of the package, for a TileJSON without them.
      minimumZoom: (tileJson['minzoom'] as num?)?.toInt() ?? 1,
      maximumZoom: (tileJson['maxzoom'] as num?)?.toInt() ?? 14,
    );
  }

  /// The icons of the style, in high density. Without them the map is
  /// still usable: it is drawn without icons, and they are asked for again
  /// the next time.
  Future<vmt.SpriteStyle?> _sprites(Object? sprite) async {
    if (sprite is! String || sprite.isEmpty) return null;
    try {
      final index = await _read(Uri.parse('$sprite@2x.json'), _isJsonObject);
      final atlas = (await _read(Uri.parse('$sprite@2x.png'), _isImage)).bytes;
      return vmt.SpriteStyle(
        atlasProvider: () async => atlas,
        index: vtr.SpriteIndexReader().read(
          jsonDecode(utf8.decode(index.bytes)) as Map<String, dynamic>,
        ),
      );
    } on ServiceFailure {
      return null;
    }
  }

  /// [url] as kept on the device, read again from the service when the copy
  /// is older than [styleMaxAge], or dated in the future. Without network the copy is used, however
  /// old; without a copy, the failure is thrown.
  Future<_Copy> _read(Uri url, bool Function(Uint8List) usable) async {
    final file = _fileOf(url);
    _Copy? kept;
    if (file.existsSync()) {
      final copy = _Copy(await file.readAsBytes(), file.lastModifiedSync());
      // One cut short, as by a full disk, counts as none.
      if (usable(copy.bytes)) {
        kept = copy;
        final age = ageOf(copy.readAt, now: _now());
        if (age != null && age < styleMaxAge) return copy;
      }
    }
    try {
      return await _download(url, usable);
    } on ServiceFailure {
      if (kept != null) return kept;
      rethrow;
    }
  }

  /// [url] from the service, kept on the device if [usable].
  Future<_Copy> _download(Uri url, bool Function(Uint8List) usable) async {
    final answer = await _get(url, json: true);
    if (answer.status != HttpStatus.ok || !usable(answer.bytes)) {
      throw ServiceFailure(ServiceFailureKind.badResponse, '$url');
    }
    final now = _now();
    final file = _fileOf(url);
    try {
      await file.parent.create(recursive: true);
      // Beside it, then in its place: the copy from before is never cut
      // short.
      final written = File('${file.path}.new');
      await written.writeAsBytes(answer.bytes, flush: true);
      await written.setLastModified(now);
      await written.rename(file.path);
    } on FileSystemException {
      // As with a full disk: good for now, and read again the next time.
    }
    return _Copy(answer.bytes, now);
  }

  /// The tile kept as [file]: one [download] for whoever asks for it at the
  /// same time, and none for the last tiles to arrive.
  Future<Uint8List> _shared(
    String file,
    Future<Uint8List> Function() download,
  ) async {
    Future<Uint8List> arrive() async {
      try {
        final bytes = await download();
        _arrived[file] = bytes;
        if (_arrived.length > latestTiles) {
          _arrived.remove(_arrived.keys.first);
        }
        return bytes;
      } finally {
        unawaited(_arriving.remove(file));
        _completeLayer();
      }
    }

    return _arrived[file] ?? await (_arriving[file] ??= arrive());
  }

  /// The places in [area] (see [OpenFreeMapPlaces]).
  Future<({List<MapPlace> places, bool complete})> _placesIn(
    BoundingBox area,
    String language,
  ) async {
    final source = _sources[_placesSource];
    if (source == null) return (places: const <MapPlace>[], complete: false);
    final tiles = tilesOf(area).toList();
    final unread = <({int x, int y}), Uint8List>{};
    Future<void> load(({int x, int y}) tile) async {
      try {
        unread[tile] = await source.bytesOf(
          vmt.TileIdentity(placesZoom, tile.x, tile.y),
        );
      } on vmt.ProviderException {
        // Offline, or the service is busy: its places are missing.
      }
    }

    await Future.wait([
      for (final tile in tiles)
        if (!_places.containsKey((tile, language))) load(tile),
    ]);
    if (unread.isNotEmpty) {
      final read = await _readPlaces(unread, language);
      for (final MapEntry(key: tile, value: places) in read.entries) {
        _places[(tile, language)] = places;
      }
    }
    final read = [for (final tile in tiles) ?_places[(tile, language)]];
    while (_places.length > 2 * placesMaxTiles) {
      _places.remove(_places.keys.first);
    }
    return (
      places: [for (final places in read) ...places],
      complete: read.length == tiles.length,
    );
  }

  /// The bytes of the tile at [url]; null when the service has none (404).
  /// Any other answer throws, so that the package keeps nothing.
  Future<Uint8List?> _tile(String url) async {
    if (_paused) {
      throw vmt.ProviderException(
        message: 'paused after the service asked to slow down',
        retryable: vmt.Retryable.none,
      );
    }
    final TransportResponse answer;
    try {
      answer = await _get(Uri.parse(url), json: false);
    } on ServiceFailure catch (failure) {
      throw _tileFailure(failure);
    }
    final status = answer.status;
    if (status == HttpStatus.ok && _isTile(answer.bytes)) return answer.bytes;
    if (status == HttpStatus.notFound) return null;
    if (_missing.isEmpty && !_paused) _online();
    throw vmt.ProviderException(
      message: 'HTTP $status',
      // Never 404 or 204 here: the package would draw an empty tile.
      statusCode: status == HttpStatus.ok ? null : status,
      retryable: vmt.Retryable.none,
    );
  }

  /// Whether the service asked to slow down less than [busyPause] ago.
  bool get _paused {
    final pausedUntil = _pausedUntil;
    final now = _now();
    if (pausedUntil == null || !now.isBefore(pausedUntil)) return false;
    // The clock was put back meanwhile: the pause starts again from now.
    if (pausedUntil.difference(now) > busyPause) {
      _pausedUntil = now.add(busyPause);
    }
    return true;
  }

  /// Sends a request, noting whether the network was there. An answer for a
  /// tile says so only once the tile has come: see [_SourceTiles.provide].
  Future<TransportResponse> _get(Uri url, {required bool json}) async {
    try {
      final answer = await _transport.get(
        url,
        headers: json ? const {} : const {HttpHeaders.acceptHeader: '*/*'},
      );
      if (answer.status == HttpStatus.tooManyRequests ||
          answer.status == HttpStatus.serviceUnavailable) {
        // The network is there, but the tiles would not come.
        _pausedUntil = _now().add(busyPause);
      } else if (json && _missing.isEmpty) {
        _online();
      }
      return answer;
    } on ServiceFailure catch (failure) {
      if (failure.kind == ServiceFailureKind.noConnection) _lost();
      rethrow;
    }
  }

  File _fileOf(Uri url) => File(
    '${styleFolder.path}${Platform.pathSeparator}'
    '${url.toString().replaceAll(RegExp('[^A-Za-z0-9.]+'), '_')}',
  );

  /// Releases what the map holds.
  void dispose() {
    _wait?.cancel();
    _resume?.cancel();
    _offline.dispose();
    _remade.dispose();
  }
}

/// The tiles of one vector source of the style, through the transport of the
/// app. An interface of vector_map_tiles (R14): check it at every update.
class _SourceTiles extends vmt.VectorTileProvider {
  _SourceTiles(
    this._map,
    this._name, {
    required this.tileJson,
    required this._template,
    required this._readAt,
    required this.minimumZoom,
    required this.maximumZoom,
  });

  final OpenFreeMap _map;
  final String _name;

  /// Address of the TileJSON that gives the address of the tiles; null when
  /// the style gives it.
  final Uri? tileJson;

  String _template;
  DateTime _readAt;
  Future<void>? _rereading;

  @override
  final int minimumZoom;

  @override
  final int maximumZoom;

  @override
  vmt.TileOffset get tileOffset => vmt.TileOffset.DEFAULT;

  @override
  Future<Uint8List> provide(vmt.TileIdentity tile) =>
      _map._shared(_fileOf(tile), () async {
        try {
          final bytes = await _download(tile);
          _map._online();
          return bytes;
        } on _NoNetwork {
          _map._lost(this, tile);
          rethrow;
        }
      });

  /// The bytes of [tile], from the map when it has them: on their way or just
  /// arrived, otherwise in the file kept by the package, otherwise from the
  /// service.
  Future<Uint8List> bytesOf(vmt.TileIdentity tile) async {
    final file = _fileOf(tile);
    if (_map._arrived[file] ?? await _map._arriving[file] case final shared?) {
      return shared;
    }
    try {
      return await File('${_map.tileFolder.path}/$file').readAsBytes();
    } on FileSystemException {
      return provide(tile);
    }
  }

  /// The name the package gives to the file of [tile] (R14).
  String _fileOf(vmt.TileIdentity tile) =>
      '${tile.z}_${tile.x}_${tile.y}_$_name.pbf';

  Future<Uint8List> _download(vmt.TileIdentity tile) async {
    var bytes = await _map._tile(_urlOf(tile));
    final tileJson = this.tileJson;
    final age = ageOf(_readAt, now: _map._now());
    if (bytes == null &&
        tileJson != null &&
        (age == null || age >= OpenFreeMap.tileJsonMaxAge)) {
      // Missing from a TileJSON read a while ago: the weekly version of the
      // tiles it names may be gone. Read it again, then ask once more.
      await (_rereading ??= _reread(tileJson)
          .whenComplete(() => _rereading = null));
      bytes = await _map._tile(_urlOf(tile));
    }
    // Missing for good: an empty tile, kept so that it is not asked again.
    return bytes ?? Uint8List(0);
  }

  Future<void> _reread(Uri url) async {
    try {
      final copy = await _map._download(url, _isJsonObject);
      _template = _templateOf(
        jsonDecode(utf8.decode(copy.bytes)) as Map<Object?, Object?>,
      );
      _readAt = copy.readAt;
    } on ServiceFailure catch (failure) {
      throw _tileFailure(failure);
    }
  }

  String _urlOf(vmt.TileIdentity tile) => _template
      .replaceAll('{z}', '${tile.z}')
      .replaceAll('{x}', '${tile.x}')
      .replaceAll('{y}', '${tile.y}');
}

/// The layer for each number [remade] gives. Between two of them there are a
/// few frames without any: the old layer lets go of its failed tiles only when
/// it is gone, and the new one would find them failed already (R14). Under
/// another page the new layer waits to be seen again: with the map of that
/// page it would share images the package drops when the page closes.
class _RemadeLayer extends StatefulWidget {
  const _RemadeLayer({required this.remade, required this.layer});

  final ValueListenable<int> remade;
  final Widget Function(int remade) layer;

  @override
  State<_RemadeLayer> createState() => _RemadeLayerState();
}

class _RemadeLayerState extends State<_RemadeLayer> {
  /// The most frames without a layer: a tenth of a second at 60 Hz.
  static const int _longestGap = 6;

  late int _shown = widget.remade.value;
  int _gap = 0;

  @override
  Widget build(BuildContext context) {
    final uncovered = TickerMode.valuesOf(context).enabled;
    return ValueListenableBuilder(
      valueListenable: widget.remade,
      builder: (_, remade, _) {
        if (remade == _shown) return widget.layer(remade);
        if (uncovered) {
          WidgetsBinding.instance.addPostFrameCallback((_) => _show(remade));
        }
        return const SizedBox.shrink();
      },
    );
  }

  /// Shows the new layer, or waits for another frame while the package is
  /// still busy with the tiles of the old one: it never completes the images
  /// it was drawing, and the new layer would wait for them; nor would it find
  /// their files written to the end (R14).
  void _show(int remade) {
    if (!mounted) return;
    final images = PaintingBinding.instance.imageCache;
    final busy = images.pendingImageCount > 0;
    if (busy && ++_gap < _longestGap) {
      setState(() {});
      return;
    }
    // Busy with a tile on its way, which may take long. The live images are
    // those of a page still closing over this one, dropped when it is gone.
    if (busy) {
      images
        ..clear()
        ..clearLiveImages();
    }
    setState(() {
      _shown = remade;
      _gap = 0;
    });
  }
}

/// A tile that did not come for lack of network.
class _NoNetwork extends vmt.ProviderException {
  _NoNetwork(String message)
    : super(message: message, retryable: vmt.Retryable.retry);
}

/// [failure] as the package expects it from a tile.
vmt.ProviderException _tileFailure(ServiceFailure failure) =>
    failure.kind == ServiceFailureKind.noConnection
    ? _NoNetwork('$failure')
    : vmt.ProviderException(
        message: '$failure',
        retryable: vmt.Retryable.retry,
      );

/// The places of the layers of the map (F1.7), from the tiles that draw it:
/// those of the area the user looks at, on the device or on their way. No
/// request of their own, as the terms of OpenFreeMap forbid collecting its
/// data (PRD 5.6).
class OpenFreeMapPlaces implements PoiProvider {
  /// Creates the places of the tiles of a map.
  const OpenFreeMapPlaces(this._map);

  final OpenFreeMap _map;

  @override
  String get id => 'openfreemap-places';

  @override
  ServiceCategory get category => ServiceCategory.poi;

  @override
  Uri get baseUrl => _map.baseUrl;

  @override
  int get minimumZoom => placesZoom;

  @override
  bool covers(BoundingBox area) =>
      tilesOf(area).take(placesMaxTiles + 1).length <= placesMaxTiles;

  @override
  Future<({List<MapPlace> places, bool complete})> places(
    BoundingBox area, {
    required String language,
  }) => _map._placesIn(area, language);
}

/// The places of [tiles], read away from the thread of the interface. A
/// broken tile is left out.
Future<Map<({int x, int y}), List<MapPlace>>> _readPlaces(
  Map<({int x, int y}), Uint8List> tiles,
  String language,
) => Isolate.run(
  () => {
    for (final MapEntry(key: tile, value: bytes) in tiles.entries)
      tile: ?_placesOfTile(tile, bytes, language),
  },
);

/// The places of one tile; null if its [bytes] cannot be read.
List<MapPlace>? _placesOfTile(
  ({int x, int y}) tile,
  Uint8List bytes,
  String language,
) {
  // Of a point: a command, then how far right and how far down it is.
  int distance(int value) => (value >> 1) ^ -(value & 1);
  try {
    final places = <MapPlace>[];
    for (final layer in vtr.VectorTileReader().read(bytes).layers) {
      if (layer.name != 'poi') continue;
      for (final feature in layer.features) {
        final [_, x, y, ...] = feature.geometryList!;
        final (right, down) = (
          distance(x) / layer.extent,
          distance(y) / layer.extent,
        );
        // Outside: a copy of a place of the tile beside.
        if (right < 0 || right >= 1 || down < 0 || down >= 1) continue;
        final place = placeOfFeature(
          id: feature.id.toInt(),
          tags: {
            for (final MapEntry(:key, :value)
                in feature.decodeProperties().entries)
              if (value.value case final String text) key: text,
          },
          coordinates: positionInTile(tile, right: right, down: down),
          language: language,
        );
        if (place != null) places.add(place);
      }
    }
    return places;
    // Whatever is wrong with the file, the other tiles still show.
  } on Object {
    return null;
  }
}

/// A file kept on the device, with the time it was read from the service.
class _Copy {
  const _Copy(this.bytes, this.readAt);

  final Uint8List bytes;
  final DateTime readAt;
}

/// The address of the tiles in a TileJSON or in a source of the style: a web
/// address, never anything else (PRD 13).
String _templateOf(Map<Object?, Object?> source) {
  if (source case {'tiles': [final String template, ...]}) {
    final scheme = Uri.tryParse(template)?.scheme;
    if (scheme == 'https' || scheme == 'http') return template;
  }
  throw const ServiceFailure(ServiceFailureKind.badResponse, 'tiles');
}

bool _isJsonObject(Uint8List bytes) {
  try {
    return jsonDecode(utf8.decode(bytes)) is Map;
  } on FormatException {
    return false;
  }
}

/// A vector tile: empty, or starting with its first layer (field 3). Keeps
/// out a page sent in place of the tile, for example by the Wi-Fi of a hotel
/// before the login.
bool _isTile(Uint8List bytes) => bytes.isEmpty || bytes.first == 0x1a;

/// A PNG image, by its signature.
bool _isImage(Uint8List bytes) =>
    bytes.length > 8 &&
    bytes[0] == 0x89 &&
    bytes[1] == 0x50 &&
    bytes[2] == 0x4e &&
    bytes[3] == 0x47;

/// [value] as the type the map package asks for.
// shortcut: the analyzer reads the web variant of vector_map_tiles, where a
// folder is a String; on devices it is this Directory. Drop the cast when
// the package exports its Directory type.
T _packageType<T>(Object value) => value as T;

/// A short fingerprint of [bytes] (FNV-1a), to tell versions of the style.
String _versionOf(Uint8List bytes) {
  var hash = 0x811c9dc5;
  for (final byte in bytes) {
    hash = ((hash ^ byte) * 0x01000193) & 0xffffffff;
  }
  return hash.toRadixString(16);
}
