// SPDX-License-Identifier: GPL-3.0-or-later

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/models/ids.dart';
import '../../core/models/money.dart';
import '../../core/models/money_text.dart';
import '../../core/models/place.dart';
import '../../core/models/stop.dart';
import '../../core/models/time.dart';
import '../../core/models/web_address.dart';
import '../../core/net/http_transport.dart';
import '../../core/providers/place_details_lookup.dart';
import '../../core/providers/service_providers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/commit_field.dart';
import '../../core/widgets/honesty_label.dart';
import '../../core/widgets/messages.dart';
import '../../core/widgets/open_link_buttons.dart';
import '../../l10n/generated/app_localizations.dart';
import '../navigate/navigator_links.dart';
import '../navigate/navigator_sheet.dart';
import '../trips/trip_plan.dart';
import '../trips/trip_providers.dart';
import 'add_stop_sheet.dart';
import 'day_schedule.dart';
import 'place_details_actions.dart';
import 'plans_sheet.dart';
import 'schedule_text.dart';
import 'stop_repository.dart';

/// A duration in words: "45 min", "2 h", "1 h 30 min".
String formatDuration(AppLocalizations l10n, int minutes) {
  final hours = minutes ~/ 60;
  final rest = minutes % 60;
  if (hours == 0) return l10n.durationMinutes(rest);
  if (rest == 0) return l10n.durationHours(hours);
  return l10n.durationHoursMinutes(hours, rest);
}

/// Why [text] cannot be saved as a web address; null if it can, or if empty.
String? _webAddressProblem(AppLocalizations l10n, String text) {
  if (text.trim().isEmpty) return null;
  final address = parseWebAddress(text);
  if (address == null) return l10n.stopLinkInvalid;
  return address.toString().length > maxWebAddressLength
      ? l10n.webAddressTooLong(maxWebAddressLength)
      : null;
}

/// Details of a stop (S04): its warnings, "Navigate here" (F1.12), name,
/// duration, time and the lock that fixes it, status, opening hours and
/// contacts of its place, estimated cost, note and links, each saved as soon
/// as it changes; and the actions on the stop.
///
/// Shown as a panel from the bottom on phones and beside the day on wide
/// screens (PRD 7.1).
// TODO(M5 F1.8): attachments.
class StopDetailPanel extends ConsumerWidget {
  /// Creates the details of the stop at [slotId] of [dayId].
  const StopDetailPanel({
    required this.tripId,
    required this.dayId,
    required this.slotId,
    required this.currency,
    required this.onClose,
    required this.onMove,
    required this.onDelete,
    super.key,
  });

  /// Trip the stop belongs to.
  final EntityId tripId;

  /// Day the stop is in.
  final EntityId dayId;

  /// Position of the stop.
  final EntityId slotId;

  /// ISO 4217 code of the currency of the trip, for the estimated cost.
  final String currency;

  /// Closes the panel.
  final VoidCallback onClose;

  /// Asks to move the stop to another day.
  final ValueChanged<DayStop> onMove;

  /// Asks to delete the stop.
  final ValueChanged<DayStop> onDelete;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final read = ref.watch(dayStopsProvider(dayId));
    final dayStops = read.value ?? const [];
    final stop = dayStops
        .where((candidate) => candidate.slotId == slotId)
        .firstOrNull;
    // The stop was deleted or moved to another day: nothing to show.
    if (stop == null) return const SizedBox.shrink();
    final day = ref
        .watch(tripDaysProvider(tripId))
        .value
        ?.where((candidate) => candidate.id == dayId)
        .firstOrNull;
    final legs = ref.watch(dayLegsProvider(dayId));
    // The trip screen shows its days once their segments are read: the
    // panel never opens before.
    final segments = ref.watch(tripSegmentsProvider(tripId)).value ?? const [];
    final segment = segments.isEmpty || day == null
        ? null
        : Segments.ofDay(segments, day.index);
    final schedule = scheduleDay(
      stops: dayStops,
      date: day?.date,
      dayStart: day?.startTime,
      legs: segment == null ? const [] : legs.value ?? const [],
      segment: segment,
    );
    final index = schedule.indexWhere(
      (candidate) => candidate.stop.slotId == slotId,
    );
    final scheduled = schedule[index];
    final start = scheduled.start;

    // Taken now, not when the change is saved: a field also saves when it
    // loses the focus, which happens while the panel is being closed, and
    // by then this widget may be gone.
    final messages = ref.read(messagesProvider);
    final container = ProviderScope.containerOf(context, listen: false);

    Future<bool> change(
      Future<void> Function(StopRepository stops) action,
    ) async {
      final saved = await messages.attempt(
        () async => action(await container.read(stopRepositoryProvider.future)),
      );
      container.invalidate(dayStopsProvider(dayId));
      return saved;
    }

    final language = Localizations.localeOf(context).languageCode;

    // "Find the place" (F1.2): the stop keeps its name and gets the place,
    // then its hours and contacts as when a place is added.
    Future<void> setPlace(PlaceSnapshot place) async {
      final stops = await container.read(stopRepositoryProvider.future);
      await stops.setPlace(stop.stopId, place);
      container.invalidate(dayStopsProvider(dayId));
      if (place.osmId case final String osmId) {
        fillPlaceDetailsLater(
          container,
          stopId: stop.stopId,
          osmId: osmId,
          language: language,
        );
      }
    }

    Future<void> findPlace() => showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => AddStopSheet(
        tripId: tripId,
        dayId: dayId,
        name: stop.name,
        onAdd: (stop) => setPlace(stop.place!),
      ),
    );

    // A time chosen by hand fixes the stop there (F1.3).
    Future<void> chooseTime(int start) async {
      final picked = await showTimePicker(
        context: context,
        initialTime: TimeOfDay(hour: start ~/ 60 % 24, minute: start % 60),
        helpText: l10n.stopTime,
      );
      if (picked == null) return;
      await change(
        (stops) => stops.setStartTime(
          stop.stopId,
          LocalTime(picked.hour, picked.minute),
        ),
      );
    }

    final digits =
        NumberFormat.simpleCurrency(name: currency).decimalDigits ?? 2;
    // Read now: a field also saves while it goes away.
    final separator = NumberFormat.decimalPattern(
      Localizations.localeOf(context).toString(),
    ).symbols.DECIMAL_SEP;
    String costText(int amountMinor) => MoneyText.format(
      amountMinor,
      decimalDigits: digits,
      separator: separator,
    );

    return SingleChildScrollView(
      key: Key('stopDetail-${slotId.value}'),
      padding: EdgeInsets.fromLTRB(16, 8, 16, messageRoom(context)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // With alternatives, which plan these details are of.
                    if (stop.planCount > 1)
                      Text(
                        l10n.planLabel(stop.plan.letter),
                        key: const Key('stopPlanLetter'),
                        style: theme.textTheme.labelSmall,
                      ),
                    Semantics(
                      header: true,
                      child: Text(
                        stop.name,
                        style: theme.textTheme.titleMedium,
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                key: const Key('closeStopDetail'),
                tooltip: l10n.actionClose,
                onPressed: onClose,
                icon: const Icon(Icons.close_rounded),
              ),
            ],
          ),
          if (stop.place?.address case final String address)
            Text(
              address,
              key: const Key('stopAddress'),
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          for (final warning in scheduled.warnings)
            WarningLine.of(context, warning),
          const SizedBox(height: 8),
          NavigateButton(
            stop: stop,
            // Without the legs the means is not known.
            mode: legs.hasValue && legs is! AsyncError
                ? modeTo(schedule, index, segment)
                : null,
            label: l10n.navigateHere,
          ),
          const SizedBox(height: 16),
          _CommitField(
            key: const Key('stopName'),
            label: l10n.stopNameLabel,
            value: stop.name,
            capitalization: TextCapitalization.sentences,
            validate: (text) =>
                text.trim().isEmpty ? l10n.stopNameMissing : null,
            onCommit: (text) =>
                change((stops) => stops.rename(stop.stopId, text)),
          ),
          const SizedBox(height: 20),
          Text(l10n.stopDuration, style: theme.textTheme.labelSmall),
          const SizedBox(height: 4),
          Row(
            children: [
              IconButton.outlined(
                key: const Key('stopShorter'),
                tooltip: l10n.stopShorter,
                onPressed: stop.durationMin >= 15
                    ? () => change(
                        (stops) => stops.setDuration(
                          stop.stopId,
                          stop.durationMin - 15,
                        ),
                      )
                    : null,
                icon: const Icon(Icons.remove_rounded),
              ),
              Expanded(
                child: Text(
                  formatDuration(l10n, stop.durationMin),
                  key: const Key('stopDurationValue'),
                  textAlign: TextAlign.center,
                  style: theme.textTheme.titleSmall,
                ),
              ),
              IconButton.outlined(
                key: const Key('stopLonger'),
                tooltip: l10n.stopLonger,
                onPressed:
                    stop.durationMin + 15 <= StopRepository.maxDurationMin
                    ? () => change(
                        (stops) => stops.setDuration(
                          stop.stopId,
                          stop.durationMin + 15,
                        ),
                      )
                    : null,
                icon: const Icon(Icons.add_rounded),
              ),
            ],
          ),
          // A skipped stop takes no time: it has none to show.
          if (start != null) ...[
            const SizedBox(height: 20),
            Text(l10n.stopTime, style: theme.textTheme.labelSmall),
            const SizedBox(height: 4),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                // With large text the times may need two lines.
                Flexible(
                  child: Tooltip(
                    message: l10n.stopSetTime,
                    child: TextButton(
                      key: const Key('stopTime'),
                      onPressed: () => chooseTime(start),
                      child: timesText(
                        context,
                        (clock) =>
                            l10n.stopTimes(clock(start), clock(scheduled.end!)),
                        style: AppTheme.numbers(context),
                      ),
                    ),
                  ),
                ),
                IconButton(
                  key: const Key('stopTimeLock'),
                  tooltip: stop.timeFixed
                      ? l10n.stopUnfixTime
                      : l10n.stopFixTime,
                  isSelected: stop.timeFixed,
                  onPressed: () => change(
                    (stops) => stops.setStartTime(
                      stop.stopId,
                      // After midnight too: the day reads it as a time of
                      // the next day (PRD F1.3).
                      stop.timeFixed
                          ? null
                          : LocalTime(start ~/ 60 % 24, start % 60),
                    ),
                  ),
                  icon: const Icon(Icons.lock_open_rounded),
                  selectedIcon: const Icon(Icons.lock_rounded),
                ),
              ],
            ),
            // Without the legs the times leave them out, as the day says.
            if (legs is AsyncError)
              Text(
                l10n.dayLegsUnread,
                key: const Key('stopLegsUnread'),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
          ],
          const SizedBox(height: 20),
          Text(l10n.stopStatus, style: theme.textTheme.labelSmall),
          const SizedBox(height: 4),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final (status, label) in [
                (StopStatus.planned, l10n.stopStatusPlanned),
                (StopStatus.visited, l10n.stopStatusVisited),
                (StopStatus.skipped, l10n.stopStatusSkipped),
              ])
                ChoiceChip(
                  key: Key('stopStatus-${status.name}'),
                  label: Text(label),
                  selected: stop.status == status,
                  showCheckmark: false,
                  onSelected: (_) =>
                      change((stops) => stops.setStatus(stop.stopId, status)),
                ),
            ],
          ),
          const SizedBox(height: 12),
          // The plans of the stop, also to add the first alternative (F1.6).
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton.icon(
              key: const Key('stopPlans'),
              onPressed: () =>
                  showPlans(context, tripId: tripId, dayId: dayId, stop: stop),
              icon: const Icon(Icons.swap_horiz_rounded),
              label: Text(l10n.stopPlans(stop.planCount - 1)),
            ),
          ),
          if (stop.place case final PlaceSnapshot place) ...[
            const SizedBox(height: 20),
            _PlaceInfo(
              stop: stop,
              place: place,
              reading: read.isLoading,
              hours: scheduled.hours,
              change: change,
            ),
          ] else ...[
            const SizedBox(height: 12),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton.icon(
                key: const Key('stopFindPlace'),
                onPressed: findPlace,
                icon: const Icon(Icons.search_rounded),
                label: Text(l10n.stopFindPlace),
              ),
            ),
          ],
          const SizedBox(height: 20),
          _CommitField(
            key: const Key('stopCost'),
            label: l10n.stopCost,
            suffix: currency,
            // Honest about what the number is (PRD T4, F1.6).
            helper: l10n.stopCostEstimateNote,
            keyboard: const TextInputType.numberWithOptions(decimal: true),
            formatters: [FilteringTextInputFormatter.allow(RegExp('[0-9.,]'))],
            value: switch (stop.estimatedCost) {
              final Money cost => costText(cost.amountMinor),
              null => '',
            },
            tidy: (text) =>
                switch (MoneyText.parse(text, decimalDigits: digits)) {
                  final int amount => costText(amount),
                  null => text.trim(),
                },
            validate: (text) =>
                text.trim().isEmpty ||
                    MoneyText.parse(text, decimalDigits: digits) != null
                ? null
                : l10n.stopCostInvalid,
            onCommit: (text) => change(
              (stops) => stops.setEstimatedCost(
                stop.stopId,
                switch (MoneyText.parse(text, decimalDigits: digits)) {
                  final int amount => Money(
                    amountMinor: amount,
                    currency: currency,
                  ),
                  null => null,
                },
              ),
            ),
          ),
          const SizedBox(height: 20),
          _CommitField(
            key: const Key('stopNote'),
            label: l10n.stopNote,
            value: stop.note,
            tidy: (text) => text,
            lines: 3,
            capitalization: TextCapitalization.sentences,
            onCommit: (text) => change(
              (stops) => stops.setNote(
                tripId: tripId,
                stopId: stop.stopId,
                text: text,
              ),
            ),
          ),
          const SizedBox(height: 20),
          Text(l10n.stopLinks, style: theme.textTheme.labelSmall),
          for (final link in stop.links)
            ListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              leading: const Icon(Icons.link_rounded),
              title: SelectableText(link.toString()),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  OpenWebButton(link.toString()),
                  IconButton(
                    tooltip: l10n.stopLinkRemove,
                    onPressed: () => change(
                      (stops) => stops.setLinks(stop.stopId, [
                        for (final other in stop.links)
                          if (other != link) other,
                      ]),
                    ),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
            ),
          const SizedBox(height: 4),
          _CommitField(
            key: const Key('stopLinkAdd'),
            label: l10n.stopLinkAdd,
            value: '',
            clears: true,
            keyboard: TextInputType.url,
            validate: (text) => _webAddressProblem(l10n, text),
            onCommit: (text) async {
              final link = parseWebAddress(text);
              if (link == null || stop.links.contains(link)) return true;
              return change(
                (stops) => stops.setLinks(stop.stopId, [...stop.links, link]),
              );
            },
          ),
          const SizedBox(height: 24),
          const Divider(),
          OverflowBar(
            alignment: MainAxisAlignment.spaceBetween,
            overflowAlignment: OverflowBarAlignment.start,
            children: [
              TextButton.icon(
                key: const Key('stopMove'),
                onPressed: () => onMove(stop),
                icon: const Icon(Icons.drive_file_move_outline),
                label: Text(l10n.stopMoveToDay),
              ),
              TextButton.icon(
                key: const Key('stopDelete'),
                onPressed: () => onDelete(stop),
                style: TextButton.styleFrom(
                  foregroundColor: theme.colorScheme.error,
                ),
                icon: const Icon(Icons.delete_outline_rounded),
                label: Text(
                  stop.planCount > 1
                      ? l10n.stopDeleteAllPlans
                      : l10n.actionDelete,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// What can be done for the opening hours and contacts of a stop, one thing at
/// a time.
enum _Offer {
  /// Nothing: they are of today, or it is not known yet.
  none,

  /// Save in the stop those already downloaded, which would change it.
  save,

  /// Download them again.
  refresh,

  /// Put back in the empty fields what OpenStreetMap gave last time.
  fill,
}

/// Opening hours, phone and website of the place of a stop (F1.2), with
/// where they come from and when they were downloaded (PRD T4). The user
/// can change them; a new download keeps what the user wrote.
class _PlaceInfo extends ConsumerStatefulWidget {
  const _PlaceInfo({
    required this.stop,
    required this.place,
    required this.reading,
    required this.hours,
    required this.change,
  });

  final DayStop stop;
  final PlaceSnapshot place;

  /// Whether [stop] is being read again: it may be about to change.
  final bool reading;
  final HoursCheck hours;
  final Future<bool> Function(
    Future<void> Function(StopRepository stops) action,
  )
  change;

  @override
  ConsumerState<_PlaceInfo> createState() => _PlaceInfoState();
}

class _PlaceInfoState extends ConsumerState<_PlaceInfo> {
  bool _loading = false;
  bool _notSaved = false;
  ServiceFailureKind? _failure;

  // Kept while the stop or the cache are read again, so as not to flash what
  // is no longer true once both are read.
  _Offer _offer = _Offer.none;
  bool _elsewhere = false;

  @override
  void didUpdateWidget(_PlaceInfo old) {
    super.didUpdateWidget(old);
    // Another plan, or another place: what was said is not about it.
    if (!_isOf(old)) {
      _loading = false;
      _notSaved = false;
      _failure = null;
      _offer = _Offer.none;
      _elsewhere = false;
    } else if (old.place.details?.fetchedAt !=
        widget.place.details?.fetchedAt) {
      // They came after all, for example from another device.
      _notSaved = false;
      _failure = null;
    }
  }

  bool _isOf(_PlaceInfo other) =>
      other.stop.stopId == widget.stop.stopId &&
      other.place.osmId == widget.place.osmId;

  /// Downloads the details again or, without [download], saves those already
  /// on this device.
  Future<void> _update(String osmId, {required bool download}) async {
    final container = ProviderScope.containerOf(context, listen: false);
    final language = Localizations.localeOf(context).languageCode;
    final asked = widget;
    setState(() {
      _loading = true;
      _notSaved = false;
      _failure = null;
      _elsewhere = false;
    });
    ServiceFailureKind? failure;
    var notSaved = false;
    try {
      await fillPlaceDetails(
        container,
        stopId: widget.stop.stopId,
        osmId: osmId,
        language: language,
        refresh: download,
      );
    } on ServiceFailure catch (error) {
      failure = error.kind;
    } on Exception {
      notSaved = true;
    }
    if (!mounted || !_isOf(asked)) return;
    setState(() {
      _loading = false;
      _notSaved = notSaved;
      _failure = failure;
      _offer = _Offer.none;
    });
  }

  /// What is to say and to offer, given what this device has [cached].
  void _compare(PlaceDetailsLookup lookup, PlaceDetails? cached) {
    final own = widget.place.details;
    // Older than those of the stop, or than 30 days, they say nothing of it.
    // Those of the stop dated in the future (a clock that was wrong) do not
    // count, as in [StopRepository.applyPlaceDetails].
    final newer =
        cached != null &&
            !lookup.isOld(cached) &&
            (own == null ||
                cached.fetchedAt.isAfter(own.fetchedAt) ||
                !lookup.knowsDateOf(own))
        ? cached
        : null;
    _elsewhere = newer != null && !newer.areOf(widget.place.coordinates);
    _offer = _offerFor(lookup, cached, newer: _elsewhere ? null : newer);
  }

  _Offer _offerFor(
    PlaceDetailsLookup lookup,
    PlaceDetails? cached, {
    required PlaceDetails? newer,
  }) {
    final place = widget.place;
    final own = place.details;
    if (newer != null) {
      final updated = newer.applyTo(place);
      bool gives(String? value, String? current) =>
          value != null && value != current;
      return gives(updated.openingHours, place.openingHours) ||
              gives(updated.phone, place.phone) ||
              gives(updated.website, place.website)
          ? _Offer.save
          // Only the date is new, or OpenStreetMap has less than before.
          : _Offer.refresh;
    }
    // Downloaded less than a day ago: asking again is not offered, the date
    // says why (PRD 5.6, repeated queries).
    if (lookup.canRefresh(cached) && lookup.canRefresh(own)) {
      return _Offer.refresh;
    }
    return (place.openingHours == null && own?.openingHours != null) ||
            (place.phone == null && own?.phone != null) ||
            (place.website == null && own?.website != null)
        ? _Offer.fill
        : _Offer.none;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final stop = widget.stop;
    final place = widget.place;
    final own = place.details;
    final osmId = place.osmId;
    final lookup = ref.watch(placeDetailsLookupProvider).value;
    if (osmId != null) {
      final details = cachedPlaceDetailsProvider(osmId);
      // Another stop, or the map, may download what could not be before.
      ref.listen(details, (before, after) {
        if (_failure != null &&
            before?.value?.fetchedAt != after.value?.fetchedAt) {
          setState(() => _failure = null);
        }
      });
      final cached = ref.watch(details);
      if (lookup != null && !_loading && !widget.reading && !cached.isLoading) {
        _compare(lookup, cached.value);
      }
    }
    final quiet = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final values = [
      (place.openingHours, own?.openingHours),
      (place.phone, own?.phone),
      (place.website, own?.website),
    ];
    // The date is of the values still as OpenStreetMap gave them, or of its
    // having none.
    final source =
        own == null ||
            lookup == null ||
            !(values.any((pair) => pair.$1 != null && pair.$1 == pair.$2) ||
                values.every((pair) => pair.$1 == pair.$2))
        ? null
        : placeDetailsSource(context, own, lookup);
    final message = switch (_failure) {
      final failure? => placeDetailsFailure(l10n, failure),
      null => _elsewhere ? l10n.placeDetailsElsewhere : null,
    };
    final limit = [
      LengthLimitingTextInputFormatter(StopRepository.maxPlaceTextLength),
    ];

    /// Says that [value] is not the one OpenStreetMap gave.
    Widget differs(String key, String? value, String? given) =>
        own == null || value == null || value == given
        ? const SizedBox.shrink()
        : Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: HonestyLabel(l10n.placeDetailsDiffers, key: Key(key)),
            ),
          );

    Widget button(
      String key,
      IconData icon,
      String label,
      VoidCallback onPressed,
    ) => Align(
      alignment: AlignmentDirectional.centerStart,
      child: TextButton.icon(
        key: Key(key),
        onPressed: _loading ? null : onPressed,
        icon: _loading
            ? const SizedBox.square(
                dimension: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : Icon(icon),
        label: Text(label),
      ),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(l10n.placeInfoTitle, style: theme.textTheme.labelSmall),
        const SizedBox(height: 8),
        _CommitField(
          key: const Key('stopOpeningHours'),
          label: l10n.placeOpeningHours,
          // Hours the app cannot read stay as written, "not verified", and
          // give no warning (F1.3).
          helper: switch (widget.hours) {
            HoursCheck.unverified => l10n.placeHoursUnverified,
            HoursCheck.needsDate => l10n.placeHoursNeedDates,
            HoursCheck.checked || HoursCheck.none => l10n.placeOpeningHoursHelp,
          },
          value: place.openingHours ?? '',
          lines: 2,
          formatters: limit,
          onCommit: (text) => widget.change(
            (stops) => stops.setOpeningHours(stop.stopId, text),
          ),
        ),
        if (openingHoursText(context, place.openingHours ?? '')
            case final words?)
          Padding(
            padding: const EdgeInsets.only(top: 4, left: 12),
            child: Text(words, key: const Key('openingHoursInWords')),
          ),
        differs('hoursDiffer', place.openingHours, own?.openingHours),
        const SizedBox(height: 12),
        _CommitField(
          key: const Key('stopPhone'),
          label: l10n.placePhone,
          value: place.phone ?? '',
          keyboard: TextInputType.phone,
          formatters: limit,
          action: OpenPhoneButton.forText,
          onCommit: (text) =>
              widget.change((stops) => stops.setPhone(stop.stopId, text)),
        ),
        differs('phoneDiffers', place.phone, own?.phone),
        const SizedBox(height: 12),
        _CommitField(
          key: const Key('stopWebsite'),
          label: l10n.placeWebsite,
          value: place.website ?? '',
          tidy: (text) => '${parseWebAddress(text) ?? text.trim()}',
          keyboard: TextInputType.url,
          action: OpenWebButton.forText,
          validate: (text) => _webAddressProblem(l10n, text),
          onCommit: (text) =>
              widget.change((stops) => stops.setWebsite(stop.stopId, text)),
        ),
        differs('websiteDiffers', place.website, own?.website),
        if (osmId != null) ...[
          const SizedBox(height: 8),
          if (source != null)
            Text(source, key: const Key('placeDetailsSource'), style: quiet),
          if (message != null)
            Semantics(
              liveRegion: true,
              child: Text(
                message,
                key: const Key('placeDetailsMessage'),
                style: quiet,
              ),
            ),
          if (_notSaved && _offer != _Offer.none)
            NotSaved(
              text: l10n.placeDetailsNotSaved,
              live: true,
              onRetry: () => _update(osmId, download: false),
            )
          else
            ...switch (_offer) {
              _Offer.none => const [SizedBox(height: 8)],
              _Offer.save => [
                if (!_loading)
                  Text(
                    l10n.placeDetailsToSave,
                    key: const Key('placeDetailsToSave'),
                    style: quiet,
                  ),
                button(
                  'placeDetailsSave',
                  Icons.download_done_rounded,
                  l10n.placeDetailsSave,
                  () => _update(osmId, download: false),
                ),
              ],
              _Offer.refresh => [
                button(
                  'placeDetailsRefresh',
                  Icons.refresh_rounded,
                  l10n.placeDetailsRefresh,
                  () => _update(osmId, download: true),
                ),
              ],
              _Offer.fill => [
                button(
                  'placeDetailsFill',
                  Icons.settings_backup_restore_rounded,
                  l10n.placeDetailsFill,
                  () => widget.change(
                    (stops) => stops.fillFromDetails(stop.stopId),
                  ),
                ),
              ],
            },
          Text(
            l10n.osmAttribution,
            style: theme.textTheme.labelSmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ],
    );
  }
}

/// A text field that saves when the user is done with it.
class _CommitField extends ConsumerStatefulWidget {
  const _CommitField({
    required this.label,
    required this.value,
    required this.onCommit,
    this.tidy = _trimmed,
    this.validate,
    this.helper,
    this.suffix,
    this.lines = 1,
    this.keyboard,
    this.formatters,
    this.capitalization = TextCapitalization.none,
    this.clears = false,
    this.action,
    super.key,
  });

  final String label;
  final String value;

  /// Saves the text: true once it is saved.
  final Future<bool> Function(String text) onCommit;

  /// What is saved of the text: the same value written in another way is not
  /// a change.
  final String Function(String text) tidy;
  final String? Function(String text)? validate;
  final String? helper;
  final String? suffix;
  final int lines;
  final TextInputType? keyboard;
  final List<TextInputFormatter>? formatters;
  final TextCapitalization capitalization;

  /// Whether it empties itself once its text is saved.
  final bool clears;

  /// A button at the end of the field for the text in it now, saved or not;
  /// null for none.
  final Widget? Function(String text)? action;

  static String _trimmed(String text) => text.trim();

  @override
  ConsumerState<_CommitField> createState() => _CommitFieldState();
}

class _CommitFieldState extends CommitFieldState<_CommitField, String> {
  StopDetailPanel get _panel => context.findAncestorWidgetOfExactType()!;

  @override
  Object? get of => _panel.slotId;

  @override
  Object? get source => ref.read(dayStopsProvider(_panel.dayId)).value;

  @override
  String storedIn(_CommitField widget) => widget.value;

  @override
  List<String> textsOf(String value) => [value];

  @override
  (String, String?) read(List<String> texts) =>
      (widget.tidy(texts.single), widget.validate?.call(texts.single));

  @override
  // As written: the limits of what is saved are on that.
  Future<bool> send(String value) => widget.onCommit(boxes.single.text.text);

  @override
  bool get clears => widget.clears;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      switch (widget.action) {
        null => _field(null),
        final action => ValueListenableBuilder(
          valueListenable: boxes.single.text,
          builder: (context, value, _) => _field(action(value.text)),
        ),
      },
      if (notSaved) NotSaved(onRetry: save),
    ],
  );

  Widget _field(Widget? action) => TextField(
    controller: boxes.single.text,
    focusNode: boxes.single.focus,
    minLines: widget.lines,
    maxLines: widget.lines == 1 ? 1 : 8,
    keyboardType: widget.keyboard,
    inputFormatters: widget.formatters,
    textCapitalization: widget.capitalization,
    textInputAction: widget.lines == 1
        ? TextInputAction.done
        : TextInputAction.newline,
    decoration: InputDecoration(
      labelText: widget.label,
      helperText: widget.helper,
      helperMaxLines: 2,
      suffixText: widget.suffix,
      suffixIcon: action,
      errorText: problem,
      // The red border: the line under the field says why.
      error: notSaved ? const SizedBox.shrink() : null,
      border: const OutlineInputBorder(),
    ),
    onSubmitted: (_) => save(),
  );
}
