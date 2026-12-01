/// Kalendermonat – Kerneinheit der Planung.
class YearMonth implements Comparable<YearMonth> {
  const YearMonth(this.year, this.month)
      : assert(month >= 1 && month <= 12, 'Monat muss 1..12 sein');

  factory YearMonth.fromIndex(int index) =>
      YearMonth(index ~/ 12, index % 12 + 1);

  factory YearMonth.fromDate(DateTime date) => YearMonth(date.year, date.month);

  final int year;
  final int month;

  /// Fortlaufender Index (Jahr * 12 + Monat - 1), wird so gespeichert.
  int get index => year * 12 + month - 1;

  YearMonth addMonths(int months) => YearMonth.fromIndex(index + months);

  /// Anzahl Monate von this bis [other] (negativ, wenn other davor liegt).
  int monthsUntil(YearMonth other) => other.index - index;

  bool operator <(YearMonth other) => index < other.index;
  bool operator <=(YearMonth other) => index <= other.index;
  bool operator >(YearMonth other) => index > other.index;
  bool operator >=(YearMonth other) => index >= other.index;

  DateTime get firstDay => DateTime(year, month);
  DateTime get lastDay => DateTime(year, month + 1, 0);

  bool contains(DateTime date) => date.year == year && date.month == month;

  static const List<String> shortNames = [
    'Jan', 'Feb', 'Mär', 'Apr', 'Mai', 'Jun',
    'Jul', 'Aug', 'Sep', 'Okt', 'Nov', 'Dez',
  ];

  static const List<String> longNames = [
    'Januar', 'Februar', 'März', 'April', 'Mai', 'Juni',
    'Juli', 'August', 'September', 'Oktober', 'November', 'Dezember',
  ];

  String get shortLabel =>
      '${shortNames[month - 1]} ${(year % 100).toString().padLeft(2, '0')}';

  String get longLabel => '${longNames[month - 1]} $year';

  String toIso() => '$year-${month.toString().padLeft(2, '0')}';

  static YearMonth? tryParse(String value) {
    final match = RegExp(r'^(\d{4})-(\d{2})$').firstMatch(value.trim());
    if (match == null) return null;
    final m = int.parse(match.group(2)!);
    if (m < 1 || m > 12) return null;
    return YearMonth(int.parse(match.group(1)!), m);
  }

  @override
  int compareTo(YearMonth other) => index.compareTo(other.index);

  @override
  bool operator ==(Object other) => other is YearMonth && other.index == index;

  @override
  int get hashCode => index.hashCode;

  @override
  String toString() => toIso();
}
