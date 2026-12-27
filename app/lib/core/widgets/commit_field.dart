// SPDX-License-Identifier: GPL-3.0-or-later

import 'dart:async';

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../l10n/generated/app_localizations.dart';
import 'messages.dart';

/// The state of a field that saves when the user is done with it: on "done"
/// on the keyboard or when the field loses the focus, and only if what is
/// written changed and is valid.
///
/// What cannot be saved stays written, and the field says so. It is saved
/// again on "done", when the field is left, with "Try again" ([save]) and
/// before the field goes away ([Messages.leave]).
///
/// It is also saved with the cursor in it, when the app is covered or closes:
/// then what is written stays as it is until the field is left.
///
/// The field holds a [T]: a text, or the minutes of a duration.
abstract class CommitFieldState<W extends ConsumerStatefulWidget, T>
    extends ConsumerState<W>
    implements OpenField {
  /// Where the user writes, one for each of [textsOf].
  late final List<({TextEditingController text, FocusNode focus})> boxes = [
    for (final text in textsOf(storedIn(widget)))
      (
        text: TextEditingController(text: text),
        focus: FocusNode()..addListener(_onFocusChange),
      ),
  ];

  late final Messages _messages;

  var _gone = false;

  /// Why what is written cannot be saved: null if it can.
  String? problem;

  /// True if what is written could not be saved.
  bool notSaved = false;

  // The texts shown last, or saved: others are of the user, to be kept.
  late List<String> _settled;

  // What was sent to be saved last, until it comes back with the widget:
  // "done" on the keyboard and the loss of focus that follows it must not
  // save it twice.
  _Sent<T>? _sent;

  /// What is saved, as [widget] says.
  T storedIn(W widget);

  /// What the widget was read from: another object each time it is read again.
  Object? get source;

  /// How [value] is written, one text for each of the [boxes].
  List<String> textsOf(T value);

  /// What is written in the [boxes], and why it cannot be saved, or null.
  (T, String?) read(List<String> texts);

  /// Saves [value]: true once it is saved.
  Future<bool> send(T value);

  /// Whether the field empties itself for another text, once one is saved.
  bool get clears => false;

  List<String> get _texts => [for (final box in boxes) box.text.text];

  bool get _hasCursor => boxes.any((box) => box.focus.hasFocus);

  (T, String?) _read() {
    final texts = _texts;
    final stored = storedIn(widget);
    // What is saved is never a mistake of the user, who wrote nothing.
    return listEquals(texts, textsOf(stored)) ? (stored, null) : read(texts);
  }

  bool _holds(T value) {
    final (written, problem) = _read();
    return problem == null && written == value;
  }

  void _show(T value) {
    _settled = textsOf(value);
    for (final (index, text) in _settled.indexed) {
      final box = boxes[index].text;
      // The same text again would lose the cursor.
      if (box.text != text) box.text = text;
    }
  }

  @override
  void initState() {
    super.initState();
    _settled = textsOf(storedIn(widget));
    _messages = ref.read(messagesProvider)..open(this);
  }

  @override
  void didUpdateWidget(W oldWidget) {
    super.didUpdateWidget(oldWidget);
    final stored = storedIn(widget);
    final before = storedIn(oldWidget);
    final sent = _sent;
    // Saved, and read again since: the same value as before the save is news
    // too, of another plan for example.
    final back =
        sent != null && !sent.running && !identical(source, sent.source);
    if (stored == before && !back) return;
    // Not yet: it is read again once the last text is saved.
    if (sent != null && sent.running) return;
    // A change that arrived from elsewhere (another plan, an undo) shows up,
    // unless the user wrote what is not saved. Also with the cursor here:
    // otherwise the old value would be saved again when the field is left.
    // The same value written in another way is not a change either.
    final same = sent == null && _holds(before) && read(_settled).$1 == before;
    final writing = _hasCursor && _holds(stored);
    if (!writing && (same || listEquals(_texts, _settled))) _show(stored);
    _sent = null;
    if (_holds(stored)) {
      _settled = _texts;
      problem = null;
      notSaved = false;
    }
  }

  @override
  void dispose() {
    _gone = true;
    unawaited(_messages.closed(this));
    for (final (:text, :focus) in boxes) {
      text.dispose();
      focus
        ..removeListener(_onFocusChange)
        ..dispose();
    }
    super.dispose();
  }

  // Going from one box to another is not leaving the field.
  void _onFocusChange() {
    if (!_hasCursor && !_messages.asking) unawaited(save());
  }

  void _redraw(VoidCallback change) {
    if (!_gone) setState(change);
  }

  @override
  Future<bool> save({bool writing = false}) async {
    final (value, problem) = _read();
    if (writing && (problem != null || clears)) return false;
    _redraw(() {
      this.problem = problem;
      if (problem != null) notSaved = false;
    });
    if (problem != null) return false;
    final last = _sent;
    final texts = _texts;
    if (last != null && last.value == value) {
      final saved = await last.saved;
      if (saved) _settled = texts;
      return saved;
    }
    // While another text is being saved, the saved one is new: the last one
    // written wins.
    if (last == null && value == storedIn(widget)) {
      if (_gone || _hasCursor) {
        _settled = texts;
      } else {
        _show(value);
      }
      _redraw(() => notSaved = false);
      return true;
    }
    final sent = _sent = _Sent(value, send(value));
    final saved = await sent.saved;
    if (saved) _settled = texts;
    // The field has gone, or a later text decides.
    if (!mounted || sent != _sent) return saved;
    sent
      ..running = false
      ..source = source;
    if (!saved || clears) _sent = null;
    final unchanged = _holds(value);
    setState(() => notSaved = !saved && unchanged);
    if (saved && clears && unchanged) _show(storedIn(widget));
    return saved;
  }

  @override
  String unsavedText(AppLocalizations l10n) => l10n.textNotSaved;

  @override
  void giveUp() {
    final sent = _sent;
    _show(sent == null ? storedIn(widget) : sent.value);
    setState(() {
      problem = null;
      notSaved = false;
    });
  }
}

/// A value sent to be saved.
class _Sent<T> {
  _Sent(this.value, this.saved);

  final T value;
  final Future<bool> saved;
  bool running = true;

  /// What the widget was read from when the save ended, before it.
  Object? source;
}
