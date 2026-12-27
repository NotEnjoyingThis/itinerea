// SPDX-License-Identifier: GPL-3.0-or-later

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../l10n/generated/app_localizations.dart';
import '../database/entity_store.dart' show EntityGoneError;
import '../theme/window_size.dart';

/// The messages of the app: nothing else talks at the bottom of the screen.
final messagesProvider = Provider<Messages>((ref) => Messages());

/// Tells those who make the app of an [error] that is a mistake of the app and
/// not, as an exception, a failure of the disk or of the network. The user is
/// told the same of both.
void reportMistake(Object error, StackTrace stack) {
  if (error is Exception) return;
  FlutterError.reportError(FlutterErrorDetails(exception: error, stack: stack));
}

/// Something that saves by itself, while it is on the screen: a field, or the
/// changes to a route (S07).
abstract interface class OpenField {
  /// The stop or the leg it is about.
  Object? get of;

  /// Saves what is written, unless it is saved already; false if it cannot
  /// be. With [writing] the user may be in the middle of a word: what is not
  /// valid yet, or would leave the field, stays as it is.
  Future<bool> save({bool writing = false});

  /// Drops what is written and shows what is saved.
  void giveUp();

  /// Says that what is written is not saved.
  String unsavedText(AppLocalizations l10n);
}

/// What the app says of the changes the user makes, so that none is lost
/// unseen (PRD 9.5).
///
/// At the bottom of the screen there is one thing at a time: first the last
/// text, an error or a piece of news, then the last change that can be
/// undone. Flutter alone would keep an error waiting behind "Restore", which
/// does not go away by itself. Here the error shows at once, then the offer
/// that is still good comes back, also when it is the offer that has failed.
///
/// A text that could not be saved stays in its field, and [leave] asks before
/// it goes away.
class Messages {
  /// Of the whole app: a message outlives the page or the sheet it is about.
  final key = GlobalKey<ScaffoldMessengerState>();

  SnackBar? _text;
  SnackBar? _offer;
  Object? _offerOf;
  final _fields = <OpenField>{};
  bool _leaving = false;
  bool _question = false;

  /// True while [leave] saves, or a question is open: it takes the focus, and
  /// the field that loses it has just been tried.
  bool get asking => _leaving || _question;

  /// Makes [change]: true once it is saved; otherwise false, and says so.
  Future<bool> attempt(Future<void> Function() change) => _attempt(change);

  /// [used] is the offer that asked for [change]: still good if it fails.
  Future<bool> _attempt(
    Future<void> Function() change, {
    SnackBar? used,
  }) async {
    // Whoever makes another change has read the last text.
    _forgetText();
    try {
      await change();
      return true;
    } on Object catch (error, stack) {
      // Of a stop deleted meanwhile there is nothing left to save.
      if (error is EntityGoneError && used == null) return true;
      reportMistake(error, stack);
      _offer ??= used;
      _sayOf((l10n) => l10n.changeError);
      return false;
    }
  }

  /// Makes the [change] asked in the sheet of [context], which closes once it
  /// is saved. False if it was not and the sheet, still open, has to say so:
  /// it covers the message.
  Future<bool> attemptAndClose(
    BuildContext context,
    Future<void> Function() change,
  ) async {
    final sheet = ModalRoute.of(context)!;
    final saved = await attempt(change);
    // The user may have closed it in the meantime.
    if (!sheet.isActive) return true;
    if (saved) closePage(sheet);
    return saved;
  }

  /// Says [text] at once, for a few seconds.
  void say(String text) {
    _text = _bar(text);
    unawaited(_show());
  }

  void _sayOf(String Function(AppLocalizations l10n) text) {
    // Null once the app is closed: nobody is left to read.
    if (key.currentContext case final context?) {
      say(text(AppLocalizations.of(context)));
    }
  }

  void _forgetText() {
    if (_text == null) return;
    _text = null;
    unawaited(_show());
  }

  /// Says that a change is [done], with a button that will [undo] it. It
  /// stays until the user closes it or, if [brief], for 10 seconds, unless a
  /// screen reader needs the time to reach the button. [of] is for
  /// [withdraw].
  void offer(
    String done, {
    required Future<void> Function() undo,
    String? label,
    bool brief = false,
    Object? of,
  }) {
    final context = key.currentContext;
    if (context == null) return;
    late final SnackBar offer;
    offer = _bar(
      done,
      duration: const Duration(seconds: 10),
      persist: !brief || MediaQuery.accessibleNavigationOf(context),
      action: SnackBarAction(
        label: label ?? AppLocalizations.of(context).actionRestore,
        onPressed: () {
          _offer = null;
          unawaited(_attempt(undo, used: offer));
        },
      ),
    );
    _offer = offer;
    _offerOf = of;
    // A change made before this one has failed: that is read first.
    if (_text == null) unawaited(_show());
  }

  /// Takes the offer away, or only the one [of] something that has gone. A
  /// text stays its time.
  void withdraw({Object? of}) {
    if (_offer == null || (of != null && of != _offerOf)) return;
    _offer = null;
    if (_text == null) unawaited(_show());
  }

  /// Shows what there is to say, in place of any other message.
  Future<void> _show() async {
    // Also asked by a page that is going away: nothing can change until then.
    await null;
    final messenger = key.currentState;
    if (messenger == null) return;
    messenger.clearSnackBars();
    for (var next = _text ?? _offer; next != null; next = _text ?? _offer) {
      final closed = await messenger.showSnackBar(next).closed;
      // A newer message has taken its place.
      if (closed == SnackBarClosedReason.hide) return;
      if (identical(next, _text)) _text = null;
      if (identical(next, _offer)) _offer = null;
    }
  }

  /// The message [text] with its cross, which only closes it. The one of
  /// Flutter is under 48 pixels on a desktop, and on phones sends [action] to
  /// a line of its own.
  SnackBar _bar(
    String text, {
    SnackBarAction? action,
    Duration duration = const Duration(seconds: 4),
    bool persist = false,
  }) => SnackBar(
    duration: duration,
    persist: persist,
    padding: const EdgeInsetsDirectional.only(start: 16, end: 4),
    content: Row(
      children: [
        Expanded(
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Text(text),
              ),
              ?action,
            ],
          ),
        ),
        Builder(
          builder: (context) => IconButton(
            tooltip: AppLocalizations.of(context).messageClose,
            color: Theme.of(context).colorScheme.onInverseSurface,
            style: touchTarget,
            onPressed: () => key.currentState?.hideCurrentSnackBar(
              reason: SnackBarClosedReason.dismiss,
            ),
            icon: const Icon(Icons.close_rounded),
          ),
        ),
      ],
    ),
  );

  /// [field] is on the screen: [saveFields] saves it.
  void open(OpenField field) => _fields.add(field);

  /// [field] goes away by itself, too late to ask: saves what is written in
  /// it, or says that it is lost.
  Future<void> closed(OpenField field) async {
    _fields.remove(field);
    if (!await field.save()) _sayOf(field.unsavedText);
  }

  Iterable<OpenField> _fieldsOf(Object? of) =>
      _fields.where((field) => of == null || field.of == of);

  /// Saves what is written in every open field, or only in those [of]
  /// something; false if one cannot be. [writing] is for [OpenField.save].
  Future<bool> saveFields({Object? of, bool writing = false}) async =>
      (await _unsaved(of: of, writing: writing)).isEmpty;

  /// As [saveFields]; gives those that cannot be saved.
  Future<List<OpenField>> _unsaved({Object? of, bool writing = false}) async {
    final fields = _fieldsOf(of).toList();
    final saved = await Future.wait([
      for (final field in fields) field.save(writing: writing),
    ]);
    return [
      for (final (index, field) in fields.indexed)
        if (!saved[index]) field,
    ];
  }

  /// Drops what is written in them and could not be saved.
  void giveUp({Object? of}) {
    _forgetText();
    for (final field in _fieldsOf(of)) {
      field.giveUp();
    }
  }

  /// Before the open fields, or only those [of] something, go away: true if
  /// nothing is lost, or if the user says to leave what cannot be saved.
  Future<bool> leave(BuildContext context, {Object? of}) async {
    if (asking) return false;
    _leaving = true;
    try {
      final unsaved = await _unsaved(of: of);
      if (unsaved.isEmpty) return true;
      return context.mounted && await _ask(context, unsaved, of: of);
    } finally {
      _leaving = false;
    }
  }

  /// Before the window closes: as [leave] for all that is open, but a disk
  /// that does not answer does not keep it on the screen.
  Future<bool> leaveApp(BuildContext context) async {
    if (_question) return false;
    final unsaved = await _unsaved().timeout(
      const Duration(seconds: 3),
      onTimeout: () => const [],
    );
    return unsaved.isEmpty || (context.mounted && await _ask(context, unsaved));
  }

  Future<bool> _ask(
    BuildContext context,
    List<OpenField> unsaved, {
    Object? of,
  }) async {
    // The question says it.
    _forgetText();
    final l10n = AppLocalizations.of(context);
    // Two texts are said once.
    final body = {for (final field in unsaved) field.unsavedText(l10n)}
        .join('\n');
    if (!await askToLeave(context, body)) return false;
    giveUp(of: of);
    return true;
  }

  /// Asks whether to leave what is not saved, as [body] says. One question at
  /// a time: the answer to the first closes, or not, what is there.
  Future<bool> askToLeave(BuildContext context, String body) async {
    if (_question) return false;
    _question = true;
    final l10n = AppLocalizations.of(context);
    try {
      final leave = await showDialog<bool>(
        context: context,
        builder: (dialog) => AlertDialog(
          // Large text on a small screen.
          scrollable: true,
          title: Text(l10n.editRouteLeaveTitle),
          content: Text(body),
          actions: [
            TextButton(
              key: const Key('editRouteLeave'),
              onPressed: () => Navigator.of(dialog).pop(true),
              child: Text(l10n.editRouteLeave),
            ),
            FilledButton(
              key: const Key('editRouteStay'),
              onPressed: () => Navigator.of(dialog).pop(false),
              child: Text(l10n.editRouteStay),
            ),
          ],
        ),
      );
      return leave ?? false;
    } finally {
      _question = false;
    }
  }
}

/// Closes [page], a page or a sheet, with [result], unless it is closed
/// already. After a wait something else may be over it, for example the
/// question of [Messages.leaveApp]: that stays.
void closePage(ModalRoute<Object?> page, [Object? result]) {
  if (!page.isActive) return;
  final navigator = page.navigator!;
  page.isCurrent ? navigator.pop(result) : navigator.removeRoute(page, result);
}

/// At least 48 pixels to touch also on a desktop, where Flutter makes buttons
/// smaller (docs/DESIGN.md).
const touchTarget = ButtonStyle(
  minimumSize: WidgetStatePropertyAll(Size.square(48)),
  visualDensity: VisualDensity.standard,
);

/// Beside what could not be saved and is still there: says so, with a button
/// to try again.
class NotSaved extends StatelessWidget {
  /// Creates the line; [text] is what it says, if not the usual one.
  const NotSaved({
    required this.onRetry,
    this.text,
    this.live = false,
    super.key,
  });

  /// Tries again.
  final VoidCallback onRetry;

  /// What was not saved; null for a change.
  final String? text;

  /// True if no message says it: a screen reader reads it by itself, once
  /// for each key.
  final bool live;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    return Semantics(
      container: true,
      liveRegion: live,
      // With large text the button goes under the words.
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(
            text ?? l10n.changeNotSaved,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.error,
            ),
          ),
          TextButton(
            style: touchTarget,
            onPressed: onRetry,
            child: Text(l10n.retry),
          ),
        ],
      ),
    );
  }
}

/// A page that, while [busy] saving, waits to know whether it closes: "back"
/// does not close it, and it takes no touch and no key. What would open over
/// it, or change in it, would be lost when it closes.
class BusyPage extends StatelessWidget {
  /// Creates the page around [child].
  const BusyPage({required this.busy, required this.child, super.key});

  /// Whether it is waiting.
  final bool busy;

  /// The page.
  final Widget child;

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !busy,
    child: Focus(
      canRequestFocus: false,
      skipTraversal: true,
      includeSemantics: false,
      // The cursor stays where it is: the user may go on writing.
      onKeyEvent: (_, _) =>
          busy ? KeyEventResult.handled : KeyEventResult.ignored,
      child: AbsorbPointer(absorbing: busy, child: child),
    ),
  );
}

/// The room to leave at the end of what scrolls, as tall as a message with its
/// button under the text: one that stays must not cover the last thing.
double messageRoom(BuildContext context) =>
    MediaQuery.textScalerOf(context).scale(120);

/// The buttons of a page, for [Scaffold.bottomNavigationBar]: the messages
/// show above them.
class BottomButtons extends StatelessWidget {
  /// Creates the bar around [child].
  const BottomButtons({required this.child, super.key});

  /// The buttons.
  final Widget child;

  @override
  Widget build(BuildContext context) => Padding(
    // Stay above the keyboard.
    padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
    child: SafeArea(
      top: false,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Divider(),
          Padding(
            padding: EdgeInsets.symmetric(
              horizontal: WindowSize.of(context).margin,
              vertical: 12,
            ),
            child: child,
          ),
        ],
      ),
    ),
  );
}
