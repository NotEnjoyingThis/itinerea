// SPDX-License-Identifier: GPL-3.0-or-later

import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_theme.dart';
import '../../l10n/generated/app_localizations.dart';
import 'day_schedule.dart';
import 'stop_detail_panel.dart';

/// A time of a day, in minutes from midnight, as the device writes times:
/// 14:30 or 2:30 PM. After midnight it says how many days later it is:
/// "(+1)", or in words for screen readers when [spoken].
String formatClock(BuildContext context, int minutes, {bool spoken = false}) {
  final l10n = AppLocalizations.of(context);
  final time = MaterialLocalizations.of(context).formatTimeOfDay(
    TimeOfDay(hour: minutes ~/ 60 % 24, minute: minutes % 60),
    alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context),
  );
  return switch (minutes ~/ (24 * 60)) {
    0 => time,
    final days when spoken => l10n.timeDaysLaterSpoken(time, days),
    final days => l10n.timeDaysLater(time, days),
  };
}

/// A text with times in it, made by [text] from the times as written: a
/// time of a later day shows "(+1)", and screen readers read it in words.
Text timesText(
  BuildContext context,
  String Function(String Function(int minutes) clock) text, {
  Key? key,
  TextStyle? style,
}) => Text(
  text((minutes) => formatClock(context, minutes)),
  key: key,
  style: style,
  semanticsLabel: text(
    (minutes) => formatClock(context, minutes, spoken: true),
  ),
);

/// The sentence of a warning (F1.3); with [spoken], as screen readers read
/// it.
String warningText(
  BuildContext context,
  StopWarning warning, {
  bool spoken = false,
}) {
  final l10n = AppLocalizations.of(context);
  String clock(int? minutes) =>
      formatClock(context, minutes ?? 0, spoken: spoken);
  return switch (warning.kind) {
    StopWarningKind.late => l10n.warningLate(clock(warning.time)),
    StopWarningKind.beforeOpening => l10n.warningOpens(
      clock(warning.arrival),
      clock(warning.time),
    ),
    StopWarningKind.afterClosing => l10n.warningCloses(
      clock(warning.arrival),
      clock(warning.time),
    ),
    StopWarningKind.closedAllDay => l10n.warningClosedAllDay,
    StopWarningKind.missedDeparture => l10n.warningMissedDeparture(
      clock(warning.time),
    ),
  };
}

/// The free time before something with a fixed time, a stop or a
/// departure, on a line of its own above it (F1.3).
class FreeTimeLine extends StatelessWidget {
  /// Creates the line of [minutes] of free time.
  const FreeTimeLine(this.minutes, {super.key});

  /// Free time, in minutes.
  final int minutes;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final quiet = theme.colorScheme.onSurfaceVariant;
    final l10n = AppLocalizations.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: Row(
        children: [
          Icon(Icons.hourglass_empty_rounded, size: 16, color: quiet),
          const SizedBox(width: 4),
          Expanded(
            child: Text(
              l10n.stopFreeTime(formatDuration(l10n, minutes)),
              style: theme.textTheme.bodySmall?.copyWith(color: quiet),
            ),
          ),
        ],
      ),
    );
  }
}

/// Why a change could not be saved, at the edge of a sheet or of a panel that
/// stays open, where no message is seen. A new one for every try: a screen
/// reader reads it by itself also when the words are the same.
class SaveProblem extends StatelessWidget {
  /// Creates the line of [text].
  SaveProblem(this.text) : super(key: UniqueKey());

  /// The sentence.
  final String text;

  @override
  Widget build(BuildContext context) => SafeArea(
    top: false,
    minimum: const EdgeInsets.fromLTRB(16, 8, 16, 8),
    child: Semantics(
      container: true,
      liveRegion: true,
      child: WarningLine(text),
    ),
  );
}

/// A warning on one line: the icon and the sentence, never the colour
/// alone (docs/DESIGN.md).
class WarningLine extends StatelessWidget {
  /// Creates the line of [text].
  const WarningLine(this.text, {this.spoken, super.key});

  /// Creates the line of [warning] (F1.3), put in a [sentence] when given;
  /// screen readers read its times of the next day in words.
  WarningLine.of(
    BuildContext context,
    StopWarning warning, {
    String Function(String warning) sentence = _alone,
    super.key,
  }) : text = sentence(warningText(context, warning)),
       spoken = sentence(warningText(context, warning, spoken: true));

  static String _alone(String warning) => warning;

  /// The sentence of the warning.
  final String text;

  /// The sentence as screen readers read it, when it differs (times of the
  /// next day).
  final String? spoken;

  @override
  Widget build(BuildContext context) {
    final color = ItinereaColors.of(context).warning;
    final style = Theme.of(context).textTheme.bodySmall?.copyWith(color: color);
    return Padding(
      padding: const EdgeInsets.only(top: 2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            Icons.warning_amber_rounded,
            size: 16,
            color: color,
            semanticLabel: AppLocalizations.of(context).warningLabel,
          ),
          const SizedBox(width: 4),
          Expanded(
            child: Text(text, style: style, semanticsLabel: spoken),
          ),
        ],
      ),
    );
  }
}
