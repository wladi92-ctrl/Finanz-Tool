/// Geldbetrag in Cent. Niemals `double`.
class Money implements Comparable<Money> {
  const Money(this.cents);

  factory Money.euros(int euros, [int cents = 0]) =>
      Money(euros * 100 + (euros.isNegative ? -cents : cents));

  final int cents;

  static const Money zero = Money(0);

  Money operator +(Money other) => Money(cents + other.cents);
  Money operator -(Money other) => Money(cents - other.cents);
  Money operator -() => Money(-cents);
  Money operator *(int factor) => Money(cents * factor);

  bool operator <(Money other) => cents < other.cents;
  bool operator <=(Money other) => cents <= other.cents;
  bool operator >(Money other) => cents > other.cents;
  bool operator >=(Money other) => cents >= other.cents;

  bool get isZero => cents == 0;
  bool get isNegative => cents < 0;
  bool get isPositive => cents > 0;

  Money abs() => Money(cents.abs());

  static Money min(Money a, Money b) => a <= b ? a : b;
  static Money max(Money a, Money b) => a >= b ? a : b;

  static Money sum(Iterable<Money> values) =>
      values.fold(Money.zero, (a, b) => a + b);

  /// Ganzzahlige Division mit kaufmännischer Rundung (Hälfte weg von Null).
  static int roundDiv(int numerator, int denominator) {
    if (denominator <= 0) {
      throw ArgumentError.value(denominator, 'denominator', 'muss > 0 sein');
    }
    final q = numerator ~/ denominator;
    final r = numerator.remainder(denominator);
    if (r.abs() * 2 >= denominator) {
      return q + (numerator.isNegative ? -1 : 1);
    }
    return q;
  }

  /// Anteil in Basispunkten (10000 = 100 %), kaufmännisch gerundet.
  Money percent(int basisPoints) => Money(roundDiv(cents * basisPoints, 10000));

  /// Teilt in [parts] gleiche Teile. Rest-Cent gehen an [remainderIndex],
  /// die Summe entspricht immer exakt dem Ausgangsbetrag.
  List<Money> splitEqually(int parts, {int remainderIndex = 0}) {
    if (parts <= 0) {
      throw ArgumentError.value(parts, 'parts', 'muss > 0 sein');
    }
    if (remainderIndex < 0 || remainderIndex >= parts) {
      throw RangeError.range(remainderIndex, 0, parts - 1, 'remainderIndex');
    }
    final base = cents ~/ parts;
    final rest = cents - base * parts;
    final result = List<Money>.filled(parts, Money(base));
    result[remainderIndex] = Money(base + rest);
    return result;
  }

  /// Deutsches Format: 1.234,56 €
  String format({bool withSymbol = true}) {
    final negative = cents < 0;
    final abs = cents.abs();
    final euros = _groupThousands((abs ~/ 100).toString());
    final rest = (abs % 100).toString().padLeft(2, '0');
    final symbol = withSymbol ? ' €' : '';
    return '${negative ? '-' : ''}$euros,$rest$symbol';
  }

  static String _groupThousands(String digits) {
    final buffer = StringBuffer();
    for (var i = 0; i < digits.length; i++) {
      final remaining = digits.length - i;
      buffer.write(digits[i]);
      if (remaining > 1 && remaining % 3 == 1) {
        buffer.write('.');
      }
    }
    return buffer.toString();
  }

  static final RegExp _digits = RegExp(r'^\d+$');
  static final RegExp _fraction = RegExp(r'^\d{1,2}$');

  /// Parst Eingaben wie „1.234,56“, „1234,5“, „12.50“, „-20“, „1.234 €“.
  static Money? tryParse(String raw) {
    var s = raw
        .trim()
        .replaceAll('€', '')
        .replaceAll(' ', '')
        .replaceAll(' ', '');
    if (s.isEmpty || s.length > 18) return null;
    var negative = false;
    if (s.startsWith('-')) {
      negative = true;
      s = s.substring(1);
    } else if (s.startsWith('+')) {
      s = s.substring(1);
    }
    String intPart;
    var fracPart = '';
    if (s.contains(',')) {
      final idx = s.lastIndexOf(',');
      intPart = s.substring(0, idx).replaceAll('.', '');
      fracPart = s.substring(idx + 1);
    } else {
      final idx = s.lastIndexOf('.');
      final singleDot = idx >= 0 && s.indexOf('.') == idx;
      if (singleDot && s.length - idx - 1 <= 2) {
        intPart = s.substring(0, idx);
        fracPart = s.substring(idx + 1);
      } else {
        intPart = s.replaceAll('.', '');
      }
    }
    if (intPart.isEmpty) intPart = '0';
    if (!_digits.hasMatch(intPart)) return null;
    if (fracPart.isNotEmpty && !_fraction.hasMatch(fracPart)) return null;
    final frac = fracPart.isEmpty ? 0 : int.parse(fracPart.padRight(2, '0'));
    final value = int.parse(intPart) * 100 + frac;
    return Money(negative ? -value : value);
  }

  @override
  int compareTo(Money other) => cents.compareTo(other.cents);

  @override
  bool operator ==(Object other) => other is Money && other.cents == cents;

  @override
  int get hashCode => cents.hashCode;

  @override
  String toString() => format();
}
