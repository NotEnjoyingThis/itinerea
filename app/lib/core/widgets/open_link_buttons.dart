// SPDX-License-Identifier: GPL-3.0-or-later

import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../l10n/generated/app_localizations.dart';
import '../net/open_link.dart';

/// Opens the phone app with the number of a place, without calling (F1.12);
/// with more than one number it asks which. On a computer, which often has no
/// app that calls and does not say so, it offers to copy the number too.
class OpenPhoneButton extends ConsumerWidget {
  /// Creates the button for [numbers], from [parsePhoneNumbers].
  const OpenPhoneButton(this.numbers, {super.key});

  /// The button for a phone as written; null if it has no number that can be
  /// called for sure.
  static Widget? forText(String text) => switch (parsePhoneNumbers(text)) {
    [] => null,
    final numbers => OpenPhoneButton(numbers),
  };

  /// The numbers to call: at least one.
  final List<String> numbers;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    Future<void> open(String number) =>
        _show(context, ref.read(linkOpenerProvider).openPhone(number), number);
    const icon = Icon(Icons.call_outlined);
    if (const {
      TargetPlatform.windows,
      TargetPlatform.macOS,
      TargetPlatform.linux,
    }.contains(defaultTargetPlatform)) {
      return PopupMenuButton<VoidCallback>(
        key: const Key('openPhone'),
        tooltip: l10n.phoneMenu,
        icon: icon,
        onSelected: (action) => action(),
        itemBuilder: (_) => [
          for (final number in numbers) ...[
            PopupMenuItem(
              value: () => Clipboard.setData(ClipboardData(text: number)),
              child: Text(l10n.phoneCopy(number)),
            ),
            PopupMenuItem(
              value: () => open(number),
              child: Text(l10n.phoneCall(number)),
            ),
          ],
        ],
      );
    }
    return numbers.length == 1
        ? IconButton(
            key: const Key('openPhone'),
            tooltip: l10n.phoneOpen(numbers.single),
            onPressed: () => open(numbers.single),
            icon: icon,
          )
        : PopupMenuButton<String>(
            key: const Key('openPhone'),
            tooltip: l10n.phoneChoose,
            icon: icon,
            onSelected: open,
            itemBuilder: (_) => [
              for (final number in numbers)
                PopupMenuItem(value: number, child: Text(number)),
            ],
          );
  }
}

/// Opens a web page in the browser (F1.12).
class OpenWebButton extends ConsumerWidget {
  /// Creates the button for [address], as written by a person or read from
  /// OpenStreetMap or a file.
  const OpenWebButton(this.address, {super.key});

  /// The button for a website as written; null if there is none.
  static Widget? forText(String text) =>
      text.trim().isEmpty ? null : OpenWebButton(text.trim());

  /// The address to open.
  final String address;

  @override
  Widget build(BuildContext context, WidgetRef ref) => IconButton(
    key: Key('openWeb-$address'),
    tooltip: AppLocalizations.of(context).linkOpen(_shown(address)),
    onPressed: () =>
        _show(context, ref.read(linkOpenerProvider).openWeb(address), address),
    icon: const Icon(Icons.open_in_new_rounded),
  );
}

/// What is shown of a link: a very long one would fill the screen.
String _shown(String text) {
  const longest = 100;
  final characters = text.characters;
  return characters.length > longest ? '${characters.take(longest)}…' : text;
}

/// Waits for [text] to be opened. If it was not, says so and offers to copy
/// it; a link of a kind the app does not open is refused, with the reason.
Future<void> _show(
  BuildContext context,
  Future<OpenOutcome> opening,
  String text,
) async {
  final outcome = await opening;
  if (outcome == OpenOutcome.opened || !context.mounted) return;
  final l10n = AppLocalizations.of(context);
  final refused = outcome == OpenOutcome.refused;
  // A dialog: a message at the bottom would be behind the details of a stop.
  await showDialog<void>(
    context: context,
    builder: (dialog) => AlertDialog(
      scrollable: true,
      content: Text(refused ? l10n.linkRefused : l10n.linkFailed(_shown(text))),
      actions: [
        if (!refused)
          TextButton(
            key: const Key('copyLink'),
            onPressed: () async {
              Navigator.of(dialog).pop();
              await Clipboard.setData(ClipboardData(text: text));
            },
            child: Text(l10n.actionCopy),
          ),
        TextButton(
          key: const Key('closeLinkMessage'),
          onPressed: () => Navigator.of(dialog).pop(),
          child: Text(l10n.actionClose),
        ),
      ],
    ),
  );
}
