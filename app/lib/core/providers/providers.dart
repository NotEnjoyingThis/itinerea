// SPDX-License-Identifier: GPL-3.0-or-later

// One interface per kind of external service (PRD 4.6, 5.2). Interfaces
// only: no implementation exists yet.

import '../models/booking.dart';
import '../models/cache.dart';
import '../models/place.dart';
import '../models/route.dart';
import '../models/stop.dart';
import '../models/time.dart';
import 'map_places.dart';
import 'service_provider.dart';

/// Online base map (default: OpenFreeMap, openfreemap_map.dart).
abstract interface class MapTileProvider implements ServiceProvider {
  /// Address of the style for the light or the dark theme.
  Uri styleUrl({required bool dark});

  /// Attribution that must be shown on the map (PRD 5.5).
  String get attribution;
}

/// Why a routing service found no route between two stops (F1.5). The
/// service did answer: asking again gives the same answer, so the app does
/// not ask again by itself.
enum RouteFailureKind {
  /// The stops are further apart than the service allows for the means.
  tooLong,

  /// The stops are in areas with no connection between them, for example
  /// an island.
  unconnected,

  /// No road usable by the means near one of the stops.
  noRoadNearby,

  /// No way found for the means.
  noRoute,
}

/// A routing service found no route between two stops.
class RouteFailure implements Exception {
  /// Creates a failure of [kind]; [detail] is for tests and logs only.
  const RouteFailure(this.kind, [this.detail]);

  /// Why there is no route.
  final RouteFailureKind kind;

  /// Technical detail, never shown to the user.
  final String? detail;

  @override
  String toString() =>
      'RouteFailure(${kind.name}${detail == null ? '' : ': $detail'})';
}

/// Route calculation (default: Valhalla run by FOSSGIS, see
/// valhalla_routing.dart).
abstract interface class RoutingProvider implements ServiceProvider {
  /// Calculates the route from [from] to [to] for [mode]: on foot, by car,
  /// by motorbike or by bicycle, through [waypoints] in their order (F1.5),
  /// with the options of [profile] that apply to [mode]
  /// ([RouteProfile.appliedTo]). A curvy route that cannot be found gives
  /// the fastest one, without [RouteCalculation.fastestMin].
  ///
  /// Throws a [RouteFailure] when the service finds no route, a
  /// ServiceFailure when it cannot answer, an [ArgumentError] for another
  /// means.
  Future<RouteCalculation> route({
    required Coordinates from,
    required Coordinates to,
    required LegMode mode,
    RouteProfile profile = const RouteProfile(),
    List<Coordinates> waypoints = const [],
  });
}

/// Elevation along a route (default: the height endpoint of Valhalla).
// TODO(Fase 3 F3.4): elevation for scenic mountain routes.
abstract interface class ElevationProvider implements ServiceProvider {
  /// Returns the height in metres of each of the given points.
  Future<List<int>> heights(List<Coordinates> points);
}

/// Search of places and addresses while the user types (default: Photon,
/// see photon_search.dart). Never Nominatim: its rules forbid search while
/// typing (PRD 5.6).
abstract interface class PlaceSearchProvider implements ServiceProvider {
  /// Shortest text searched: a shorter one gives no places.
  int get minimumQueryLength;

  /// Searches places matching the text typed by the user, in [language]
  /// when the service can, preferring those near [near], or inside it when
  /// it is as wide as a region (PlaceSnapshot.extentKm).
  ///
  /// Throws a ServiceFailure when the service cannot answer.
  Future<List<PlaceSuggestion>> search(
    String query, {
    required String language,
    PlaceSnapshot? near,
  });
}

/// Search of the destinations of a trip (F1.1), only when the user asks for
/// it and never while typing (default: Nominatim, see
/// nominatim_search.dart).
abstract interface class DestinationSearchProvider implements ServiceProvider {
  /// Searches the places called [query], named in [language], with how far
  /// each reaches when the service knows (PlaceSnapshot.extentKm).
  ///
  /// Throws a ServiceFailure when the service cannot answer.
  Future<List<PlaceSuggestion>> search(
    String query, {
    required String language,
  });
}

/// Opening hours and contacts of one place, asked once when the user chooses
/// it or opens it on the map (default: Nominatim, see
/// nominatim_details.dart).
abstract interface class PlaceDetailsProvider implements ServiceProvider {
  /// Returns the details of the place with the OpenStreetMap identifier
  /// [osmId], for example W477279033.
  ///
  /// Throws a ServiceFailure when the service cannot answer.
  Future<PlaceDetails> details(String osmId, {required String language});
}

/// Places for the layers of the map (default: the tiles of the map itself,
/// see openfreemap_map.dart). Never Overpass: its public service is not for
/// apps like this one (PRD 5.6).
// TODO(Fase 2 F2.8): the places come with the offline maps.
abstract interface class PoiProvider implements ServiceProvider {
  /// Lowest zoom of the map with places.
  int get minimumZoom;

  /// Whether [area] is small enough to read its places at once.
  bool covers(BoundingBox area);

  /// The places of every layer inside [area], or a little outside, named in
  /// [language] when they can. Not `complete` when some are missing: without
  /// network, or with the service busy.
  Future<({List<MapPlace> places, bool complete})> places(
    BoundingBox area, {
    required String language,
  });
}

/// Public transport (default: Transitous).
// TODO(Fase 2 F2.4): public transport solutions.
abstract interface class TransitProvider implements ServiceProvider {
  /// Returns the solutions between two places at a given time.
  Future<List<TransitSolution>> solutions({
    required PlaceSnapshot from,
    required PlaceSnapshot to,
    required ZonedLocalDateTime departure,
  });
}

/// Weather (default: MET Norway).
// TODO(M5 F1.11): forecast of the main place of each day.
abstract interface class WeatherProvider implements ServiceProvider {
  /// Returns the forecast for a place.
  Future<WeatherCache> forecast(Coordinates place);
}

/// Exchange rates (default: Frankfurter).
// TODO(M5 F1.10): rate of the day of the expense.
abstract interface class FxRateProvider implements ServiceProvider {
  /// Returns the rate between two currencies on a date.
  Future<FxRate> rate({
    required String from,
    required String to,
    required LocalDate date,
  });
}

/// Fuel prices (official national sources, called directly by the app).
// TODO(Fase 2 F2.6): fuel prices and stops.
abstract interface class FuelPriceProvider implements ServiceProvider {
  /// Returns the prices of the stations inside an area.
  Future<List<FuelPrice>> prices(BoundingBox area);
}

/// Charging stations (OpenStreetMap, Open Charge Map).
// TODO(Fase 2 F2.6): charging stops.
abstract interface class ChargingProvider implements ServiceProvider {
  /// Returns the charging stations inside an area.
  Future<List<PlaceSnapshot>> stations(BoundingBox area);
}

/// Static data packs published with GitHub Releases (PRD 4.6).
// TODO(Fase 2 F2.5): download and update of data packs.
abstract interface class DataPackProvider implements ServiceProvider {
  /// Returns the latest published version of a pack.
  Future<DataPack> latest(String name);
}

/// Reads bookings from files, on the device (PRD F2.3). Not an external
/// service: nothing leaves the device.
///
/// Imported files are untrusted: size limits, no execution (PRD 13).
// TODO(Fase 2 F2.3): schema.org data, boarding pass barcodes, PDF rules.
abstract interface class BookingReader {
  /// Reads the bookings found in a file.
  Future<List<Booking>> read({
    required List<int> bytes,
    required String mimeType,
  });
}
