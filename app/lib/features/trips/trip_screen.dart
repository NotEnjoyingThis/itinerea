// SPDX-License-Identifier: GPL-3.0-or-later

import 'dart:async';

import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/models/ids.dart';
import '../../core/models/place.dart';
import '../../core/providers/map_places.dart';
import '../../core/theme/window_size.dart';
import '../../core/widgets/messages.dart';
import '../../l10n/generated/app_localizations.dart';
import '../day/day_view.dart';
import '../day/leg_repository.dart';
import '../day/stop_detail_panel.dart';
import '../day/stop_repository.dart';
import '../map/trip_map.dart';
import '../routes/leg_panel.dart';
import '../routes/route_preferences.dart';
import 'edit_dates_screen.dart';
import 'timezone_picker_screen.dart';
import 'trip_destinations_screen.dart';
import 'trip_list.dart';
import 'trip_plan.dart';
import 'trip_providers.dart';
import 'trip_repository.dart';

/// A trip: its days and, for the day selected, its stops and its map (PRD
/// 7.2, F1.7).
///
/// On a phone: the days as a row of chips above the day or above the map,
/// chosen at the bottom. On wider screens: the days in a column on the left
/// (desktops), the day beside them and the map beside the day; when a stop
/// or a leg is open, its details cover the left of the map (docs/DESIGN.md,
/// section 7).
// TODO(M5 F1.9 F1.10): the tabs of the bookings and of the budget, at the
// bottom on phones.
class TripScreen extends ConsumerStatefulWidget {
  /// Creates the screen of the trip [tripId], open on day [initialDayIndex].
  const TripScreen({required this.tripId, this.initialDayIndex = 1, super.key});

  /// Trip shown.
  final EntityId tripId;

  /// Day shown first, from 1.
  final int initialDayIndex;

  @override
  ConsumerState<TripScreen> createState() => _TripScreenState();
}

class _TripScreenState extends ConsumerState<TripScreen> {
  /// Width of the column of the days, on desktops.
  static const double _railWidth = 220;

  /// Width of the column of the day, on tablets and desktops.
  static const double _dayColumnWidth = 400;

  /// Width of the details of a stop or a leg, over the map on wide screens.
  static const double _detailsWidth = 440;

  final _dayView = GlobalKey<DayViewState>();
  // One map for every layout: it is not created again when the window
  // changes size.
  final _map = GlobalKey<State<TripMap>>();
  late int _dayIndex = widget.initialDayIndex;
  // On phones: the map shown in place of the day. It exists from the first
  // time it is shown, then it stays (T2).
  bool _mapShown = false;
  bool _mapBuilt = false;
  // Stop, or leg by its two positions, whose details are open beside the
  // day, on wide screens. At most one of the two, on the day [_openDay].
  EntityId? _openSlot;
  (EntityId, EntityId)? _openLeg;
  EntityId? _openDay;
  // Place of a layer of the map whose card is open, never together with the
  // details of a stop or of a leg (F1.7).
  MapPlace? _openPlace;
  // Stops added from the map.
  final _addedOnMap = <EntityId>{};
  final _layersMenu = MenuController();
  // Until it is known whether the trip closes.
  bool _leaving = false;

  EntityId get _tripId => widget.tripId;

  /// Before the open details go away: false if the user stays on a text that
  /// cannot be saved.
  Future<bool> _leaveDetails() async =>
      await ref.read(messagesProvider).leave(context) && mounted;

  Future<void> _selectDay(int index) async {
    if (!await _leaveDetails()) return;
    setState(() => _dayIndex = index);
    await _closeDetails();
  }

  /// Shows the details of one thing, in place of any other: of a stop or of
  /// a leg of [day] beside it, on wide screens, or of [place] on the map.
  Future<void> _showDetails({
    EntityId? slot,
    (EntityId, EntityId)? leg,
    EntityId? day,
    MapPlace? place,
  }) async {
    // The same again: nothing goes away.
    final shown = (_openSlot, _openLeg, _openDay, _openPlace);
    if ((slot, leg, day, place) == shown) return;
    if (!await _leaveDetails()) return;
    setState(() {
      _openSlot = slot;
      _openLeg = leg;
      _openDay = day;
      _openPlace = place;
    });
  }

  Future<void> _closeDetails() => _showDetails();

  /// Opens the card of [place] on the map, or closes it with null.
  Future<void> _showPlace(MapPlace? place) async {
    await _showDetails(place: place);
    // A message at the bottom would hide the buttons of the card.
    if (mounted && _openPlace != null) ref.read(messagesProvider).withdraw();
  }

  Future<void> _leaveTrip() async {
    if (_leaving) return;
    final page = ModalRoute.of(context)!;
    final navigator = Navigator.of(context);
    setState(() => _leaving = true);
    try {
      if (await _leaveDetails() && page.isCurrent) navigator.pop();
    } finally {
      if (mounted) setState(() => _leaving = false);
    }
  }

  /// Adds [place] to the day open or, with [askDay], to another one. Its
  /// card then closes: the place is a stop.
  Future<void> _addPlace(PlaceSnapshot place, {required bool askDay}) async {
    final added = await _dayView.currentState?.addPlace(
      place,
      askDay: askDay,
      onAdded: _addedOnMap.add,
    );
    if (mounted && (added ?? false)) await _closeDetails();
  }

  /// A stop dragged onto a day of the column (flow FL9 on a desktop): it
  /// goes to the end of that day, as with "Move to…". Once it has left,
  /// its details close, and so do those of a leg to or from it.
  void _dropStop(DayStop stop, DaySummary day) =>
      unawaited(_dayView.currentState?.moveToDay(stop, day));

  /// Shows from the bottom, on phones, the details of a stop or of a leg of
  /// [day], above the keyboard, while the day still has it ([isThere]):
  /// otherwise they would stay open, and empty. [panel] gets what closes
  /// them, which gives false if the user stays.
  Future<void> _showSheet(
    DaySummary day, {
    required bool Function(List<DayStop> stops) isThere,
    required Widget Function(Future<bool> Function() close) panel,
  }) => showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (_) => Consumer(
      builder: (context, ref, _) {
        final sheet = ModalRoute.of(context)!;
        final navigator = Navigator.of(context);
        Future<bool> close() async {
          final left = await ref.read(messagesProvider).leave(context);
          if (!left || !sheet.isCurrent) return false;
          navigator.pop();
          return true;
        }

        ref.listen(dayStopsProvider(day.id), (_, stops) {
          final now = stops.value;
          if (now == null || isThere(now) || !sheet.isActive) return;
          if (sheet.isCurrent) return navigator.pop();
          navigator.removeRoute(sheet);
        });
        return PopScope(
          canPop: false,
          onPopInvokedWithResult: (popped, _) {
            if (!popped) unawaited(close());
          },
          child: Padding(
            // Stay above the keyboard.
            padding: EdgeInsets.only(
              bottom: MediaQuery.viewInsetsOf(context).bottom,
            ),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.sizeOf(context).height * 0.85,
              ),
              // The messages of the app show here too, not only behind.
              child: Scaffold(
                backgroundColor: Colors.transparent,
                resizeToAvoidBottomInset: false,
                // A Scaffold keeps Esc for its drawer: here it closes this.
                body: Actions(
                  actions: {
                    DismissIntent: CallbackAction<DismissIntent>(
                      onInvoke: (_) => close(),
                    ),
                  },
                  child: panel(close),
                ),
              ),
            ),
          ),
        );
      },
    ),
  );

  Future<void> _openStop(DayStop stop, DaySummary day, String currency) async {
    if (WindowSize.of(context) != WindowSize.compact) {
      return _showDetails(slot: stop.slotId, day: day.id);
    }
    await _closeDetails();
    if (!mounted) return;
    await _showSheet(
      day,
      isThere: (stops) => stops.hasStop(stop.slotId),
      panel: (close) => StopDetailPanel(
        tripId: _tripId,
        dayId: day.id,
        slotId: stop.slotId,
        currency: currency,
        onClose: close,
        onMove: (stop) async {
          if (!await close()) return;
          await _dayView.currentState?.moveToAnotherDay(stop);
        },
        // They close once the stop has left the day, if it can be deleted.
        onDelete: (stop) => unawaited(_dayView.currentState?.deleteStop(stop)),
      ),
    );
  }

  Future<void> _openLegDetails(
    DayLeg leg,
    DaySummary day,
    SegmentInfo segment,
  ) async {
    final (from, to) = (leg.from.slotId, leg.to.slotId);
    if (WindowSize.of(context) != WindowSize.compact) {
      return _showDetails(leg: (from, to), day: day.id);
    }
    await _closeDetails();
    if (!mounted) return;
    await _showSheet(
      day,
      isThere: (stops) => stops.hasLeg(from, to),
      panel: (close) => LegPanel(
        tripId: _tripId,
        dayId: day.id,
        fromSlotId: from,
        toSlotId: to,
        segment: segment,
        onClose: close,
      ),
    );
  }

  Future<void> _changeTripTimezone(TripSummary trip) async {
    // Of the app: the trip may be closed before it is saved.
    final container = ProviderScope.containerOf(context, listen: false);
    final picked = await Navigator.of(context).push(
      MaterialPageRoute<String>(
        builder: (_) => TimezonePickerScreen(selected: trip.timezone ?? 'UTC'),
      ),
    );
    if (picked == null) return;
    await container.read(messagesProvider).attempt(() async {
      final trips = await container.read(tripRepositoryProvider.future);
      await trips.setTripTimezone(_tripId, picked);
    });
    refreshTrip(container, _tripId);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final trip = ref.watch(tripProvider(_tripId));
    final days = ref.watch(tripDaysProvider(_tripId)).value;
    final segments = ref.watch(tripSegmentsProvider(_tripId)).value;
    final size = WindowSize.of(context);

    if (trip case AsyncData(value: null)) {
      return Scaffold(
        appBar: AppBar(),
        body: Center(child: Text(l10n.tripNotFound)),
      );
    }
    final summary = trip.value;
    if (summary == null ||
        days == null ||
        days.isEmpty ||
        segments == null ||
        segments.isEmpty) {
      return Scaffold(
        appBar: AppBar(),
        body: Center(
          child: trip.hasError
              ? Text(l10n.dataOpenError)
              : const CircularProgressIndicator(),
        ),
      );
    }
    // The selected day may be gone after the trip got shorter.
    final day = days[(_dayIndex.clamp(1, days.length)) - 1];
    // Details show while what they are about is still there. They close
    // with a day that is gone, with a stop that left the day (moved or
    // deleted, in any way) and with a leg whose two stops are no longer
    // neighbours; otherwise they would stay open, and empty.
    final stopsOfDay = ref.watch(dayStopsProvider(day.id)).value;
    final (openSlot, openLeg) = _openDay != day.id
        ? (null, null)
        : (
            switch (_openSlot) {
              final slot? when stopsOfDay?.hasStop(slot) ?? true => slot,
              _ => null,
            },
            switch (_openLeg) {
              (final from, final to)
                  when stopsOfDay?.hasLeg(from, to) ?? true =>
                (from, to),
              _ => null,
            },
          );
    final currency = summary.currency;
    final segment = Segments.ofDay(segments, day.index);
    final wide = size != WindowSize.compact;

    final dayView = DayView(
      key: _dayView,
      tripId: _tripId,
      day: day,
      days: days,
      segments: segments,
      selectedSlot: wide ? openSlot : null,
      selectedLeg: wide ? openLeg : null,
      onOpenStop: (stop) => _openStop(stop, day, currency),
      onOpenLeg: (leg) => _openLegDetails(leg, day, segment),
      dragOntoDays: size == WindowSize.expanded,
    );
    final daySelector = _DayChips(
      days: days,
      selected: day.index,
      onSelected: _selectDay,
    );
    // Details of a stop or of a leg over the left of the map, on wide
    // screens, the whole height (DESIGN, 6).
    final panel = switch ((openSlot, openLeg)) {
      (final slotId?, _) => StopDetailPanel(
        tripId: _tripId,
        dayId: day.id,
        slotId: slotId,
        currency: currency,
        onClose: _closeDetails,
        // The details close once the stop has left the day, as above: they
        // stay if "Move to…" is cancelled, and come back with "Restore".
        onMove: (stop) =>
            unawaited(_dayView.currentState?.moveToAnotherDay(stop)),
        onDelete: (stop) => unawaited(_dayView.currentState?.deleteStop(stop)),
      ),
      (_, (final from, final to)?) => LegPanel(
        tripId: _tripId,
        dayId: day.id,
        fromSlotId: from,
        toSlotId: to,
        segment: segment,
        onClose: _closeDetails,
      ),
      _ => null,
    };
    final details = panel == null
        ? const SizedBox.shrink()
        : Align(
            alignment: Alignment.centerLeft,
            child: SizedBox(
              width: _detailsWidth,
              height: double.infinity,
              child: Material(
                color: theme.colorScheme.surface,
                shape: Border(
                  right: BorderSide(color: theme.colorScheme.outlineVariant),
                ),
                child: panel,
              ),
            ),
          );
    // On wide screens the map is always there; on phones from the first
    // time it is shown. Kept once built, also when the window narrows.
    _mapBuilt = _mapBuilt || wide;
    final map = TripMap(
      key: _map,
      days: days,
      segments: segments,
      day: day,
      selectedSlot: wide ? openSlot : null,
      selectedLeg: wide ? openLeg : null,
      coveredLeft: wide && panel != null ? _detailsWidth : 0,
      onOpenStop: (stop) => _openStop(stop, day, currency),
      onOpenDay: _selectDay,
      openPlace: _openPlace,
      onOpenPlace: _showPlace,
      onAddPlace: _addPlace,
      layersMenu: _layersMenu,
      addedHere: _addedOnMap,
    );
    final mapAndDetails = Stack(fit: StackFit.expand, children: [map, details]);

    final screen = Scaffold(
      appBar: AppBar(
        // Leaves the trip even with the card of a place open: only the
        // "back" of the system closes that first.
        leading: BackButton(onPressed: _leaveTrip),
        title: Text(summary.name),
        actions: [
          PopupMenuButton<VoidCallback>(
            key: const Key('tripMenu'),
            tooltip: l10n.tripMenu,
            onSelected: (action) => action(),
            itemBuilder: (context) => [
              PopupMenuItem(
                key: const Key('tripEditDates'),
                value: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => EditDatesScreen(tripId: _tripId),
                  ),
                ),
                child: Text(l10n.tripEditDates),
              ),
              PopupMenuItem(
                key: const Key('tripDestinations'),
                value: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => TripDestinationsScreen(tripId: _tripId),
                  ),
                ),
                child: Text(l10n.tripDestinations),
              ),
              PopupMenuItem(
                key: const Key('tripChangeTimezone'),
                value: () => _changeTripTimezone(summary),
                child: Text(l10n.tripTimezoneOfTrip),
              ),
              PopupMenuItem(
                key: const Key('tripRoutePreferences'),
                value: () => showTripRoutePreferences(context, _tripId),
                child: Text(l10n.routePreferences),
              ),
            ],
          ),
          SizedBox(width: size.margin - 8),
        ],
      ),
      body: SafeArea(
        child: switch (size) {
          // Phone: the days as chips above the day, or above the map.
          WindowSize.compact => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              daySelector,
              const Divider(),
              Expanded(
                child: IndexedStack(
                  index: _mapShown ? 1 : 0,
                  sizing: StackFit.expand,
                  children: [dayView, if (_mapBuilt) map],
                ),
              ),
            ],
          ),
          // Tablet or narrow window: the day with its chips, and beside it
          // the map (docs/DESIGN.md, section 7).
          WindowSize.medium => Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                width: _dayColumnWidth,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    daySelector,
                    const Divider(),
                    Expanded(child: dayView),
                  ],
                ),
              ),
              const VerticalDivider(width: 1),
              Expanded(child: mapAndDetails),
            ],
          ),
          // Desktop: days, day and map side by side.
          WindowSize.expanded => Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                width: _railWidth,
                child: _DayRail(
                  days: days,
                  selected: day.index,
                  onSelected: _selectDay,
                  onDropStop: _dropStop,
                ),
              ),
              const VerticalDivider(width: 1),
              SizedBox(width: _dayColumnWidth, child: dayView),
              const VerticalDivider(width: 1),
              Expanded(child: mapAndDetails),
            ],
          ),
        },
      ),
      bottomNavigationBar: wide
          ? null
          : NavigationBar(
              selectedIndex: _mapShown ? 1 : 0,
              onDestinationSelected: (index) => setState(() {
                _mapShown = index == 1;
                _mapBuilt = _mapBuilt || _mapShown;
              }),
              destinations: [
                NavigationDestination(
                  key: const Key('tripTabDays'),
                  icon: const Icon(Icons.view_agenda_outlined),
                  selectedIcon: const Icon(Icons.view_agenda_rounded),
                  label: l10n.tripDays,
                ),
                NavigationDestination(
                  key: const Key('tripTabMap'),
                  icon: const Icon(Icons.map_outlined),
                  selectedIcon: const Icon(Icons.map_rounded),
                  label: l10n.screenMap,
                ),
              ],
            ),
      // On phones the "+" belongs to the days, not to the map.
      floatingActionButton: !wide && _mapShown
          ? null
          : FloatingActionButton(
              key: const Key('addStop'),
              tooltip: l10n.stopAdd,
              onPressed: () => _dayView.currentState?.addStop(),
              child: const Icon(Icons.add_rounded),
            ),
      floatingActionButtonLocation: switch (size) {
        WindowSize.compact => FloatingActionButtonLocation.endFloat,
        // At the bottom of the day column, not at the far right.
        WindowSize.medium => const _DayColumnFab(
          dayColumnRight: _dayColumnWidth,
        ),
        WindowSize.expanded => const _DayColumnFab(
          dayColumnRight: _railWidth + 1 + _dayColumnWidth,
        ),
      },
    );
    final placeOpen = _openPlace != null && (wide || _mapShown);
    final detailsOpen = wide && panel != null;
    return BusyPage(
      busy: _leaving,
      child: PopScope(
        canPop: !placeOpen && !detailsOpen,
        onPopInvokedWithResult: (popped, _) {
          // The list of the layers, if open, closes by itself, and alone.
          if (popped || _layersMenu.isOpen) return;
          unawaited(placeOpen ? _closeDetails() : _leaveTrip());
        },
        child: CallbackShortcuts(
          bindings: {
            if (_openPlace != null || detailsOpen)
              const SingleActivator(LogicalKeyboardKey.escape): _closeDetails,
          },
          // Esc works also when nothing has the focus.
          child: FocusScope(autofocus: true, child: screen),
        ),
      ),
    );
  }
}

/// On wide screens the "+" sits at the bottom of the day column, not at the
/// far right of the window.
class _DayColumnFab extends FloatingActionButtonLocation {
  const _DayColumnFab({required this.dayColumnRight});

  /// Distance of the right edge of the day column from the left of the
  /// window.
  final double dayColumnRight;

  @override
  Offset getOffset(ScaffoldPrelayoutGeometry geometry) {
    final fab = geometry.floatingActionButtonSize;
    final right = dayColumnRight.clamp(0, geometry.scaffoldSize.width);
    return Offset(
      right - fab.width - 16,
      geometry.contentBottom - fab.height - 16,
    );
  }
}

/// The days of the trip as a row of chips, on phones.
class _DayChips extends StatelessWidget {
  const _DayChips({
    required this.days,
    required this.selected,
    required this.onSelected,
  });

  final List<DaySummary> days;
  final int selected;
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Material(
      color: Theme.of(context).colorScheme.surface,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        child: Row(
          children: [
            for (final day in days)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: ChoiceChip(
                  key: Key('day-${day.index}'),
                  label: Text(l10n.dayNumber(day.index)),
                  selected: day.index == selected,
                  showCheckmark: false,
                  onSelected: (_) => onSelected(day.index),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// The days of the trip as a column, on wide screens.
class _DayRail extends StatelessWidget {
  const _DayRail({
    required this.days,
    required this.selected,
    required this.onSelected,
    required this.onDropStop,
  });

  final List<DaySummary> days;
  final int selected;
  final ValueChanged<int> onSelected;

  /// Called when a stop of the day shown is dropped onto another day.
  final void Function(DayStop stop, DaySummary day) onDropStop;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    return Material(
      color: theme.colorScheme.surface,
      child: ListView(
        padding: const EdgeInsets.symmetric(vertical: 8),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
            child: Text(l10n.tripDays, style: theme.textTheme.labelSmall),
          ),
          for (final day in days)
            // A stop dragged over another day lights it up (flow FL9).
            DragTarget<DayStop>(
              onWillAcceptWithDetails: (_) => day.index != selected,
              onAcceptWithDetails: (dragged) => onDropStop(dragged.data, day),
              builder: (context, over, _) => ListTile(
                key: Key('day-${day.index}'),
                dense: true,
                selected: day.index == selected,
                selectedTileColor: theme.colorScheme.primaryContainer,
                selectedColor: theme.colorScheme.onPrimaryContainer,
                // Not the accent of the day shown: the outline marks
                // where the stop goes, without looking selected.
                tileColor: over.isEmpty
                    ? null
                    : theme.colorScheme.surfaceContainerHighest,
                shape: over.isEmpty
                    ? null
                    : Border.all(color: theme.colorScheme.primary, width: 2),
                title: Text(dayTitle(context, day)),
                onTap: () => onSelected(day.index),
              ),
            ),
        ],
      ),
    );
  }
}
