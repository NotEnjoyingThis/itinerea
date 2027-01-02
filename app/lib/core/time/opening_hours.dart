// SPDX-License-Identifier: GPL-3.0-or-later

import '../models/time.dart';

/// A time when a place is open on one day, in minutes from midnight: from
/// `from` (included) to `to` (excluded).
typedef OpenSpan = ({int from, int to});

const int _day = 24 * 60;

/// Opening hours in the OpenStreetMap `opening_hours` format, read as far as
/// Itinerea understands them (F1.3).
///
/// [parse] reads a part of the format: `24/7`; days of the week, also in
/// ranges and lists; months and dates (`Apr-Oct`, `Dec 25`, `Dec 24-26`),
/// optionally followed by `:`; one or more times, also past midnight; `off`
/// and `closed`. Rules are separated by `;`, and a later rule replaces the
/// earlier ones on the days it names. The [rules] keep public and school
/// holidays (`PH`, `SH`), but [openOn] ignores them: the app does not know
/// when they are, so they never give a warning.
///
/// Anything else makes [parse] return null: the text is then shown as it
/// is, "not verified", and gives no warning (PRD F1.3). Better no warning
/// than a wrong one.
class OpeningHours {
  const OpeningHours._(this.rules);

  /// The rules, in the order they are written.
  final List<OpeningRule> rules;

  /// Reads [text]; null if it is outside what the app understands.
  static OpeningHours? parse(String text) {
    final rules = <OpeningRule>[];
    try {
      for (final part in text.split(';')) {
        final source = part.trim();
        if (source.isNotEmpty) rules.add(_RuleReader(source).read());
      }
    } on FormatException {
      return null;
    }
    // Nothing left once the holidays are set aside: nothing is known.
    if (rules.every(
      (rule) => rule.weekdays?.every((range) => range.from > 7) ?? false,
    )) {
      return null;
    }
    return OpeningHours._(rules);
  }

  /// True if the [rules], read one after the other, say when the place is
  /// open. A later rule replaces the earlier ones on the days it names, and
  /// that is clear only as an exception: "Mo-Fr 09:00-18:00; We off". In
  /// "Mo-Fr 09:00-13:00; Mo-Fr 15:00-19:00" the place seems open twice a day
  /// but is open only in the afternoon, and in "Su off; Mo-Su 10:00-18:00"
  /// it seems closed on Sunday but never is.
  bool get readsRuleByRule {
    // The rules that hold on some day, with the dates and the days they name
    // that do.
    final holding = <Object>{};
    for (
      var date = DateTime.utc(2024);
      date.year == 2024;
      date = date.add(const Duration(days: 1))
    ) {
      final at = date.month * 100 + date.day;
      for (var day = 1; day <= OpeningRule.schoolHolidays; day++) {
        final named = [
          for (final rule in rules)
            if (rule._names(at, day)) rule,
        ];
        if (named.isEmpty) continue;
        final held = named.removeLast();
        if (named.any((rule) => rule._seemsAddedTo(held))) return false;
        holding
          ..add(held)
          ..addAll([...?held.dates].where((range) => range.contains(at)))
          ..addAll(
            [...?held.weekdays].where((range) => OpeningRule._has(range, day)),
          );
      }
    }
    return rules.every(
      (rule) => holding.containsAll([rule, ...?rule.dates, ...?rule.weekdays]),
    );
  }

  /// When the place is open on [date], by start: the times of that day, and
  /// the part after midnight of the times of the day before.
  List<OpenSpan> openOn(LocalDate date) => [
    for (final span in _spansOf(date.addDays(-1)))
      if (span.to > _day) (from: 0, to: span.to - _day),
    for (final span in _spansOf(date))
      (from: span.from, to: span.to > _day ? _day : span.to),
  ]..sort((a, b) => a.from.compareTo(b.from));

  // The last rule that names the day decides it.
  List<OpenSpan> _spansOf(LocalDate date) {
    var spans = const <OpenSpan>[];
    for (final rule in rules) {
      if (rule.appliesTo(date)) spans = rule.spans;
    }
    return spans;
  }
}

/// One rule of the text, between two `;`.
class OpeningRule {
  /// Creates a rule.
  const OpeningRule({required this.spans, this.dates, this.weekdays});

  /// The public holidays (`PH`), among the [weekdays].
  static const publicHolidays = 8;

  /// The school holidays (`SH`), among the [weekdays].
  static const schoolHolidays = 9;

  /// Dates it applies to, each written as month * 100 + day; null for any
  /// date. Whole months go from 1 to 31.
  final List<OpeningRange>? dates;

  /// Days of the week it applies to, from 1 (Monday), and the holidays it
  /// names, [publicHolidays] and [schoolHolidays]; null for any day.
  final List<OpeningRange>? weekdays;

  /// When the place is open; empty when it is closed. A span may end after
  /// midnight, up to 48:00.
  final List<OpenSpan> spans;

  /// True if it names [date], as a date or as a day of the week.
  bool appliesTo(LocalDate date) =>
      _names(date.month * 100 + date.day, date.weekday);

  bool _names(int date, int day) =>
      (dates?.any((range) => range.contains(date)) ?? true) &&
      (weekdays?.any((range) => _has(range, day)) ?? true);

  // No range has the holidays inside, not even "Su-Th".
  static bool _has(OpeningRange range, int day) =>
      range.from == day || day <= DateTime.sunday && range.contains(day);

  /// True if both are open, and never at the same time.
  bool _seemsAddedTo(OpeningRule other) =>
      spans.isNotEmpty &&
      other.spans.isNotEmpty &&
      !spans.any((a) => other.spans.any((b) => a.from < b.to && b.from < a.to));
}

/// Days from [from] to [to], both included, as they are written. A range
/// that wraps the end of the week or of the year has [from] after [to].
class OpeningRange {
  /// Creates a range.
  const OpeningRange(this.from, this.to);

  /// The first day.
  final int from;

  /// The last day.
  final int to;

  /// True if [day] is in it.
  bool contains(int day) =>
      from <= to ? day >= from && day <= to : day >= from || day <= to;
}

/// Reads one rule. Throws a [FormatException] for anything it does not know.
class _RuleReader {
  _RuleReader(this._text);

  final String _text;
  int _at = 0;

  static const _months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];
  static const _weekdays = ['Mo', 'Tu', 'We', 'Th', 'Fr', 'Sa', 'Su'];
  static final _spaces = RegExp(r'\s*');
  static final _month = RegExp(
    r'(Jan|Feb|Mar|Apr|May|Jun|Jul|Aug|Sep|Oct|Nov|Dec)\b',
  );
  // A day of the month, never the hour of a time.
  static final _dayNumber = RegExp(r'([0-3]?\d)(?![\d:])');
  static final _weekday = RegExp(r'(Mo|Tu|We|Th|Fr|Sa|Su|PH|SH)\b');
  static final _clock = RegExp(r'(\d{1,2}):([0-5]\d)');

  OpeningRule read() {
    if (_text == '24/7') return const OpeningRule(spans: [(from: 0, to: _day)]);
    final dates = _readDates();
    if (dates != null) _literal(':');
    final weekdays = _readWeekdays();
    final spans = _readTimes();
    if (_skipSpaces() != _text.length ||
        (dates == null && weekdays == null && spans == null)) {
      throw FormatException('Unknown opening hours', _text, _at);
    }
    // Days named without times are open all day.
    return OpeningRule(
      dates: dates,
      weekdays: weekdays,
      spans: spans ?? const [(from: 0, to: _day)],
    );
  }

  List<OpeningRange>? _readDates() {
    final first = _readDateRange();
    if (first == null) return null;
    final ranges = [first];
    while (_literal(',')) {
      ranges.add(_readDateRange() ?? _fail());
    }
    return ranges;
  }

  // Jan · Jan-Mar · Dec 25 · Dec 24-26 · Dec 25-Jan 6
  OpeningRange? _readDateRange() {
    final startMonth = _readMonth();
    if (startMonth == null) return null;
    final startDay = _readDayNumber();
    if (!_literal('-')) {
      return startDay == null
          ? OpeningRange(startMonth * 100 + 1, startMonth * 100 + 31)
          : OpeningRange(
              startMonth * 100 + startDay,
              startMonth * 100 + startDay,
            );
    }
    final endMonth = _readMonth();
    final endDay = _readDayNumber();
    if (startDay == null) {
      if (endMonth == null || endDay != null) _fail();
      return OpeningRange(startMonth * 100 + 1, endMonth * 100 + 31);
    }
    return OpeningRange(
      startMonth * 100 + startDay,
      (endMonth ?? startMonth) * 100 + (endDay ?? _fail()),
    );
  }

  List<OpeningRange>? _readWeekdays() {
    final firstDay = _readWeekday();
    if (firstDay == null) return null;
    var day = firstDay;
    final days = <OpeningRange>[];
    while (true) {
      if (_literal('-')) {
        final last = _readWeekday() ?? _fail();
        // Holidays have no range.
        if (day > 7 || last > 7) _fail();
        days.add(OpeningRange(day, last));
      } else {
        days.add(OpeningRange(day, day));
      }
      if (!_literal(',')) return days;
      day = _readWeekday() ?? _fail();
    }
  }

  /// Null when the rule names no time; empty when it says closed.
  List<OpenSpan>? _readTimes() {
    if (_word('off') || _word('closed')) return const [];
    if (_word('open')) return null;
    final first = _readSpan();
    if (first == null) return null;
    final spans = [first];
    while (_literal(',')) {
      spans.add(_readSpan() ?? _fail());
    }
    _word('open');
    return spans;
  }

  OpenSpan? _readSpan() {
    final from = _readClock();
    if (from == null) return null;
    if (!_literal('-')) _fail();
    final to = _readClock() ?? _fail();
    if (from >= _day) _fail();
    // An end at or before the start is after midnight.
    final end = to <= from ? to + _day : to;
    if (end > 2 * _day) _fail();
    return (from: from, to: end);
  }

  int? _readClock() {
    final match = _match(_clock);
    if (match == null) return null;
    final minutes = int.parse(match[1]!) * 60 + int.parse(match[2]!);
    return minutes <= 2 * _day ? minutes : _fail();
  }

  int? _readMonth() {
    final match = _match(_month);
    return match == null ? null : _months.indexOf(match[1]!) + 1;
  }

  int? _readDayNumber() {
    final match = _match(_dayNumber);
    if (match == null) return null;
    final day = int.parse(match[1]!);
    return day >= 1 && day <= 31 ? day : _fail();
  }

  /// 1 to 7 for Monday to Sunday, or one of the holidays.
  int? _readWeekday() {
    final match = _match(_weekday);
    if (match == null) return null;
    return switch (match[1]!) {
      'PH' => OpeningRule.publicHolidays,
      'SH' => OpeningRule.schoolHolidays,
      final day => _weekdays.indexOf(day) + 1,
    };
  }

  int _skipSpaces() => _at = _spaces.matchAsPrefix(_text, _at)!.end;

  Match? _match(RegExp pattern) {
    final match = pattern.matchAsPrefix(_text, _skipSpaces());
    if (match != null) _at = match.end;
    return match;
  }

  bool _literal(String text) {
    if (!_text.startsWith(text, _skipSpaces())) return false;
    _at += text.length;
    return true;
  }

  bool _word(String word) => _match(RegExp('$word\\b')) != null;

  Never _fail() => throw FormatException('Unknown opening hours', _text, _at);
}
