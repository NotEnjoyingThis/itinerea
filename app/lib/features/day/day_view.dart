// SPDX-License-Identifier: GPL-3.0-or-later

import 'dart:async';

import 'package:flutter/gestures.dart'
    show
        GestureMultiDragStartCallback,
        ImmediateMultiDragGestureRecognizer,
        MultiDragGestureRecognizer,
        PointerDeviceKind;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/database/entity_store.dart' show EntityGoneError;
import '../../core/models/ids.dart';
import '../../core/models/place.dart';
import '../../core/models/stop.dart';
import '../../core/models/time.dart';
import '../../core/models/trip.dart';
import '../../core/net/http_transport.dart';
import '../../core/theme/app_theme.dart';
import '../../core/time/timezones.dart';
import '../../core/widgets/messages.dart';
import '../../l10n/generated/app_localizations.dart';
import '../navigate/navigator_links.dart';
import '../navigate/navigator_sheet.dart';
import '../routes/day_routes.dart';
import '../routes/edit_route_screen.dart';
import '../routes/leg_plans_sheet.dart';
import '../trips/timezone_picker_screen.dart';
import '../trips/trip_list.dart';
import '../trips/trip_plan.dart';
import '../trips/trip_providers.dart';
import '../trips/trip_repository.dart';
import '../trips/trip_today.dart';
import 'add_stop_sheet.dart';
import 'day_schedule.dart';
import 'leg_repository.dart';
import 'leg_row.dart';
import 'place_details_actions.dart';
import 'plans_sheet.dart';
import 'schedule_text.dart';
import 'stop_detail_panel.dart';
import 'stop_repository.dart';

/// Name of a day: "Day 3" or "Day 3 · Fri, Mar 14".
String dayTitle(BuildContext context, DaySummary day) {
  final l10n = AppLocalizations.of(context);
  final date = day.date;
  if (date == null) return l10n.dayNumber(day.index);
  final locale = Localizations.localeOf(context).toString();
  return l10n.dayNumberWithDate(
    day.index,
    DateFormat.MMMEd(locale).format(date.toDateTime()),
  );
}

/// The day (S03): its heading and its stops in order, with the legs between
/// them, their times and warnings (F1.3, F1.4). Everything in a trip starts
/// from here and comes back here (PRD 7.1).
// TODO(M5 F1.11): weather in the heading.
class DayView extends ConsumerStatefulWidget {
  /// Creates the view of [day].
  const DayView({
    required this.tripId,
    required this.day,
    required this.days,
    required this.segments,
    required this.selectedSlot,
    required this.selectedLeg,
    required this.onOpenStop,
    required this.onOpenLeg,
    required this.dragOntoDays,
    super.key,
  });

  /// Trip the day belongs to.
  final EntityId tripId;

  /// Day shown.
  final DaySummary day;

  /// Every day of the trip, to move a stop to another one.
  final List<DaySummary> days;

  /// Segments of the trip, to know whether this is a roadtrip day.
  final List<SegmentInfo> segments;

  /// Position whose details are open, highlighted in the list.
  final EntityId? selectedSlot;

  /// Leg whose details are open, by its two positions, highlighted in the
  /// list.
  final (EntityId, EntityId)? selectedLeg;

  /// Called when a stop is tapped.
  final ValueChanged<DayStop> onOpenStop;

  /// Called when a leg is tapped.
  final ValueChanged<DayLeg> onOpenLeg;

  /// True when the days are listed beside the day (desktop): a stop row is
  /// dragged with the mouse onto one of them (flow FL9).
  final bool dragOntoDays;

  @override
  ConsumerState<DayView> createState() => DayViewState();
}

/// State of [DayView]: also offers the actions on a stop to the detail
/// panel, which lives outside the list.
class DayViewState extends ConsumerState<DayView> {
  // Order shown while a reorder is being saved, so that the row does not
  // jump back for a moment.
  List<DayStop>? _reordered;

  // Of the app: a change goes on once the trip is closed, and what it saved
  // is read again.
  late final _container = ProviderScope.containerOf(context, listen: false);

  EntityId get _dayId => widget.day.id;

  Future<StopRepository> get _stops =>
      _container.read(stopRepositoryProvider.future);

  Messages get _messages => _container.read(messagesProvider);

  @override
  void didUpdateWidget(DayView oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Another day is shown: an order kept for the previous one means nothing.
    if (oldWidget.day.id != widget.day.id) _reordered = null;
  }

  /// Makes a change and gives its result; null if it failed, and says so.
  Future<T?> _run<T>(Future<T> Function() change) async {
    T? result;
    await _messages.attempt(() async => result = await change());
    return result;
  }

  /// Opens the "add stop" sheet (flow FL1).
  Future<void> addStop() {
    final dayId = _dayId;
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => AddStopSheet(
        tripId: widget.tripId,
        dayId: dayId,
        onAdd: (stop) => _add(stop, to: dayId),
      ),
    );
  }

  /// Adds [stop] at the end of the day [to] and gives its position;
  /// [onAdded] hears it before the day shows the stop.
  Future<EntityId> _add(
    NewStop stop, {
    required EntityId to,
    ValueChanged<EntityId>? onAdded,
  }) async {
    final language = Localizations.localeOf(context).languageCode;
    final stopId = EntityId.generate();
    final slotId = await (await _stops).addStop(
      tripId: widget.tripId,
      dayId: to,
      stopId: stopId,
      name: stop.name,
      place: stop.place,
    );
    onAdded?.call(slotId);
    _container.invalidate(dayStopsProvider(to));
    if (stop.place?.osmId case final String osmId) {
      fillPlaceDetailsLater(
        _container,
        stopId: stopId,
        osmId: osmId,
        language: language,
      );
    }
    return slotId;
  }

  /// Adds [place], found on a layer of the map (F1.7), at the end of the day
  /// open or, with [askDay], of the one the user chooses; then offers to
  /// undo it. True if it was added; [onAdded] hears its position before the
  /// day shows it.
  Future<bool> addPlace(
    PlaceSnapshot place, {
    required bool askDay,
    required ValueChanged<EntityId> onAdded,
  }) async {
    final l10n = AppLocalizations.of(context);
    final day = askDay ? await _chooseDay(l10n.mapAddToTitle) : widget.day;
    if (day == null || !mounted) return false;
    final slotId = await _run(
      () => _add(NewStop.at(place), to: day.id, onAdded: onAdded),
    );
    if (slotId == null) return false;
    _messages.offer(
      l10n.mapPlaceAdded(place.name, day.index),
      label: l10n.actionUndo,
      // It covers the credits of the map.
      brief: true,
      undo: () => _delete(slotId),
    );
    return true;
  }

  Future<void> _reorder(List<DayStop> stops, int from, int to) async {
    if (to == from) return;
    final dayId = _dayId;
    final moved = stops[from];
    final next = [...stops]
      ..removeAt(from)
      ..insert(to, moved);
    if (widget.selectedLeg case final leg? when !next.hasLeg(leg.$1, leg.$2)) {
      // Its details close: its two stops are no longer neighbours.
      if (!await _messages.leave(context, of: leg) || !mounted) return;
    }
    setState(() => _reordered = next);
    await _run(
      () async =>
          (await _stops).moveStop(moved.slotId, toDayId: dayId, toIndex: to),
    );
    // Wait for the saved order before dropping the temporary one.
    _container.invalidate(dayStopsProvider(dayId));
    await _container.read(dayStopsProvider(dayId).future);
    if (mounted) setState(() => _reordered = null);
  }

  /// Asks which of the other days, under [title].
  Future<DaySummary?> _chooseDay(String title) =>
      showModalBottomSheet<DaySummary>(
        context: context,
        useSafeArea: true,
        builder: (context) => SafeArea(
          child: ListView(
            shrinkWrap: true,
            children: [
              ListTile(
                title: Text(
                  title,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
              for (final day in widget.days)
                if (day.id != _dayId)
                  ListTile(
                    key: Key('moveToDay-${day.index}'),
                    leading: const Icon(Icons.event_rounded),
                    title: Text(dayTitle(context, day)),
                    onTap: () => Navigator.of(context).pop(day),
                  ),
            ],
          ),
        ),
      );

  /// Asks which day to move [stop] to, then moves it there (flow FL9).
  Future<void> moveToAnotherDay(DayStop stop) async {
    final target = await _chooseDay(AppLocalizations.of(context).stopMoveToDay);
    if (target != null) await moveToDay(stop, target);
  }

  /// Moves [stop] to the end of [target] (flow FL9): chosen with "Move
  /// to…", or dragged onto the day on a desktop.
  Future<void> moveToDay(DayStop stop, DaySummary target) async {
    final dayId = _dayId;
    if (target.id == dayId) return;
    // Its details close once it has left the day, or those of a leg from it
    // or to it.
    final slotId = stop.slotId;
    final open = switch (widget.selectedLeg) {
      final leg? when leg.$1 == slotId || leg.$2 == slotId => leg,
      _ => slotId,
    };
    if (!await _messages.leave(context, of: open) || !mounted) return;
    await _run(() async {
      // A position past the end means "at the end".
      await (await _stops).moveStop(
        slotId,
        toDayId: target.id,
        toIndex: 1 << 20,
      );
      _container
        ..invalidate(dayStopsProvider(dayId))
        ..invalidate(dayStopsProvider(target.id));
    });
  }

  /// Deletes [stop] and offers to bring it back (PRD 9.5).
  Future<void> deleteStop(DayStop stop) async {
    final l10n = AppLocalizations.of(context);
    final tripId = widget.tripId;
    final dayId = _dayId;
    final slotId = stop.slotId;
    if (!await _messages.attempt(() => _delete(slotId))) return;
    _messages.offer(
      l10n.stopDeleted(stop.name),
      undo: () async {
        // Its day may have gone, with a shorter trip: the last one takes it.
        final days = await _container.read(tripDaysProvider(tripId).future);
        final gone = !days.any((day) => day.id == dayId);
        await (await _stops).restoreStop(
          slotId,
          toDayId: gone ? days.last.id : null,
        );
        if (gone) _messages.say(l10n.mapPlaceAdded(stop.name, days.last.index));
        _container.invalidate(dayStopsProvider);
      },
    );
  }

  /// Deletes a stop, with what is written in its details: it is saved first,
  /// since a deleted stop takes no changes and "Restore" brings it back too.
  /// What cannot be saved is lost, and nobody is asked.
  Future<void> _delete(EntityId slotId) async {
    await _messages.saveFields(of: slotId);
    try {
      await (await _stops).deleteStop(slotId);
    } on EntityGoneError {
      // Gone already, as asked.
    }
    _messages.giveUp(of: slotId);
    // Every day: the stop may have moved in the meantime.
    _container.invalidate(dayStopsProvider);
  }

  Future<void> _stopMenu(DayStop stop) async {
    final l10n = AppLocalizations.of(context);
    final action = await showModalBottomSheet<VoidCallback>(
      context: context,
      useSafeArea: true,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              title: Text(
                stop.name,
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
            if (widget.days.length > 1)
              ListTile(
                key: const Key('menuMoveStop'),
                leading: const Icon(Icons.drive_file_move_outline),
                title: Text(l10n.stopMoveToDay),
                onTap: () =>
                    Navigator.of(context).pop(() => moveToAnotherDay(stop)),
              ),
            ListTile(
              key: const Key('menuDeleteStop'),
              leading: const Icon(Icons.delete_outline_rounded),
              title: Text(
                stop.planCount > 1
                    ? l10n.stopDeleteAllPlans
                    : l10n.actionDelete,
              ),
              onTap: () => Navigator.of(context).pop(() => deleteStop(stop)),
            ),
          ],
        ),
      ),
    );
    action?.call();
  }

  Future<void> _changeKind(SegmentType type) async {
    final l10n = AppLocalizations.of(context);
    VehicleKind? vehicle;
    if (type == SegmentType.roadtrip) {
      vehicle = await showModalBottomSheet<VehicleKind>(
        context: context,
        useSafeArea: true,
        builder: (context) => SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                title: Text(
                  l10n.vehicleQuestion,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
              ListTile(
                key: const Key('roadtripByCar'),
                leading: const Icon(Icons.directions_car_rounded),
                title: Text(l10n.vehicleCar),
                onTap: () => Navigator.of(context).pop(VehicleKind.car),
              ),
              ListTile(
                key: const Key('roadtripByMotorbike'),
                leading: const Icon(Icons.two_wheeler_rounded),
                title: Text(l10n.vehicleMotorbike),
                onTap: () => Navigator.of(context).pop(VehicleKind.motorbike),
              ),
            ],
          ),
        ),
      );
      if (vehicle == null) return;
    }
    await _run(() async {
      final trips = await _container.read(tripRepositoryProvider.future);
      await trips.changeTypeFromDay(
        widget.tripId,
        dayIndex: widget.day.index,
        type: type,
        vehicleKind: vehicle,
      );
      _container.invalidate(tripSegmentsProvider(widget.tripId));
    });
  }

  Future<void> _changeDayStart() async {
    final current = widget.day.startTime ?? defaultDayStart;
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: current.hour, minute: current.minute),
      helpText: AppLocalizations.of(context).dayStart,
    );
    if (picked == null) return;
    await _run(() async {
      final trips = await _container.read(tripRepositoryProvider.future);
      await trips.setDayStart(_dayId, LocalTime(picked.hour, picked.minute));
      _container.invalidate(tripDaysProvider(widget.tripId));
    });
  }

  Future<void> _changeTimezone() async {
    final picked = await Navigator.of(context).push(
      MaterialPageRoute<String>(
        builder: (_) => TimezonePickerScreen(selected: widget.day.timezone),
      ),
    );
    if (picked == null) return;
    await _run(() async {
      final trips = await _container.read(tripRepositoryProvider.future);
      await trips.setDayTimezone(_dayId, picked);
      // The summaries hold the zones of the days, to know which is today.
      _container
        ..invalidate(tripDaysProvider(widget.tripId))
        ..invalidate(tripProvider(widget.tripId))
        ..invalidate(tripSummariesProvider);
    });
  }

  /// Whether the day shown is today, by the rule of the whole app.
  bool _isToday() {
    final now = tripNow(
      widget.days.firstOrNull?.date,
      [for (final day in widget.days) day.timezone],
      now: ref.read(nowProvider)(),
      phoneDate: ref.read(todayProvider)(),
    );
    return now != null && now.isToday && now.day == widget.day.index;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final stops = ref.watch(dayStopsProvider(_dayId));
    final segment = Segments.ofDay(widget.segments, widget.day.index);
    final isRoadtrip = segment.type == SegmentType.roadtrip;
    final deviceTimezone = ref.watch(deviceTimezoneProvider).value;
    final shown = _reordered ?? stops.value ?? const <DayStop>[];
    // Read after the stops. Until they are, the times would leave them out:
    // the list waits for them. If they cannot be read, the times leave them
    // out and the heading says so (T4); the stops show without them.
    final legs = ref.watch(dayLegsProvider(_dayId));
    final legsFailed = legs is AsyncError;
    final legsRead = legs.hasValue && !legsFailed;
    final schedule = scheduleDay(
      stops: shown,
      date: widget.day.date,
      dayStart: widget.day.startTime,
      legs: legsRead ? legs.requireValue : const [],
      segment: segment,
    );
    final withoutDuration = legsRead ? legsWithoutDuration(schedule) : 0;
    // The whole day in a navigation app (F1.12). Without its legs the means
    // are not known, and a flight would look like a way to drive.
    // Asked when the menu opens and again at the tap: midnight may pass.
    DayToOpen toOpenNow() =>
        dayToOpen(legsRead ? schedule : const [], isToday: _isToday());
    String? whyNotOpen(DayToOpen toOpen) => legsFailed
        ? l10n.dayOpenLegsUnread
        : switch (toOpen.problem) {
            // Off while they are read, with nothing to explain.
            _ when !legsRead => null,
            null => null,
            DayProblem.onlyFlights => l10n.dayOpenOnlyFlights,
            DayProblem.fewStops when toOpen.visited > 0 =>
              l10n.dayOpenFewStopsToday,
            DayProblem.fewStops => l10n.dayOpenFewStops,
          };
    void openInNavigator() {
      final toOpen = toOpenNow();
      if (whyNotOpen(toOpen) case final reason?) return _messages.say(reason);
      unawaited(
        showNavigatorSheet(
          context,
          RouteTarget(
            title: dayTitle(context, widget.day),
            sections: toOpen.sections,
            withoutPosition: toOpen.withoutPosition,
            visited: toOpen.visited,
          ),
        ),
      );
    }

    // Watched while the day is shown: its routes are calculated meanwhile.
    final routesOf = dayRoutesProvider((tripId: widget.tripId, dayId: _dayId));
    final routes = ref.watch(routesOf);
    // The legend of "≈" goes with calculated durations only.
    final calculated = schedule.any(
      (stop) => stop.legBefore?.leg.countsRoute(stop.legBefore?.mode) ?? false,
    );

    // Heading of the day. The rows under the title hold what is known about
    // the day: when it starts, the kind of trip, the time zone and, from M5,
    // the weather and the lodging of the night ("to be decided" when there
    // is none, never a warning). It scrolls with the stops: on a small phone
    // with large text a fixed heading would take half of the screen.
    final heading = Container(
      color: theme.colorScheme.surface,
      padding: const EdgeInsets.fromLTRB(16, 12, 4, 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Semantics(
                  header: true,
                  child: Text(
                    dayTitle(context, widget.day),
                    key: const Key('dayTitle'),
                    style: theme.textTheme.titleLarge,
                  ),
                ),
                const SizedBox(height: 4),
                Wrap(
                  spacing: 12,
                  runSpacing: 4,
                  children: [
                    _Fact(
                      key: const Key('dayStart'),
                      icon: Icons.wb_sunny_outlined,
                      text: l10n.dayStartsAt(
                        formatClock(
                          context,
                          (widget.day.startTime ?? defaultDayStart).minuteOfDay,
                        ),
                      ),
                    ),
                    // Legs without a duration count 0 in the times (T4).
                    if (withoutDuration > 0)
                      _Fact(
                        key: const Key('dayLegsWithoutDuration'),
                        icon: Icons.info_outline_rounded,
                        text: l10n.dayLegsWithoutDuration(withoutDuration),
                      ),
                    if (legsFailed)
                      _Fact(
                        key: const Key('dayLegsUnread'),
                        icon: Icons.info_outline_rounded,
                        text: l10n.dayLegsUnread,
                      ),
                    if (isRoadtrip)
                      _Fact(
                        key: const Key('dayRoadtrip'),
                        icon: segment.vehicleKind == VehicleKind.motorbike
                            ? Icons.two_wheeler_rounded
                            : Icons.directions_car_rounded,
                        text: segment.vehicleKind == VehicleKind.motorbike
                            ? l10n.dayRoadtripMotorbike
                            : l10n.dayRoadtripCar,
                      ),
                    if (deviceTimezone != null &&
                        widget.day.timezone != deviceTimezone)
                      _Fact(
                        key: const Key('dayTimezoneNote'),
                        icon: Icons.schedule_rounded,
                        text: l10n.dayTimezoneNote(
                          widget.day.timezone.replaceAll('_', ' '),
                        ),
                      ),
                  ],
                ),
                if (routes.stoppedBy case final reason?)
                  Wrap(
                    key: const Key('dayRoutesStopped'),
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      _Fact(
                        icon: Icons.cloud_off_rounded,
                        text: reason == ServiceFailureKind.busy
                            ? l10n.dayRoutesBusy
                            : l10n.dayRoutesNoConnection,
                      ),
                      TextButton(
                        key: const Key('dayRoutesRetry'),
                        onPressed: ref.read(routesOf.notifier).retry,
                        child: Text(l10n.retry),
                      ),
                    ],
                  ),
              ],
            ),
          ),
          PopupMenuButton<VoidCallback>(
            key: const Key('dayMenu'),
            tooltip: l10n.dayMenu,
            icon: const Icon(Icons.more_horiz_rounded),
            onSelected: (action) => action(),
            itemBuilder: (context) {
              final reason = whyNotOpen(toOpenNow());
              return [
                PopupMenuItem(
                  key: const Key('dayOpenInNavigator'),
                  enabled: legsRead && reason == null,
                  value: openInNavigator,
                  child: reason == null
                      ? Text(l10n.openInNavigator)
                      : Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(l10n.openInNavigator),
                            Text(
                              reason,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                ),
                PopupMenuItem(
                  key: const Key('dayChangeKind'),
                  value: () => _changeKind(
                    isRoadtrip ? SegmentType.itinerary : SegmentType.roadtrip,
                  ),
                  child: Text(
                    isRoadtrip
                        ? l10n.dayFromHereItinerary
                        : l10n.dayFromHereRoadtrip,
                  ),
                ),
                PopupMenuItem(
                  key: const Key('dayChangeStart'),
                  value: _changeDayStart,
                  child: Text(l10n.dayStart),
                ),
                PopupMenuItem(
                  key: const Key('dayChangeTimezone'),
                  value: _changeTimezone,
                  child: Text(l10n.dayTimezone),
                ),
              ];
            },
          ),
        ],
      ),
    );

    // What fills the rest of the screen when there is no list to show.
    Widget fill(Widget child) =>
        SliverFillRemaining(hasScrollBody: false, child: child);

    return CustomScrollView(
      slivers: [
        SliverToBoxAdapter(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [heading, const Divider()],
          ),
        ),
        switch (stops) {
          AsyncError() => fill(Center(child: Text(l10n.dataOpenError))),
          AsyncLoading() when shown.isEmpty => fill(
            const Center(child: CircularProgressIndicator()),
          ),
          _ when shown.isEmpty => fill(_EmptyDay(onAdd: addStop)),
          _ when !legsRead && !legsFailed => fill(
            const Center(child: CircularProgressIndicator()),
          ),
          _ => SliverPadding(
            // Also room for the "+" button under the last stop.
            padding: EdgeInsets.only(top: 4, bottom: messageRoom(context)),
            sliver: SliverMainAxisGroup(
              slivers: [
                SliverReorderableList(
                  itemCount: shown.length,
                  // The target index already takes the removed row into account.
                  onReorderItem: (from, to) => _reorder(shown, from, to),
                  proxyDecorator: _lifted,
                  itemBuilder: (context, index) {
                    final stop = shown[index];
                    final leg = schedule[index].legBefore;
                    final row = _StopRow(
                      scheduled: schedule[index],
                      index: index,
                      selected: stop.slotId == widget.selectedSlot,
                      onTap: () => widget.onOpenStop(stop),
                      onLongPress: () => _stopMenu(stop),
                      onOpenPlans: () => showPlans(
                        context,
                        tripId: widget.tripId,
                        dayId: _dayId,
                        stop: stop,
                      ),
                    );
                    // The leg that leads to a stop goes with it: the list
                    // moves stops, and the legs follow the new order.
                    return Column(
                      key: ValueKey(stop.slotId.value),
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (leg != null && legsRead)
                          LegRow(
                            scheduled: leg,
                            routeStatus:
                                routes.statuses[leg.leg.routeRequest(leg.mode)],
                            selected:
                                widget.selectedLeg ==
                                (leg.leg.from.slotId, leg.leg.to.slotId),
                            onTap: () => widget.onOpenLeg(leg.leg),
                            onEditRoute: () => openEditRoute(
                              context,
                              tripId: widget.tripId,
                              dayId: _dayId,
                              leg: leg.leg,
                              segment: segment,
                              // The leg starts from the stop before.
                              number: index,
                            ),
                            onOpenPlans: () => showLegPlans(
                              context,
                              tripId: widget.tripId,
                              dayId: _dayId,
                              leg: leg.leg,
                              segment: segment,
                            ),
                          ),
                        if (widget.dragOntoDays) _draggable(stop, row) else row,
                      ],
                    );
                  },
                ),
                if (calculated)
                  const SliverToBoxAdapter(child: _RoutesLegend()),
              ],
            ),
          ),
        },
      ],
    );
  }

  /// A stop row that the mouse drags onto a day of the column beside the
  /// list (flow FL9). The handle still reorders the day, and a finger still
  /// scrolls the list: only a mouse starts this drag.
  static Widget _draggable(DayStop stop, Widget row) => _MouseDraggable(
    data: stop,
    dragAnchorStrategy: pointerDragAnchorStrategy,
    feedback: _DraggedStop(stop.name),
    childWhenDragging: Opacity(opacity: 0.4, child: row),
    child: row,
  );

  /// A row being dragged floats above the others: the one place where a
  /// shadow is used in a list (docs/DESIGN.md, section 4).
  static Widget _lifted(Widget child, int index, Animation<double> animation) =>
      AnimatedBuilder(
        animation: animation,
        builder: (context, child) => Material(
          elevation: 6 * Curves.easeInOut.transform(animation.value),
          child: child,
        ),
        child: child,
      );
}

/// One fact about the day in its heading: an icon and a few words.
class _Fact extends StatelessWidget {
  const _Fact({required this.icon, required this.text, super.key});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 18, color: theme.colorScheme.onSurfaceVariant),
        const SizedBox(width: 4),
        Flexible(child: Text(text, style: theme.textTheme.bodySmall)),
      ],
    );
  }
}

/// What "≈" means, under a day with calculated durations (T4).
class _RoutesLegend extends StatelessWidget {
  const _RoutesLegend();

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final service = l10n.routingServiceName;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      child: Text(
        l10n.dayRoutesLegend(service),
        key: const Key('dayRoutesLegend'),
        semanticsLabel: l10n.dayRoutesLegendSpoken(service),
        style: theme.textTheme.bodySmall?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }
}

/// A day without stops: what is missing and how to add it (PRD 7.7).
class _EmptyDay extends StatelessWidget {
  const _EmptyDay({required this.onAdd});

  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    // The day scrolls as a whole: no scroll view of its own here.
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.place_outlined,
              size: 48,
              color: theme.colorScheme.onSurfaceVariant,
            ),
            const SizedBox(height: 16),
            Text(l10n.stopsEmptyTitle, style: theme.textTheme.titleLarge),
            const SizedBox(height: 8),
            Text(l10n.stopsEmptyBody, textAlign: TextAlign.center),
            const SizedBox(height: 24),
            FilledButton.icon(
              key: const Key('addFirstStop'),
              onPressed: onAdd,
              icon: const Icon(Icons.add_rounded),
              label: Text(l10n.stopAdd),
            ),
          ],
        ),
      ),
    );
  }
}

/// A [Draggable] that only a mouse starts.
class _MouseDraggable extends Draggable<DayStop> {
  const _MouseDraggable({
    required super.data,
    required super.dragAnchorStrategy,
    required super.feedback,
    required super.childWhenDragging,
    required super.child,
  });

  @override
  MultiDragGestureRecognizer createRecognizer(
    GestureMultiDragStartCallback onStart,
  ) => ImmediateMultiDragGestureRecognizer(
    supportedDevices: const {PointerDeviceKind.mouse},
  )..onStart = onStart;
}

/// What follows the mouse while a stop is dragged onto a day: its name on a
/// lifted card, like a row being reordered.
class _DraggedStop extends StatelessWidget {
  const _DraggedStop(this.name);

  final String name;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Material(
      key: const Key('draggedStop'),
      elevation: 6,
      color: theme.colorScheme.surfaceContainerHigh,
      borderRadius: BorderRadius.circular(AppTheme.radiusMedium),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 280),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.drag_indicator_rounded, size: 18),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleSmall,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A stop in the day: one row, not a card, that starts with its time; free
/// time before it and its warnings go with it (docs/DESIGN.md, F1.3).
class _StopRow extends StatelessWidget {
  const _StopRow({
    required this.scheduled,
    required this.index,
    required this.selected,
    required this.onTap,
    required this.onLongPress,
    required this.onOpenPlans,
  });

  final ScheduledStop scheduled;
  final int index;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback onLongPress;
  final VoidCallback onOpenPlans;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final colors = ItinereaColors.of(context);
    final stop = scheduled.stop;
    final start = scheduled.start;
    final quiet = theme.colorScheme.onSurfaceVariant;
    final done = stop.status != StopStatus.planned;
    // Room for the widest time: "10:00 AM" needs more than "10:00".
    final twelveHours =
        hourFormat(
          of: MaterialLocalizations.of(context).timeOfDayFormat(
            alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context),
          ),
        ) ==
        HourFormat.h;
    final marks = [
      if (stop.timeFixed && start != null)
        Icon(Icons.lock_rounded, size: 14, semanticLabel: l10n.stopTimeFixed),
      if (stop.status == StopStatus.visited)
        Icon(
          Icons.check_circle_rounded,
          size: 14,
          color: colors.done,
          semanticLabel: l10n.stopStatusVisited,
        ),
      if (stop.status == StopStatus.skipped)
        Icon(
          Icons.remove_circle_outline_rounded,
          size: 18,
          color: quiet,
          semanticLabel: l10n.stopStatusSkipped,
        ),
    ];
    // Opens the plans (flow FL2): 48 dp to touch, and a name that says what
    // it does to screen readers.
    final plansChip = stop.planCount > 1
        ? ActionChip(
            key: Key('plans-${stop.slotId.value}'),
            avatar: const Icon(Icons.swap_horiz_rounded, size: 18),
            label: Text(
              '+${stop.planCount - 1}',
              semanticsLabel: l10n.stopAlternatives(stop.planCount - 1),
            ),
            // A compact density would cut the 48 dp to 40.
            materialTapTargetSize: MaterialTapTargetSize.padded,
            onPressed: onOpenPlans,
          )
        : null;
    final clock = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (start != null)
          timesText(
            context,
            (clock) => clock(start),
            key: Key('stopStart-${stop.slotId.value}'),
            style: AppTheme.numbers(context)
                .copyWith(color: done ? quiet : null),
          ),
        if (marks.isNotEmpty) ...[const SizedBox(width: 4), ...marks],
      ],
    );
    final name = Text(
      stop.name,
      style: done ? theme.textTheme.titleSmall!.copyWith(color: quiet) : null,
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        // A row narrow for its text keeps the width for the name: the chip
        // goes under the duration instead of beside the handle.
        final narrow =
            constraints.maxWidth / MediaQuery.textScalerOf(context).scale(1) <
            300;
        return Material(
          color: selected
              ? theme.colorScheme.surfaceContainerHighest
              : theme.colorScheme.surface,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (scheduled.freeBefore > 0)
                FreeTimeLine(
                  scheduled.freeBefore,
                  key: Key('freeTime-${stop.slotId.value}'),
                ),
              ListTile(
                key: Key('stop-${stop.slotId.value}'),
                contentPadding: const EdgeInsets.only(left: 16, right: 4),
                // The time first, in a column of its own, so that the times of a
                // day line up: travellers look for "when" (docs/DESIGN.md).
                // The lock and the status go beside the time (DESIGN §6): under
                // it they would not fit the height of a row with large text.
                // In a row narrow for its text the time goes above the name,
                // which then has the whole width and wraps by words.
                leading: narrow
                    ? null
                    : ConstrainedBox(
                        constraints: BoxConstraints(
                          minWidth: MediaQuery.textScalerOf(context)
                              .scale(twelveHours ? 96 : 72),
                        ),
                        child: clock,
                      ),
                title: narrow
                    ? Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [clock, name],
                      )
                    : name,
                subtitle: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(formatDuration(l10n, stop.durationMin)),
                    if (narrow) ?plansChip,
                    for (final warning in scheduled.warnings)
                      WarningLine.of(context, warning),
                  ],
                ),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (!narrow) ?plansChip,
                    ReorderableDragStartListener(
                      index: index,
                      child: Tooltip(
                        message: l10n.stopDragHandle,
                        child: SizedBox(
                          key: Key('drag-${stop.slotId.value}'),
                          width: 48,
                          height: 48,
                          child: Icon(
                            Icons.drag_handle_rounded,
                            semanticLabel: l10n.stopDragHandle,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                onTap: onTap,
                onLongPress: onLongPress,
              ),
            ],
          ),
        );
      },
    );
  }
}
