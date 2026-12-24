// SPDX-License-Identifier: GPL-3.0-or-later

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart' hide Route;

import '../../core/models/ids.dart';
import '../../core/models/route.dart';
import '../../core/models/stop.dart';
import '../../core/widgets/messages.dart';
import '../../l10n/generated/app_localizations.dart';
import '../day/schedule_text.dart';
import '../trips/trip_list.dart';
import '../trips/trip_providers.dart';

/// Opens from the bottom the route preferences of the trip [tripId].
Future<void> showTripRoutePreferences(BuildContext context, EntityId tripId) =>
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => TripRoutePreferences(tripId: tripId),
    );

/// The route preferences of a trip (F1.5): the roads its legs by car and
/// by motorbike avoid, unless a leg has its own. Each one is saved as soon
/// as it changes; the routes of a day are calculated again when it is open.
class TripRoutePreferences extends ConsumerStatefulWidget {
  /// Creates the preferences of [tripId].
  const TripRoutePreferences({required this.tripId, super.key});

  /// The trip.
  final EntityId tripId;

  @override
  ConsumerState<TripRoutePreferences> createState() =>
      _TripRoutePreferencesState();
}

class _TripRoutePreferencesState extends ConsumerState<TripRoutePreferences> {
  // Says that the last change is not saved, until one is.
  Widget? _problem;

  @override
  Widget build(BuildContext context) {
    final tripId = widget.tripId;
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final quiet = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final trip = ref.watch(tripProvider(tripId)).value;
    if (trip == null) return const SizedBox.shrink();
    final profile = trip.routeProfile;
    // Taken now: the sheet may be closed while a change is being saved.
    final messages = ref.read(messagesProvider);
    final container = ProviderScope.containerOf(context, listen: false);

    Future<void> save(RouteProfile changed) async {
      final saved = await messages.attempt(() async {
        final trips = await container.read(tripRepositoryProvider.future);
        await trips.setRouteProfile(tripId, changed);
      });
      container
        ..invalidate(tripProvider(tripId))
        // Every day of the trip: their legs follow the trip.
        ..invalidate(dayLegsProvider);
      if (!mounted) return;
      // The sheet covers the message.
      setState(() => _problem = saved ? null : SaveProblem(l10n.changeError));
    }

    Widget avoid(Key key, String label, bool value, RouteProfile changed) =>
        SwitchListTile(
          key: key,
          contentPadding: EdgeInsets.zero,
          title: Text(label),
          value: value,
          onChanged: (_) => save(changed),
        );

    final preferences = SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            header: true,
            child: Text(
              l10n.routePreferences,
              style: theme.textTheme.titleMedium,
            ),
          ),
          const SizedBox(height: 4),
          Text(l10n.tripRoutePreferencesHint, style: quiet),
          const SizedBox(height: 8),
          avoid(
            const Key('tripAvoidHighways'),
            l10n.routeAvoidHighways,
            profile.avoidHighways,
            profile.copyWith(avoidHighways: !profile.avoidHighways),
          ),
          avoid(
            const Key('tripAvoidTolls'),
            l10n.routeAvoidTolls,
            profile.avoidTolls,
            profile.copyWith(avoidTolls: !profile.avoidTolls),
          ),
          avoid(
            const Key('tripAvoidFerries'),
            l10n.routeAvoidFerries,
            profile.avoidFerries,
            profile.copyWith(avoidFerries: !profile.avoidFerries),
          ),
          const SizedBox(height: 8),
          Text(l10n.routeAvoidHint, style: quiet),
          const SizedBox(height: 8),
          Text(l10n.tripRoutePreferencesCurvy, style: quiet),
        ],
      ),
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(child: preferences),
        ?_problem,
      ],
    );
  }
}

/// The route preferences of a leg by car or by motorbike (F1.5): those of
/// the trip, or its own once one changes, until "Same as the trip".
/// "Curvy" is for motorbikes only: by car it comes with F3.4.
class LegRoutePreferences extends StatelessWidget {
  /// Creates the preferences of a leg travelled by [mode]: its [own], or
  /// those of the [trip].
  const LegRoutePreferences({
    required this.own,
    required this.trip,
    required this.mode,
    required this.onChange,
    super.key,
  });

  /// Preferences of the leg only; null: those of the trip.
  final RouteProfile? own;

  /// Preferences of the trip.
  final RouteProfile trip;

  /// The means of the leg: car or motorbike.
  final LegMode mode;

  /// Saves the preferences of the leg; null: those of the trip again.
  final ValueChanged<RouteProfile?> onChange;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final quiet = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final profile = own ?? trip;
    final motorbike = mode == LegMode.motorbike;
    final curvy = motorbike && profile.preference == RoutePreference.curvy;

    void save(RouteProfile changed) {
      if (changed != profile) onChange(changed);
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(l10n.routePreferences, style: theme.textTheme.labelSmall),
        const SizedBox(height: 4),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            ChoiceChip(
              key: const Key('routeFastest'),
              label: Text(l10n.routeFastest),
              selected: !curvy,
              showCheckmark: false,
              onSelected: (_) =>
                  save(profile.copyWith(preference: RoutePreference.fastest)),
            ),
            ChoiceChip(
              key: const Key('routeCurvy'),
              label: Text(l10n.routeCurvy),
              selected: curvy,
              showCheckmark: false,
              onSelected: motorbike
                  ? (_) => save(
                      profile.copyWith(preference: RoutePreference.curvy),
                    )
                  : null,
            ),
          ],
        ),
        if (!motorbike) ...[
          const SizedBox(height: 4),
          Text(
            l10n.routeCurvyMotorbikeOnly,
            key: const Key('routeCurvyMotorbikeOnly'),
            style: quiet,
          ),
        ],
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            FilterChip(
              key: const Key('routeAvoidHighways'),
              label: Text(l10n.routeAvoidHighways),
              selected: profile.avoidHighways,
              onSelected: (on) => save(profile.copyWith(avoidHighways: on)),
            ),
            FilterChip(
              key: const Key('routeAvoidTolls'),
              label: Text(l10n.routeAvoidTolls),
              selected: profile.avoidTolls,
              onSelected: (on) => save(profile.copyWith(avoidTolls: on)),
            ),
            FilterChip(
              key: const Key('routeAvoidFerries'),
              label: Text(l10n.routeAvoidFerries),
              selected: profile.avoidFerries,
              onSelected: (on) => save(profile.copyWith(avoidFerries: on)),
            ),
          ],
        ),
        const SizedBox(height: 4),
        if (own == null)
          Text(
            l10n.routePreferencesOfTrip,
            key: const Key('routePreferencesOfTrip'),
            style: quiet,
          )
        else
          Wrap(
            spacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(l10n.routePreferencesOwn, style: quiet),
              TextButton(
                key: const Key('routePreferencesUseTrip'),
                onPressed: () => onChange(null),
                child: Text(l10n.routePreferencesOfTrip),
              ),
            ],
          ),
      ],
    );
  }
}
