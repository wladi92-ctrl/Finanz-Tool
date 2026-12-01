import '../../../core/time/year_month.dart';

enum IntervalType {
  monthly('monatlich'),
  quarterly('quartalsweise'),
  yearly('jährlich'),
  once('einmalig'),
  custom('in gewählten Monaten');

  const IntervalType(this.label);
  final String label;

  static IntervalType fromName(String name) =>
      IntervalType.values.firstWhere((e) => e.name == name, orElse: () => IntervalType.monthly);
}

/// Wann eine Position fällig ist.
class Schedule {
  const Schedule({
    required this.type,
    required this.start,
    this.end,
    this.customMonths = const {},
  });

  final IntervalType type;

  /// Erster Fälligkeitsmonat. Bei quartalsweise/jährlich bestimmt er den Rhythmus.
  final YearMonth start;

  /// Letzter Monat (inklusive), null = unbegrenzt.
  final YearMonth? end;

  /// Kalendermonate 1..12 für [IntervalType.custom].
  final Set<int> customMonths;

  bool isActive(YearMonth month) {
    if (month < start) return false;
    final last = end;
    return last == null || month <= last;
  }

  bool isDue(YearMonth month) {
    if (!isActive(month)) return false;
    final offset = start.monthsUntil(month);
    return switch (type) {
      IntervalType.monthly => true,
      IntervalType.quarterly => offset % 3 == 0,
      IntervalType.yearly => offset % 12 == 0,
      IntervalType.once => offset == 0,
      IntervalType.custom => customMonths.contains(month.month),
    };
  }

  /// Periodenlänge in Monaten für Intervalle, die sich glätten lassen.
  int? get periodMonths => switch (type) {
        IntervalType.quarterly => 3,
        IntervalType.yearly => 12,
        _ => null,
      };

  /// Fälligkeitsmonat der Periode, in der [month] liegt.
  YearMonth? cycleStartFor(YearMonth month) {
    final period = periodMonths;
    if (period == null || month < start) return null;
    final cycle = start.addMonths((start.monthsUntil(month) ~/ period) * period);
    final last = end;
    if (last != null && cycle > last) return null;
    return cycle;
  }

  static int maskOf(Set<int> months) {
    var mask = 0;
    for (final m in months) {
      if (m >= 1 && m <= 12) mask |= 1 << (m - 1);
    }
    return mask;
  }

  static Set<int> monthsFromMask(int mask) => {
        for (var m = 1; m <= 12; m++)
          if (mask & (1 << (m - 1)) != 0) m,
      };
}
