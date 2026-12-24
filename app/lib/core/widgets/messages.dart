// SPDX-License-Identifier: GPL-3.0-or-later

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../l10n/generated/app_localizations.dart';
import '../theme/window_size.dart';

/// The messages of the app: nothing else talks at the bottom of the screen.
final messagesProvider = Provider<Messages>((ref) => Messages());

/// What the app says of the changes the user makes, so that none is lost
/// unseen (PRD 9.5).
///
/// At the bottom of the screen there is one thing at a time: first the last
/// text, an error or a piece of news, then the last change that can be
/// undone. Flutter alone would keep an error waiting behind "Restore", which
/// does not go away by itself. Here the error shows at once, then the offer
/// that is still good comes back, also when it is the offer that has failed.
class Messages {
  /// Of the whole app: a message outlives the page or the sheet it is about.
  final key = GlobalKey<ScaffoldMessengerState>();

  SnackBar? _text;
  SnackBar? _offer;
  Object? _offerOf;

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
    } on Exception {
      _offer ??= used;
      _sayOf((l10n) => l10n.changeError);
      return false;
    }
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
}

/// At least 48 pixels to touch also on a desktop, where Flutter makes buttons
/// smaller (docs/DESIGN.md).
const touchTarget = ButtonStyle(
  minimumSize: WidgetStatePropertyAll(Size.square(48)),
  visualDensity: VisualDensity.standard,
);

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
