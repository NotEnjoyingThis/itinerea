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
/// earlier ones on the days it names. Public and school holidays (`PH`,
/// `SH`) are ignored: the app does not know them, so they never give a
/// warning.
///
/// Anything else makes [parse] return null: the text is then shown as it
/// is, "not verified", and gives no warning (PRD F1.3). Better no warning
/// than a wrong one.
class OpeningHours {
  const OpeningHours._(this._rules);

  final List<_Rule> _rules;

  /// Reads [text]; null if it is outside what the app understands.
  static OpeningHours? parse(String text) {
    final rules = <_Rule>[];
    try {
      for (final part in text.split(';')) {
        final source = part.trim();
        if (source.isNotEmpty) rules.add(_RuleReader(source).read());
      }
    } on FormatException {
      return null;
    }
    // Nothing left once the holidays are set aside: nothing is known.
    if (rules.every((rule) => rule.weekdays?.isEmpty ?? false)) return null;
    return OpeningHours._(rules);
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
    for (final rule in _rules) {
      if (rule.appliesTo(date)) spans = rule.spans;
    }
    return spans;
  }
}

/// One rule of the text, between two `;`.
class _Rule {
  const _Rule({required this.spans, this.dates, this.weekdays});

  /// Dates it applies to; null for any date.
  final List<_DateRange>? dates;

  /// Days of the week it applies to, from 1 (Monday); null for any day,
  /// empty for a rule about holidays only, which applies to no day.
  final Set<int>? weekdays;

  /// When the place is open; empty when it is closed. A span may end after
  /// midnight, up to 48:00.
  final List<OpenSpan> spans;

  bool appliesTo(LocalDate date) =>
      (dates?.any((range) => range.contains(date)) ?? true) &&
      (weekdays?.contains(date.weekday) ?? true);
}

/// Dates from [from] to [to], both included, written as month * 100 + day.
/// A range that wraps the end of the year has [from] after [to].
class _DateRange {
  const _DateRange(this.from, this.to);

  final int from;
  final int to;

  bool contains(LocalDate date) {
    final key = date.month * 100 + date.day;
    return from <= to ? key >= from && key <= to : key >= from || key <= to;
  }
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

  _Rule read() {
    if (_text == '24/7') return const _Rule(spans: [(from: 0, to: _day)]);
    final dates = _readDates();
    if (dates != null) _literal(':');
    final weekdays = _readWeekdays();
    final spans = _readTimes();
    if (_skipSpaces() != _text.length ||
        (dates == null && weekdays == null && spans == null)) {
      throw FormatException('Unknown opening hours', _text, _at);
    }
    // Days named without times are open all day.
    return _Rule(
      dates: dates,
      weekdays: weekdays,
      spans: spans ?? const [(from: 0, to: _day)],
    );
  }

  List<_DateRange>? _readDates() {
    final first = _readDateRange();
    if (first == null) return null;
    final ranges = [first];
    while (_literal(',')) {
      ranges.add(_readDateRange() ?? _fail());
    }
    return ranges;
  }

  // Jan · Jan-Mar · Dec 25 · Dec 24-26 · Dec 25-Jan 6
  _DateRange? _readDateRange() {
    final startMonth = _readMonth();
    if (startMonth == null) return null;
    final startDay = _readDayNumber();
    if (!_literal('-')) {
      return startDay == null
          ? _DateRange(startMonth * 100 + 1, startMonth * 100 + 31)
          : _DateRange(
              startMonth * 100 + startDay,
              startMonth * 100 + startDay,
            );
    }
    final endMonth = _readMonth();
    final endDay = _readDayNumber();
    if (startDay == null) {
      if (endMonth == null || endDay != null) _fail();
      return _DateRange(startMonth * 100 + 1, endMonth * 100 + 31);
    }
    return _DateRange(
      startMonth * 100 + startDay,
      (endMonth ?? startMonth) * 100 + (endDay ?? _fail()),
    );
  }

  Set<int>? _readWeekdays() {
    final firstDay = _readWeekday();
    if (firstDay == null) return null;
    var day = firstDay;
    final days = <int>{};
    while (true) {
      if (_literal('-')) {
        final last = _readWeekday() ?? _fail();
        // Holidays have no range.
        if (day > 7 || last > 7) _fail();
        for (var each = day; ; each = each % 7 + 1) {
          days.add(each);
          if (each == last) break;
        }
      } else if (day <= 7) {
        days.add(day);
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

  /// 1 to 7 for Monday to Sunday, 8 and 9 for public and school holidays.
  int? _readWeekday() {
    final match = _match(_weekday);
    if (match == null) return null;
    return switch (match[1]!) {
      'PH' => 8,
      'SH' => 9,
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
