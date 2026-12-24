// SPDX-License-Identifier: GPL-3.0-or-later

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../database/cache_store.dart';
import '../database/database_providers.dart';
import '../models/ids.dart';
import '../models/place.dart';
import '../net/http_transport.dart';
import '../net/throttle.dart';
import 'destination_lookup.dart';
import 'nominatim_details.dart';
import 'nominatim_search.dart';
import 'openfreemap_map.dart';
import 'photon_search.dart';
import 'place_details_lookup.dart';
import 'providers.dart';
import 'valhalla_routing.dart';

/// Sends every request to external services. Tests override it: they never
/// reach the network.
final httpTransportProvider = Provider<HttpTransport>((ref) {
  final transport = IoHttpTransport();
  ref.onDispose(transport.close);
  return transport;
});

/// Search of places while the user types (F1.2). One for the whole app, so
/// that its limits hold for every screen.
// TODO(M6 F1.15): the service chosen in the settings (PRD 4.6).
final placeSearchProvider = Provider<PlaceSearchProvider>(
  (ref) => PhotonPlaceSearch(transport: ref.watch(httpTransportProvider)),
);

/// The limit of every request to Nominatim, one for the whole app: at most
/// one per second, whatever they are for (PRD 5.6).
final nominatimThrottleProvider = Provider<Throttle>(
  (ref) => Throttle(const Duration(milliseconds: 1100)),
);

/// Search of the destinations of a trip, when the user asks for it (F1.1).
// TODO(M6 F1.15): the service chosen in the settings (PRD 4.6).
final destinationSearchProvider = Provider<DestinationSearchProvider>(
  (ref) => NominatimDestinationSearch(
    transport: ref.watch(httpTransportProvider),
    throttle: ref.watch(nominatimThrottleProvider),
  ),
);

/// Opening hours and contacts of a chosen place (F1.2).
// TODO(M6 F1.15): the service chosen in the settings (PRD 4.6).
final placeDetailsProvider = Provider<PlaceDetailsProvider>(
  (ref) => NominatimPlaceDetails(
    transport: ref.watch(httpTransportProvider),
    throttle: ref.watch(nominatimThrottleProvider),
  ),
);

/// Route calculation (F1.5). One for the whole app, so that its limits
/// hold for every day.
// TODO(M6 F1.15): the service and the address chosen in the settings.
final routingProvider = Provider<RoutingProvider>(
  (ref) => ValhallaRouting(transport: ref.watch(httpTransportProvider)),
);

/// The base map (F1.7). One for the whole app, so that its pause after the
/// service asked to slow down holds for every map.
final openFreeMapProvider = FutureProvider<OpenFreeMap>((ref) async {
  final locations = await ref.watch(databaseLocationsProvider.future);
  final map = OpenFreeMap(
    transport: ref.watch(httpTransportProvider),
    styleFolder: locations.mapStyleFolder,
    tileFolder: locations.mapTilesFolder,
  );
  ref.onDispose(map.dispose);
  return map;
});

/// The places of the layers of the map (F1.7), from the tiles that draw it.
final poiProvider = FutureProvider<PoiProvider>(
  (ref) async => OpenFreeMapPlaces(await ref.watch(openFreeMapProvider.future)),
);

/// The searches of the destinations, from the cache or from the service.
final destinationLookupProvider = FutureProvider<DestinationLookup>(
  (ref) async => DestinationLookup(
    ref.watch(destinationSearchProvider),
    CacheStore(await ref.watch(cacheDatabaseProvider.future)),
  ),
);

/// Opening hours and contacts, from the cache or from the service.
final placeDetailsLookupProvider = FutureProvider<PlaceDetailsLookup>(
  (ref) async => PlaceDetailsLookup(
    ref.watch(placeDetailsProvider),
    CacheStore(await ref.watch(cacheDatabaseProvider.future)),
  ),
);

/// The details kept on this device for a place, for the date shown with
/// them (PRD T4). Null when this device never downloaded them.
final cachedPlaceDetailsProvider = FutureProvider.family<PlaceDetails?, String>(
  (ref, osmId) async =>
      (await ref.watch(placeDetailsLookupProvider.future)).cached(osmId),
);

/// Whether those details could not be saved in the stop at `slotId`, which
/// then is not up to their date (PRD T4).
final unsavedPlaceDetailsProvider =
    FutureProvider.family<bool, ({EntityId slotId, String osmId})>((
      ref,
      stop,
    ) async {
      final lookup = await ref.watch(placeDetailsLookupProvider.future);
      return await lookup.unsaved(stop.slotId, stop.osmId) != null;
    });
