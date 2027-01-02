// SPDX-License-Identifier: GPL-3.0-or-later

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/models/place.dart';
import '../../core/net/http_transport.dart';
import '../../core/providers/map_places.dart';
import '../../core/providers/service_providers.dart';
import '../../core/widgets/open_link_buttons.dart';
import '../../l10n/generated/app_localizations.dart';
import '../day/add_stop_sheet.dart' show placeIcon;
import '../day/place_details_actions.dart';
import '../day/schedule_text.dart';

/// The name of [place] or, when it has none, what it is.
String placeName(AppLocalizations l10n, MapPlace place) =>
    place.name ?? l10n.placeKind(place.kind.name);

/// What to say of [place] after its name: what it is, never "attraction" for
/// a famous church, or for a toilet who may use it, as far as this device
/// knows. Null when the name already says it.
String? placeDetail(WidgetRef ref, AppLocalizations l10n, MapPlace place) =>
    place.kind == PlaceKind.toilets
    ? l10n.toiletAccess(ToiletAccess.of(knownDetails(ref, place)?.access).name)
    : place.name == null
    ? null
    : l10n.placeKind(place.kind.name);

/// What this device knows of [place] besides the tiles: nothing until the
/// user opens it, and nothing if it is about another place.
PlaceDetails? knownDetails(WidgetRef ref, MapPlace place) {
  final osmId = place.osmId;
  if (osmId == null) return null;
  final known = ref.watch(cachedPlaceDetailsProvider(osmId)).value;
  return known != null && known.areOf(place.coordinates) ? known : null;
}

/// The card of a place of a layer, over the map (F1.7): its name, what it
/// is, its opening hours and contacts, and the buttons that add it to a day.
///
/// Opening it is the only thing that asks Nominatim about a place, once in
/// 30 days (PRD 5.6): never the places that are only in view.
class PlaceCard extends ConsumerStatefulWidget {
  /// Creates the card of [place]; give it a key of its own for each place.
  const PlaceCard({
    required this.place,
    required this.dayIndex,
    required this.otherDays,
    required this.onAdd,
    required this.onClose,
    super.key,
  });

  /// The place shown.
  final MapPlace place;

  /// Number of the day open in the list, from 1.
  final int dayIndex;

  /// True if the trip has other days to add the place to.
  final bool otherDays;

  /// Adds the place to the day open in the list or, with `askDay`, to the
  /// one the user chooses.
  final Future<void> Function(PlaceSnapshot place, {required bool askDay})
  onAdd;

  /// Closes the card.
  final VoidCallback onClose;

  @override
  ConsumerState<PlaceCard> createState() => _PlaceCardState();
}

class _PlaceCardState extends ConsumerState<PlaceCard> {
  /// Who goes quickly from a place to the next asks only for the last one.
  static const Duration _askAfter = Duration(milliseconds: 500);

  final _focus = FocusNode(debugLabel: 'PlaceCard', skipTraversal: true);
  Timer? _pause;
  late bool _asking = widget.place.osmId != null;
  ServiceFailureKind? _failure;
  bool _adding = false;

  @override
  void initState() {
    super.initState();
    if (_asking) _pause = Timer(_askAfter, () => unawaited(_ask()));
    // With a keyboard the next key acts on the card, not on the markers.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focus.requestFocus();
    });
  }

  @override
  void dispose() {
    _pause?.cancel();
    _focus.dispose();
    super.dispose();
  }

  /// Gets the details from this device or, if it has none or old ones, from
  /// the service.
  Future<void> _ask() async {
    final MapPlace(:osmId!, :coordinates) = widget.place;
    final container = ProviderScope.containerOf(context, listen: false);
    final language = Localizations.localeOf(context).languageCode;
    setState(() {
      _asking = true;
      _failure = null;
    });
    ServiceFailureKind? failure;
    try {
      final lookup = await container.read(placeDetailsLookupProvider.future);
      await lookup.load(osmId, language: language);
      container.invalidate(cachedPlaceDetailsProvider(osmId));
      final details = await container.read(
        cachedPlaceDetailsProvider(osmId).future,
      );
      // Of another place: the tiles and the service do not agree.
      if (details != null && !details.areOf(coordinates)) {
        failure = ServiceFailureKind.badResponse;
      }
    } on ServiceFailure catch (error) {
      failure = error.kind;
    }
    if (!mounted) return;
    setState(() {
      _asking = false;
      _failure = failure;
    });
  }

  Future<void> _add({required bool askDay}) async {
    final place = widget.place;
    setState(() => _adding = true);
    await widget.onAdd(
      PlaceSnapshot(
        name: placeName(AppLocalizations.of(context), place),
        coordinates: place.coordinates,
        osmId: place.osmId,
      ),
      askDay: askDay,
    );
    if (mounted) setState(() => _adding = false);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final quiet = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final buttons = Wrap(
      spacing: 8,
      children: [
        FilledButton(
          key: const Key('placeAdd'),
          onPressed: _adding ? null : () => _add(askDay: false),
          child: Text(l10n.mapAddToDay(widget.dayIndex)),
        ),
        if (widget.otherDays)
          TextButton(
            key: const Key('placeAddToOtherDay'),
            onPressed: _adding ? null : () => _add(askDay: true),
            child: Text(l10n.mapAddToOtherDay),
          ),
      ],
    );
    return Focus(
      focusNode: _focus,
      child: FocusTraversalGroup(
        child: LayoutBuilder(
          key: const Key('placeCard'),
          builder: (context, constraints) {
            // On a low map or with large text the buttons scroll with the
            // rest: at the bottom they would leave no room for the name.
            final low =
                constraints.maxHeight <
                MediaQuery.textScalerOf(context).scale(160);
            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Flexible(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(16, 4, 4, 0),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _heading(l10n, quiet, icon: !low),
                        Padding(
                          padding: const EdgeInsets.only(top: 8, right: 12),
                          child: _details(l10n, quiet),
                        ),
                        if (low)
                          Padding(
                            padding: const EdgeInsets.fromLTRB(0, 8, 12, 8),
                            child: buttons,
                          ),
                      ],
                    ),
                  ),
                ),
                if (!low)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                    child: buttons,
                  ),
              ],
            );
          },
        ),
      ),
    );
  }

  /// The name of the place and what it is, and the button that closes the
  /// card. Without the [icon] long words have more room.
  Widget _heading(
    AppLocalizations l10n,
    TextStyle? quiet, {
    required bool icon,
  }) {
    final theme = Theme.of(context);
    final place = widget.place;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (icon)
          Padding(
            padding: const EdgeInsets.only(top: 10, right: 12),
            child: Icon(
              placeIcon(place.kind.tag),
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.only(top: 10),
            // Read aloud when the card opens.
            child: MergeSemantics(
              child: Semantics(
                liveRegion: true,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      placeName(l10n, place),
                      key: const Key('placeCardName'),
                      style: theme.textTheme.titleMedium,
                    ),
                    if (place.name != null)
                      Text(l10n.placeKind(place.kind.name), style: quiet),
                  ],
                ),
              ),
            ),
          ),
        ),
        IconButton(
          key: const Key('placeCardClose'),
          tooltip: l10n.actionClose,
          onPressed: widget.onClose,
          icon: const Icon(Icons.close_rounded),
        ),
      ],
    );
  }

  /// Who may enter, the opening hours and the contacts, or why they are not
  /// there. The text can be selected, to copy a phone number; the phone and
  /// the website open outside the app (F1.12).
  Widget _details(AppLocalizations l10n, TextStyle? quiet) {
    final place = widget.place;
    final known = knownDetails(ref, place);
    final lookup = ref.watch(placeDetailsLookupProvider).value;
    final osmId = place.osmId;
    // For a moment, while the device looks for what it has; a place without
    // an identifier cannot be asked.
    final silent =
        osmId == null || !ref.watch(cachedPlaceDetailsProvider(osmId)).hasValue;
    final paid = known == null
        ? null
        : isPaid(fee: known.fee, charge: known.charge);
    final rows = [
      if (place.kind == PlaceKind.toilets) ...[
        (
          Icons.meeting_room_outlined,
          null,
          placeDetail(ref, l10n, place)!,
          null,
        ),
        if (paid != null)
          (
            Icons.payments_outlined,
            null,
            !paid
                ? l10n.placeFree
                : switch (known?.charge) {
                    final charge? => l10n.placePaidCharge(charge),
                    null => l10n.placePaid,
                  },
            null,
          ),
      ],
      if (known?.openingHours case final hours?)
        (
          Icons.schedule_rounded,
          l10n.placeOpeningHours,
          openingHoursText(context, hours) ?? hours,
          null,
        ),
      if (known?.phone case final phone?)
        (
          Icons.phone_outlined,
          l10n.placePhone,
          phone,
          OpenPhoneButton.forText(phone),
        ),
      if (known?.website case final website?)
        (
          Icons.language_rounded,
          l10n.placeWebsite,
          website,
          OpenWebButton.forText(website),
        ),
    ];
    final message = switch (_failure) {
      _ when silent => null,
      final failure? => placeDetailsFailure(l10n, failure),
      null when known == null && _asking => l10n.placeDetailsSearching,
      null
          when known == null ||
              (known.openingHours ?? known.phone ?? known.website) == null =>
        l10n.placeDetailsNone,
      null => null,
    };
    return SelectionArea(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final (icon, label, text, button) in rows)
            Padding(
              padding: EdgeInsets.only(bottom: button == null ? 6 : 0),
              child: Row(
                children: [
                  Expanded(
                    child: MergeSemantics(
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Padding(
                            padding: const EdgeInsets.only(right: 8),
                            child: Icon(icon, size: 18, semanticLabel: label),
                          ),
                          Expanded(child: Text(text)),
                        ],
                      ),
                    ),
                  ),
                  ?button,
                ],
              ),
            ),
          if (message != null)
            Semantics(
              liveRegion: true,
              child: Text(
                message,
                key: const Key('placeDetailsMessage'),
                style: quiet,
              ),
            ),
          if (_failure != null)
            TextButton(
              key: const Key('placeDetailsRetry'),
              onPressed: () => unawaited(_ask()),
              child: Text(l10n.retry),
            ),
          if (known != null && lookup != null)
            Text(
              placeDetailsSource(context, known, lookup),
              key: const Key('placeDetailsSource'),
              style: quiet,
            ),
          if (known != null) Text(l10n.osmAttribution, style: quiet),
        ],
      ),
    );
  }
}
