// SPDX-License-Identifier: GPL-3.0-or-later

import 'dart:async';
import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/models/place.dart';
import '../../core/net/http_transport.dart';
import '../../core/providers/service_providers.dart';
import '../../core/widgets/messages.dart';
import '../../l10n/generated/app_localizations.dart';
import '../day/add_stop_sheet.dart';
import 'trip_plan.dart';

/// The destinations of a trip (F1.1): the list, and the field that adds one.
///
/// A destination is a place found by the search, or only a name: the search
/// never stands in the way. It starts only with "Search" or Enter, never
/// while typing (PRD 5.6), one at a time. The text of the field is always
/// one destination, commas included ("Paris, Texas").
class DestinationsEditor extends ConsumerStatefulWidget {
  /// Creates the editor of [destinations].
  const DestinationsEditor({
    required this.destinations,
    required this.field,
    required this.onEdit,
    super.key,
  });

  /// The destinations, in order.
  final List<PlaceSnapshot> destinations;

  /// Text of the field. It belongs to the screen, which decides what to do
  /// with a text not added yet.
  final TextEditingController field;

  /// Makes a change; "Restore" calls it also after the editor is closed.
  /// False if there was nothing left to change. It throws if the change
  /// cannot be saved.
  final Future<bool> Function(DestinationsEdit edit) onEdit;

  @override
  ConsumerState<DestinationsEditor> createState() => _DestinationsEditorState();
}

class _DestinationsEditorState extends ConsumerState<DestinationsEditor> {
  // Grows with every search and every change that makes its answer useless:
  // an answer to an older one is dropped.
  int _search = 0;
  // Until the request ends, also when nobody waits for its answer any more.
  bool _searching = false;
  // The row whose place is searched; null when it is the text of the field.
  PlaceSnapshot? _row;
  // What was found; null while there is nothing to show.
  List<PlaceSuggestion>? _places;
  ServiceFailureKind? _failure;

  AppLocalizations get _l10n => AppLocalizations.of(context);

  @override
  void didUpdateWidget(DestinationsEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    final row = _row;
    if (row != null && !widget.destinations.any((e) => identical(e, row))) {
      _forget();
    }
  }

  /// Drops the answer under way and what is shown of the last one.
  void _forget() {
    _search++;
    _row = null;
    _places = null;
    _failure = null;
  }

  /// What was found, or is being searched, is no longer the text of the
  /// field. The search of a row goes on.
  void _fieldChanged() => setState(() {
    if (_row == null) _forget();
  });

  Future<void> _find(String text, {PlaceSnapshot? row}) async {
    if (_searching || text.trim().isEmpty) return;
    // The keyboard goes away: the places appear under the field.
    // Only of a field: otherwise the keys would go to the page under this one.
    FocusScope.of(context).focusedChild?.unfocus();
    final language = Localizations.localeOf(context).languageCode;
    setState(() {
      _forget();
      _searching = true;
      _row = row;
    });
    final search = _search;
    List<PlaceSuggestion>? places;
    ServiceFailureKind? failure;
    try {
      final lookup = await ref.read(destinationLookupProvider.future);
      places = await lookup.search(text, language: language);
    } on ServiceFailure catch (error) {
      failure = error.kind;
    } on Exception {
      failure = ServiceFailureKind.badResponse;
    }
    if (!mounted) return;
    setState(() {
      _searching = false;
      if (search != _search) return;
      _places = places;
      _failure = failure;
    });
  }

  /// Puts [to] in the place of [from]. It changes nothing when [from] is
  /// gone: removed in the meantime, or never saved.
  static DestinationsEdit _replace(
    PlaceSnapshot from,
    List<PlaceSnapshot> to,
  ) => (list) {
    final at = list.indexWhere((item) => identical(item, from));
    return at < 0 ? list : ([...list]..replaceRange(at, at + 1, to));
  };

  Future<void> _add(PlaceSnapshot place) async {
    final (text, places) = (widget.field.text, _places);
    widget.field.clear();
    _fieldChanged();
    final search = _search;
    if (await _change((list) => [...list, place]) || !mounted) return;
    // Not saved: what the user wrote and found comes back, unless they went
    // on.
    if (widget.field.text.isNotEmpty || search != _search) return;
    widget.field.text = text;
    setState(() => _places = places);
  }

  void _addNameOnly() {
    final name = widget.field.text.trim();
    if (name.isNotEmpty) unawaited(_add(PlaceSnapshot(name: name)));
  }

  Future<void> _pick(PlaceSnapshot place) async {
    // A second tap before the results go away.
    final places = _places;
    if (places == null) return;
    final row = _row;
    if (row == null) return _add(place);
    setState(_forget);
    final search = _search;
    final saved = await _change(
      _replace(row, [place]),
      done: _l10n.destinationPlaced(row.name),
      undo: _replace(place, [row]),
    );
    if (saved || !mounted || search != _search) return;
    setState(() {
      _row = row;
      _places = places;
    });
  }

  void _remove(int index) {
    final place = widget.destinations[index];
    unawaited(
      _change(
        _replace(place, const []),
        done: _l10n.destinationRemoved(place.name),
        undo: (list) => [...list]..insert(min(index, list.length), place),
      ),
    );
  }

  void _move(int from, int to) {
    final place = widget.destinations[from];
    unawaited(
      _change((list) {
        final others = _replace(place, const [])(list);
        if (identical(others, list)) return list;
        return others..insert(min(to, others.length), place);
      }),
    );
    // The places found under a row belong to where it was.
    if (identical(_row, place)) setState(_forget);
  }

  /// Makes a change: true unless it could not be saved. Once it is, says
  /// that it is [done], if given, with "Restore" for [undo].
  Future<bool> _change(
    DestinationsEdit edit, {
    String? done,
    DestinationsEdit? undo,
  }) async {
    // Kept for "Restore", which works also after the editor is closed.
    final DestinationsEditor(:onEdit, :field) = widget;
    final messages = ref.read(messagesProvider);
    var changed = false;
    final saved = await messages.attempt(
      () async => changed = await onEdit(edit),
    );
    if (changed && done != null) {
      messages.offer(
        done,
        // It would cover the end of the form.
        brief: true,
        of: field,
        undo: () => onEdit(undo!),
      );
    }
    return saved;
  }

  /// The search under [row], or under the field: its progress, then the
  /// places or why there are none.
  Widget _results({PlaceSnapshot? row}) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      SizedBox(
        height: 4,
        child: _searching && identical(_row, row)
            ? const LinearProgressIndicator(key: Key('destinationSearching'))
            : null,
      ),
      if (identical(_row, row))
        PlaceResults(
          places: _places,
          failure: _failure,
          onPicked: (suggestion) => _pick(suggestion.place),
        ),
    ],
  );

  Widget _destination(BuildContext context, int index) {
    final l10n = AppLocalizations.of(context);
    final place = widget.destinations[index];
    final placed = place.coordinates != null;
    return Column(
      key: ObjectKey(place),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ListTile(
          key: Key('destination-$index'),
          contentPadding: EdgeInsets.zero,
          leading: Icon(placed ? Icons.place_rounded : Icons.edit_note_rounded),
          title: Text(place.name, maxLines: 2, overflow: TextOverflow.ellipsis),
          subtitle: switch (place.address) {
            _ when !placed => Text(l10n.destinationNameOnly),
            final String address => Text(
              address,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            null => null,
          },
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (widget.destinations.length > 1)
                ReorderableDragStartListener(
                  index: index,
                  child: Tooltip(
                    message: l10n.stopDragHandle,
                    child: SizedBox(
                      key: Key('destinationDrag-$index'),
                      width: 48,
                      height: 48,
                      child: Icon(
                        Icons.drag_handle_rounded,
                        semanticLabel: l10n.stopDragHandle,
                      ),
                    ),
                  ),
                ),
              IconButton(
                key: Key('destinationRemove-$index'),
                tooltip: l10n.destinationRemove(place.name),
                onPressed: () => _remove(index),
                icon: const Icon(Icons.close_rounded),
              ),
            ],
          ),
        ),
        if (!placed) ...[
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton.icon(
              key: Key('destinationFind-$index'),
              onPressed: _searching
                  ? null
                  : () => _find(place.name, row: place),
              icon: const Icon(Icons.search_rounded),
              label: Text(
                l10n.stopFindPlace,
                semanticsLabel: l10n.destinationFindPlace(place.name),
              ),
            ),
          ),
          _results(row: place),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final empty = widget.field.text.trim().isEmpty;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ReorderableListView.builder(
          shrinkWrap: true,
          primary: false,
          physics: const NeverScrollableScrollPhysics(),
          buildDefaultDragHandles: false,
          itemCount: widget.destinations.length,
          itemBuilder: _destination,
          onReorderItem: _move,
        ),
        const SizedBox(height: 8),
        TextField(
          key: const Key('destinationName'),
          controller: widget.field,
          textCapitalization: TextCapitalization.words,
          textInputAction: TextInputAction.search,
          decoration: InputDecoration(
            labelText: l10n.destinationAdd,
            hintText: l10n.destinationHint,
            helperText: l10n.destinationAddHelp,
            helperMaxLines: 3,
            border: const OutlineInputBorder(),
            suffixIcon: Padding(
              padding: const EdgeInsetsDirectional.only(end: 4),
              child: TextButton(
                key: const Key('destinationSearch'),
                onPressed: _searching || empty
                    ? null
                    : () => _find(widget.field.text),
                child: Text(l10n.actionSearch),
              ),
            ),
          ),
          onChanged: (_) => _fieldChanged(),
          onSubmitted: (text) => unawaited(_find(text)),
        ),
        _results(),
        const SizedBox(height: 8),
        // Part of the field: adding several names keeps the keyboard.
        TextFieldTapRegion(
          child: FilledButton.tonalIcon(
            key: const Key('destinationAddName'),
            onPressed: empty ? null : _addNameOnly,
            icon: const Icon(Icons.edit_note_rounded),
            label: Text(l10n.stopAddNameOnly),
          ),
        ),
      ],
    );
  }
}
