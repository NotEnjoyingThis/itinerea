// SPDX-License-Identifier: GPL-3.0-or-later

import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../core/models/ids.dart';
import '../../core/models/place.dart';
import '../../core/net/http_transport.dart';
import '../../core/providers/service_providers.dart';
import '../../l10n/generated/app_localizations.dart';
import '../trips/trip_providers.dart';

/// Where [details] come from and when they were downloaded; if [old], also
/// that they may have changed since (PRD T4).
String placeDetailsSource(
  BuildContext context,
  PlaceDetails details, {
  required bool old,
}) {
  final l10n = AppLocalizations.of(context);
  final date = DateFormat.yMMMd(Localizations.localeOf(context).toString())
      .format(details.fetchedAt.toLocal());
  return old
      ? l10n.placeDetailsUpdatedOld(date)
      : l10n.placeDetailsUpdated(date);
}

/// Why the details of a place could not be downloaded.
String placeDetailsFailure(AppLocalizations l10n, ServiceFailureKind failure) =>
    switch (failure) {
      ServiceFailureKind.noConnection => l10n.placeDetailsOffline,
      ServiceFailureKind.busy => l10n.placeDetailsBusy,
      ServiceFailureKind.badResponse => l10n.placeDetailsFailed,
    };

/// Gets the opening hours and contacts of the place [osmId], from the cache
/// or from the service, and puts them into the stop at [slotId] (F1.2).
/// With [refresh] the user asked to download them again. Returns them: they
/// may be of another place, and then the stop takes none
/// ([PlaceDetails.areOf]).
///
/// Takes the container rather than a widget: the answer may arrive after
/// the screen that asked is gone. Throws a ServiceFailure when the service
/// cannot answer. What could not be saved is still in the cache: calling
/// this again saves it, without asking the service.
Future<PlaceDetails> fillPlaceDetails(
  ProviderContainer container, {
  required EntityId slotId,
  required String osmId,
  required String language,
  bool refresh = false,
}) async {
  final lookup = await container.read(placeDetailsLookupProvider.future);
  final details = await lookup.load(
    osmId,
    language: language,
    refresh: refresh,
  );
  try {
    final stops = await container.read(stopRepositoryProvider.future);
    final changed = await stops.applyPlaceDetails(
      slotId,
      osmId: osmId,
      details: details,
    );
    // Every day: the stop may have moved to another one in the meantime.
    if (changed) container.invalidate(dayStopsProvider);
    return details;
  } finally {
    container.invalidate(cachedPlaceDetailsProvider(osmId));
  }
}

/// Starts [fillPlaceDetails] without waiting, for a place the user has just
/// chosen. The stop is complete without the details, so an error says nothing
/// here: the details of the stop offer to download or save them.
void fillPlaceDetailsLater(
  ProviderContainer container, {
  required EntityId slotId,
  required String osmId,
  required String language,
}) => unawaited(
  fillPlaceDetails(container, slotId: slotId, osmId: osmId, language: language)
      .then<void>((_) {})
      .catchError((Object _) {}, test: (error) => error is Exception),
);
