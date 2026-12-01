import 'package:finanztool/core/money/money.dart';
import 'package:finanztool/core/time/year_month.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Money', () {
    test('Format deutsch', () {
      expect(const Money(123456).format(), '1.234,56 €');
      expect(const Money(-5).format(withSymbol: false), '-0,05');
      expect(const Money(100000000).format(withSymbol: false), '1.000.000,00');
      expect(Money.zero.format(withSymbol: false), '0,00');
    });

    test('Parsen', () {
      expect(Money.tryParse('1.234,56'), const Money(123456));
      expect(Money.tryParse('1234,5'), const Money(123450));
      expect(Money.tryParse('12.50'), const Money(1250));
      expect(Money.tryParse('1.234'), const Money(123400));
      expect(Money.tryParse('-20'), const Money(-2000));
      expect(Money.tryParse('1.234,56 €'), const Money(123456));
      expect(Money.tryParse('abc'), isNull);
      expect(Money.tryParse('1,234'), isNull);
      expect(Money.tryParse(''), isNull);
    });

    test('Kaufmännische Rundung', () {
      expect(Money.roundDiv(5, 10), 1);
      expect(Money.roundDiv(4, 10), 0);
      expect(Money.roundDiv(-5, 10), -1);
      expect(Money.roundDiv(-4, 10), 0);
      expect(const Money(1).percent(5000), const Money(1)); // 0,5 Cent -> 1 Cent
    });

    test('Gleiche Teile: Summe bleibt exakt', () {
      final parts = const Money(10000).splitEqually(3, remainderIndex: 1);
      expect(parts, [const Money(3333), const Money(3334), const Money(3333)]);
      expect(Money.sum(parts), const Money(10000));
      final negative = const Money(-100).splitEqually(3);
      expect(Money.sum(negative), const Money(-100));
    });
  });

  group('YearMonth', () {
    test('Arithmetik über Jahresgrenzen', () {
      const m = YearMonth(2026, 11);
      expect(m.addMonths(3), const YearMonth(2027, 2));
      expect(m.addMonths(-11), const YearMonth(2025, 12));
      expect(m.monthsUntil(const YearMonth(2028, 1)), 14);
      expect(YearMonth.fromIndex(m.index), m);
    });

    test('Parsen und Labels', () {
      expect(YearMonth.tryParse('2027-03'), const YearMonth(2027, 3));
      expect(YearMonth.tryParse('2027-13'), isNull);
      expect(const YearMonth(2027, 3).shortLabel, 'Mär 27');
      expect(const YearMonth(2027, 3).longLabel, 'März 2027');
    });
  });
}
