// SPDX-License-Identifier: GPL-3.0-or-later

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show Widget;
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

  /// The source of the tiles that hold the places, in both styles.
  static const String _placesSource = 'openmaptiles';

  final HttpTransport _transport;
  final DateTime Function() _now;
  final ValueNotifier<bool> _offline = ValueNotifier(false);
  DateTime? _pausedUntil;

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

  /// True when the last request found no network, false after an answer.
  ValueListenable<bool> get offline => _offline;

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
  /// [tileCacheMaxBytes], for [tileCacheTtl].
  Widget layer(vmt.Style style) => vmt.VectorTileLayer(
    // Caches of its own for each style.
    key: ValueKey('${style.theme.id}-${style.theme.version}'),
    theme: style.theme,
    sprites: style.sprites,
    tileProviders: style.providers,
    cacheFolder: () async => _packageType(tileFolder),
    fileCacheTtl: tileCacheTtl,
    fileCacheMaximumSizeInBytes: tileCacheMaxBytes,
  );

  /// The style for the light or the [dark] theme, ready for the package.
  ///
  /// Throws a [ServiceFailure] when the style was never kept and the service
  /// cannot be reached, or when what it sent cannot be used.
  Future<vmt.Style> style({required bool dark}) async {
    final text = await _read(styleUrl(dark: dark), _isJsonObject);
    final style = jsonDecode(utf8.decode(text.bytes));
    if (style case {
      'layers': final List<Object?> layers,
      'sources': final Map<String, Object?> sources,
    }) {
      style
        // The relief (a raster source drawn only below zoom 7) is left out:
        // the package keeps a failed relief image for the whole session and
        // leaves the area blank, and the maps for offline use (F2.8) have no
        // relief, so the map looks the same online and offline.
        ..['layers'] = [
          for (final layer in layers)
            if (layer is Map && layer['type'] != 'raster') layer,
        ]
        // Each style needs an id of its own, or the package mixes up their
        // caches (PRD 16.3, prova 1). The version follows the content: the
        // images of the tiles are drawn again when the style changes.
        ..['id'] = 'openfreemap-${dark ? 'dark' : 'liberty'}'
        ..['metadata'] = {'version': _versionOf(text.bytes)};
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
      kept = _Copy(await file.readAsBytes(), file.lastModifiedSync());
      final age = ageOf(kept.readAt, now: _now());
      if (age != null && age < styleMaxAge) return kept;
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
    await file.parent.create(recursive: true);
    await file.writeAsBytes(answer.bytes, flush: true);
    await file.setLastModified(now);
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
    final pausedUntil = _pausedUntil;
    final now = _now();
    if (pausedUntil != null && now.isBefore(pausedUntil)) {
      // The clock was put back meanwhile: the pause starts again from now.
      if (pausedUntil.difference(now) > busyPause) {
        _pausedUntil = now.add(busyPause);
      }
      throw vmt.ProviderException(
        message: 'paused after the service asked to slow down',
        retryable: vmt.Retryable.none,
      );
    }
    final TransportResponse answer;
    try {
      answer = await _get(Uri.parse(url), json: false);
    } on ServiceFailure catch (failure) {
      throw vmt.ProviderException(
        message: '$failure',
        retryable: vmt.Retryable.retry,
      );
    }
    final status = answer.status;
    if (status == HttpStatus.ok && _isTile(answer.bytes)) return answer.bytes;
    if (status == HttpStatus.notFound) return null;
    if (status == HttpStatus.tooManyRequests ||
        status == HttpStatus.serviceUnavailable) {
      _pausedUntil = _now().add(busyPause);
    }
    throw vmt.ProviderException(
      message: 'HTTP $status',
      // Never 404 or 204 here: the package would draw an empty tile.
      statusCode: status == HttpStatus.ok ? null : status,
      retryable: vmt.Retryable.none,
    );
  }

  /// Sends a request, noting whether the network was there.
  Future<TransportResponse> _get(Uri url, {required bool json}) async {
    try {
      final answer = await _transport.get(
        url,
        headers: json ? const {} : const {HttpHeaders.acceptHeader: '*/*'},
      );
      _offline.value = false;
      return answer;
    } on ServiceFailure catch (failure) {
      if (failure.kind == ServiceFailureKind.noConnection) {
        _offline.value = true;
      }
      rethrow;
    }
  }

  File _fileOf(Uri url) => File(
    '${styleFolder.path}${Platform.pathSeparator}'
    '${url.toString().replaceAll(RegExp('[^A-Za-z0-9.]+'), '_')}',
  );

  /// Releases what the map holds.
  void dispose() => _offline.dispose();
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
      _map._shared(_fileOf(tile), () => _download(tile));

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
      throw vmt.ProviderException(
        message: '$failure',
        retryable: vmt.Retryable.retry,
      );
    }
  }

  String _urlOf(vmt.TileIdentity tile) => _template
      .replaceAll('{z}', '${tile.z}')
      .replaceAll('{x}', '${tile.x}')
      .replaceAll('{y}', '${tile.y}');
}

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
