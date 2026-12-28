/// Calendar dates as printed on an invoice or a pack, with no time of day and
/// no time zone, so a date never shifts by one when the phone changes zone.
///
/// Pure Dart: nothing in `lib/domain/` imports Flutter.
library;

const List<String> monthNames = <String>[
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
  'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
];

/// A wall-calendar day.
class Day implements Comparable<Day> {
  const Day(this.year, this.month, this.day);

  final int year;
  final int month;
  final int day;

  /// The calendar day the phone shows for [at], in its own zone.
  factory Day.of(DateTime at) {
    final l = at.toLocal();
    return Day(l.year, l.month, l.day);
  }

  int get _number => DateTime.utc(year, month, day).millisecondsSinceEpoch ~/ Duration.millisecondsPerDay;

  /// Whole days from this day to [other] (positive when [other] is later).
  int daysUntil(Day other) => other._number - _number;

  bool isAfter(Day o) => compareTo(o) > 0;
  bool isBefore(Day o) => compareTo(o) < 0;

  @override
  int compareTo(Day other) => _number.compareTo(other._number);

  @override
  bool operator ==(Object other) => other is Day && other._number == _number;

  @override
  int get hashCode => _number;

  /// `2026-12-28`: the stored and hashed form.
  String get iso =>
      '${year.toString().padLeft(4, '0')}-${month.toString().padLeft(2, '0')}-${day.toString().padLeft(2, '0')}';

  /// `28 Dec 2026`: the shown form, with the month as a word so 03-04 is never
  /// read as 4 March by one person and 3 April by another.
  String get label => '$day ${monthNames[month - 1]} $year';

  static Day? fromIso(Object? s) {
    if (s is! String) return null;
    final m = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$').firstMatch(s);
    if (m == null) return null;
    return Day._checked(int.parse(m[1]!), int.parse(m[2]!), int.parse(m[3]!));
  }

  static Day? _checked(int y, int m, int d) {
    if (m < 1 || m > 12 || d < 1 || d > daysInMonth(y, m)) return null;
    return Day(y, m, d);
  }

  @override
  String toString() => iso;
}

int daysInMonth(int year, int month) => DateTime.utc(year, month + 1, 0).day;

/// A date read off a pack: either a full day, or only a month and year
/// (`EXP 03/2027`), which this tool never silently turns into the 1st.
class PackDate {
  const PackDate.day(Day d) : year = 0, month = 0, _day = d;
  const PackDate.month(this.year, this.month) : _day = null;

  final int year;
  final int month;
  final Day? _day;

  bool get monthOnly => _day == null;

  /// The latest day this printed date can mean: the day itself, or the last
  /// day of the month. Reading a month-only expiry as its last day is the
  /// cautious reading for a claim: goods are called expired only once even
  /// the most generous reading has passed.
  Day get latest => _day ?? Day(year, month, daysInMonth(year, month));

  /// `03/2027` or `2027-03-15`: the stored and hashed form.
  String get canonical => _day?.iso ?? '${year.toString().padLeft(4, '0')}-${month.toString().padLeft(2, '0')}';

  String get label => _day?.label ?? '${monthNames[month - 1]} $year (month only)';

  static PackDate? fromCanonical(Object? s) {
    if (s is! String) return null;
    final d = Day.fromIso(s);
    if (d != null) return PackDate.day(d);
    final m = RegExp(r'^(\d{4})-(\d{2})$').firstMatch(s);
    if (m == null) return null;
    final mo = int.parse(m[2]!);
    if (mo < 1 || mo > 12) return null;
    return PackDate.month(int.parse(m[1]!), mo);
  }
}

/// A typed date: the value, or why it could not be read. Blank is neither.
class DateParse<T> {
  const DateParse.blank() : value = null, error = null;
  const DateParse.ok(T this.value) : error = null;
  const DateParse.bad(String this.error) : value = null;
  final T? value;
  final String? error;
  bool get isBlank => value == null && error == null;
}

final RegExp _dmy = RegExp(r'^(\d{1,2})[-/. ](\d{1,2})[-/. ](\d{2}|\d{4})$');
final RegExp _my = RegExp(r'^(\d{1,2})[-/. ](\d{2}|\d{4})$');

int _year(String y) => y.length == 2 ? 2000 + int.parse(y) : int.parse(y);

/// Reads a day typed as day-month-year: `28-12-2026`, `28/12/26`.
/// Day first always, as invoices in India and the Philippines print it.
DateParse<Day> parseDay(String input) {
  final s = input.trim();
  if (s.isEmpty) return const DateParse.blank();
  final m = _dmy.firstMatch(s);
  if (m == null) {
    return DateParse.bad('"$input" is not a date. Write day-month-year, like 28-12-2026.');
  }
  final d = Day._checked(_year(m[3]!), int.parse(m[2]!), int.parse(m[1]!));
  if (d == null) return DateParse.bad('"$input" is not a real date.');
  return DateParse.ok(d);
}

/// Reads a pack date: a full day (`15-03-2027`) or a month and year only
/// (`03/2027`, `03/27`).
DateParse<PackDate> parsePackDate(String input) {
  final s = input.trim();
  if (s.isEmpty) return const DateParse.blank();
  final my = _my.firstMatch(s);
  if (my != null) {
    final mo = int.parse(my[1]!);
    if (mo < 1 || mo > 12) return DateParse.bad('"$input": there is no month $mo.');
    return DateParse.ok(PackDate.month(_year(my[2]!), mo));
  }
  final d = parseDay(s);
  if (d.value != null) return DateParse.ok(PackDate.day(d.value!));
  return DateParse.bad(
    '"$input" is not a pack date. Write it as printed: 15-03-2027, or 03/2027 if only the month is printed.',
  );
}

/// [months] after [d], on the same day of the month, or the month's last day
/// when that month is shorter (31 Aug + 6 months = 28 or 29 Feb).
Day addMonths(Day d, int months) {
  final total = d.year * 12 + (d.month - 1) + months;
  final y = total ~/ 12;
  final m = total % 12 + 1;
  final last = daysInMonth(y, m);
  return Day(y, m, d.day > last ? last : d.day);
}

/// The last day, under India's CGST Act s.34(2), by which a supplier must
/// declare a credit note for a supply made on [invoiceDay]: 30 November after
/// the end of the financial year (April to March) of the supply. The section
/// also says "or the date of furnishing of the relevant annual return,
/// whichever is earlier", which this tool cannot know, so it is shown as
/// "at the latest".
Day gstCreditNoteLimit(Day invoiceDay) {
  final fyEndYear = invoiceDay.month >= 4 ? invoiceDay.year + 1 : invoiceDay.year;
  return Day(fyEndYear, 11, 30);
}
