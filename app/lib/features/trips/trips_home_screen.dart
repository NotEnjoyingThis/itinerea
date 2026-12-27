// SPDX-License-Identifier: GPL-3.0-or-later

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/models/ids.dart';
import '../../core/theme/window_size.dart';
import '../../core/time/timezones.dart';
import '../../core/widgets/messages.dart';
import '../../l10n/generated/app_localizations.dart';
import '../routes/edit_route_screen.dart';
import '../routes/route_draft.dart';
import '../scaffold/scaffold_catalog_screen.dart';
import '../settings/settings_screen.dart';
import 'new_trip_screen.dart';
import 'today_card.dart';
import 'trip_list.dart';
import 'trip_screen.dart';
import 'trip_today.dart';

/// Home of the app (S01): the changes to a route not saved, if there are any
/// (F1.5), the card "Today" of the trip in progress, then the trips happening
/// today, the upcoming ones, those without dates and the past ones; or an
/// invitation to create the first trip. There is no login and no account (PRD
/// 7.1, 7.4, 7.6).
class TripsHomeScreen extends ConsumerWidget {
  /// Creates the home screen.
  const TripsHomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final trips = ref.watch(tripSummariesProvider);
    final margin = WindowSize.of(context).margin;

    void open(Widget screen) =>
        Navigator.of(context)
            .push(MaterialPageRoute<void>(builder: (_) => screen));

    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.screenTripsHome),
        actions: [
          // Debug builds only: the list of placeholder screens (PRD 15.1).
          if (ref.watch(scaffoldCatalogEnabledProvider))
            IconButton(
              key: const Key('openScaffoldCatalog'),
              icon: const Icon(Icons.construction_rounded),
              tooltip: l10n.scaffoldCatalogOpen,
              onPressed: () => open(const ScaffoldCatalogScreen()),
            ),
          IconButton(
            key: const Key('openSettings'),
            icon: const Icon(Icons.settings_rounded),
            tooltip: l10n.screenSettings,
            onPressed: () => open(const SettingsScreen()),
          ),
          SizedBox(width: margin - 8),
        ],
      ),
      body: SafeArea(
        child: switch (trips) {
          AsyncData(:final value) when value.isEmpty => _Message(
            icon: Icons.luggage_rounded,
            title: l10n.tripsEmptyTitle,
            body: l10n.tripsEmptyBody,
            actionLabel: l10n.screenNewTrip,
            actionKey: const Key('createFirstTrip'),
            onAction: () => open(const NewTripScreen()),
          ),
          AsyncData(:final value) => _TripList(
            trips: value,
            margin: margin,
            onOpen: (trip, {int day = 1}) =>
                open(TripScreen(tripId: trip.id, initialDayIndex: day)),
          ),
          AsyncError() => _Message(
            icon: Icons.error_outline_rounded,
            title: l10n.dataOpenError,
            actionLabel: l10n.retry,
            actionKey: const Key('retryOpenData'),
            onAction: () => ref.invalidate(tripSummariesProvider),
          ),
          _ => const Center(child: CircularProgressIndicator()),
        },
      ),
      floatingActionButton: switch (trips) {
        AsyncData(:final value) when value.isNotEmpty => FloatingActionButton(
          key: const Key('newTrip'),
          tooltip: l10n.screenNewTrip,
          onPressed: () => open(const NewTripScreen()),
          child: const Icon(Icons.add_rounded),
        ),
        _ => null,
      },
    );
  }
}

/// The trips, grouped by where they stand now. While the user can see it, it
/// follows the clock: it changes with every minute.
class _TripList extends ConsumerStatefulWidget {
  const _TripList({
    required this.trips,
    required this.margin,
    required this.onOpen,
  });

  final List<TripSummary> trips;
  final double margin;
  final void Function(TripSummary trip, {int day}) onOpen;

  @override
  ConsumerState<_TripList> createState() => _TripListState();
}

class _TripListState extends ConsumerState<_TripList> {
  late final AppLifecycleListener _lifecycle;
  Timer? _minute;
  // Not under another page.
  bool _uncovered = true;
  // The changes to a route the user does not want to hear of now.
  EntityId? _closedDraft;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
      onHide: () => _minute?.cancel(),
      onShow: _follow,
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Flutter stops the animations of a page that another one covers whole.
    _uncovered = TickerMode.valuesOf(context).enabled;
    _wait();
  }

  @override
  void dispose() {
    _minute?.cancel();
    _lifecycle.dispose();
    super.dispose();
  }

  /// Shows the time of now, and goes on.
  void _follow() {
    setState(() {});
    _wait();
  }

  /// Waits for the next minute of the clock, not for 60 seconds from now.
  void _wait() {
    _minute?.cancel();
    if (!_uncovered) return;
    const minute = Duration.microsecondsPerMinute;
    final now = ref.read(nowProvider)().microsecondsSinceEpoch;
    _minute = Timer(Duration(microseconds: minute - now % minute), _follow);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final dates = DateFormat.yMMMd(Localizations.localeOf(context).toString());
    final margin = widget.margin;
    final now = ref.watch(nowProvider)();
    final phoneDate = ref.watch(todayProvider)();
    final toResume = ref.watch(routeToResumeProvider).value;
    final trips = [
      for (final trip in widget.trips)
        (trip: trip, now: trip.at(now, phoneDate: phoneDate)),
    ];

    List<TripSummary> inPhase(TripPhase? phase) => [
      for (final (:trip, :now) in trips)
        if (now?.phase == phase) trip,
    ];
    // Upcoming trips: the nearest first. Past trips: the latest first.
    final upcoming = inPhase(TripPhase.upcoming)
      ..sort((a, b) => a.startDate!.compareTo(b.startDate!));
    final past = inPhase(TripPhase.past)
      ..sort((a, b) => b.startDate!.compareTo(a.startDate!));
    final groups = [
      (l10n.tripsCurrent, inPhase(TripPhase.current)),
      (l10n.tripsUpcoming, upcoming),
      (l10n.tripsUndated, inPhase(null)),
      (l10n.tripsPast, past),
    ];

    String when(TripSummary trip) => switch ((trip.startDate, trip.endDate)) {
      (final start?, final end?) => l10n.tripDateRange(
        dates.format(start.toDateTime()),
        dates.format(end.toDateTime()),
      ),
      _ => l10n.tripDatesToDecide(trip.dayCount),
    };

    return ListView(
      padding: EdgeInsets.only(top: 8, bottom: messageRoom(context)),
      children: [
        if (toResume != null && toResume.draftId != _closedDraft)
          Padding(
            padding: EdgeInsets.fromLTRB(margin, 8, margin, 8),
            child: _RouteNotSaved(
              toResume,
              onClose: () => setState(() => _closedDraft = toResume.draftId),
            ),
          ),
        // What matters during the trip, one tap from the start (PRD 7.4).
        for (final (:trip, now: standing) in trips)
          if (standing case (phase: _, day: final day?, :final isToday))
            Padding(
              padding: EdgeInsets.fromLTRB(margin, 8, margin, 8),
              child: TodayCard(
                trip: trip,
                dayIndex: day,
                isToday: isToday,
                now: now,
                onOpenDay: (day) => widget.onOpen(trip, day: day),
              ),
            ),
        for (final (title, group) in groups)
          if (group.isNotEmpty) ...[
            Padding(
              padding: EdgeInsets.fromLTRB(margin, 16, margin, 4),
              child: Semantics(
                header: true,
                child: Text(title, style: theme.textTheme.labelSmall),
              ),
            ),
            for (final trip in group)
              ListTile(
                key: Key('trip-${trip.id.value}'),
                contentPadding: EdgeInsets.symmetric(horizontal: margin),
                title: Text(trip.name),
                subtitle: Text(
                  [
                    when(trip),
                    if (trip.destinations.isNotEmpty)
                      trip.destinations.map((place) => place.name).join(', '),
                  ].join(' · '),
                ),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: () => widget.onOpen(trip),
              ),
          ],
      ],
    );
  }
}

/// Says that the route of a leg has changes not saved, from another time the
/// app was open, and resumes them (F1.5).
class _RouteNotSaved extends StatelessWidget {
  const _RouteNotSaved(this.toResume, {required this.onClose});

  final RouteToResume toResume;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final leg = toResume.leg;
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsetsDirectional.only(start: 16, end: 4),
        child: Row(
          children: [
            Expanded(
              // With large text the button goes under the words.
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    child: Text(l10n.routeNotSaved(leg.from.name, leg.to.name)),
                  ),
                  TextButton(
                    key: const Key('routeDraftResume'),
                    style: touchTarget,
                    onPressed: () => openEditRoute(
                      context,
                      tripId: toResume.tripId,
                      dayId: toResume.dayId,
                      leg: leg,
                      segment: toResume.segment,
                      number: toResume.number,
                    ),
                    child: Text(l10n.routeNotSavedResume),
                  ),
                ],
              ),
            ),
            IconButton(
              key: const Key('routeDraftClose'),
              tooltip: l10n.messageClose,
              style: touchTarget,
              onPressed: onClose,
              icon: const Icon(Icons.close_rounded),
            ),
          ],
        ),
      ),
    );
  }
}

/// An icon, a sentence that says what is missing and one action: the shape
/// of every empty or failed state (PRD 7.7).
class _Message extends StatelessWidget {
  const _Message({
    required this.icon,
    required this.title,
    required this.actionLabel,
    required this.actionKey,
    required this.onAction,
    this.body,
  });

  final IconData icon;
  final String title;
  final String? body;
  final String actionLabel;
  final Key actionKey;
  final VoidCallback onAction;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 48, color: theme.colorScheme.onSurfaceVariant),
              const SizedBox(height: 16),
              Semantics(
                header: true,
                child: Text(
                  title,
                  style: theme.textTheme.titleLarge,
                  textAlign: TextAlign.center,
                ),
              ),
              if (body case final body?) ...[
                const SizedBox(height: 8),
                Text(body, textAlign: TextAlign.center),
              ],
              const SizedBox(height: 24),
              FilledButton(
                key: actionKey,
                onPressed: onAction,
                child: Text(actionLabel),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
