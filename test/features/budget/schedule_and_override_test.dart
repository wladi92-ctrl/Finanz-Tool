import 'package:finanztool/core/domain/amount_change.dart';
import 'package:finanztool/core/money/money.dart';
import 'package:finanztool/core/time/year_month.dart';
import 'package:finanztool/features/budget/domain/budget_calculator.dart';
import 'package:finanztool/features/budget/domain/models.dart';
import 'package:finanztool/features/budget/domain/schedule.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers.dart';

List<int> dueMonths(Position p, YearMonth from, int count) => [
      for (var i = 0; i < count; i++)
        if (BudgetCalculator(BudgetData(persons: const [personA], positions: [p]))
            .positionAmount(p, from.addMonths(i))
            .isPositive)
          from.addMonths(i).month,
    ];

void main() {
  group('Intervalle', () {
    test('quartalsweise nur in Quartalsmonaten ab Startmonat', () {
      final p = position(type: IntervalType.quarterly, start: const YearMonth(2027, 2));
      expect(dueMonths(p, const YearMonth(2027, 1), 12), [2, 5, 8, 11]);
      // Vor dem Start nichts.
      expect(p.schedule.isDue(const YearMonth(2026, 11)), isFalse);
    });

    test('jährlich nur im Fälligkeitsmonat', () {
      final p = position(type: IntervalType.yearly, start: const YearMonth(2027, 9));
      expect(dueMonths(p, const YearMonth(2027, 1), 36), [9, 9, 9]);
      expect(p.schedule.isDue(const YearMonth(2028, 9)), isTrue);
      expect(p.schedule.isDue(const YearMonth(2028, 10)), isFalse);
    });

    test('einmalig und gewählte Monate', () {
      final once = position(type: IntervalType.once, start: const YearMonth(2027, 4));
      expect(dueMonths(once, const YearMonth(2027, 1), 24), [4]);
      final custom = position(type: IntervalType.custom, customMonths: {3, 12});
      expect(dueMonths(custom, const YearMonth(2027, 1), 12), [3, 12]);
    });

    test('Enddatum begrenzt', () {
      final p = position(end: const YearMonth(2027, 3));
      expect(dueMonths(p, const YearMonth(2027, 1), 6), [1, 2, 3]);
    });

    test('jährliche Kosten als Monatsanteil bei geglätteter Abrechnung', () {
      final p = position(type: IntervalType.yearly, start: const YearMonth(2027, 1), cents: 12001, smooth: true);
      final calc = BudgetCalculator(BudgetData(persons: const [personA], positions: [p]));
      final parts = [for (var i = 0; i < 12; i++) calc.settlementAmount(p, const YearMonth(2027, 1).addMonths(i))];
      expect(Money.sum(parts), const Money(12001));
      expect(parts.first, const Money(1001));
      expect(parts[1], const Money(1000));
      // Budget belastet weiterhin nur den Fälligkeitsmonat.
      expect(calc.positionAmount(p, const YearMonth(2027, 2)), Money.zero);
      expect(calc.positionAmount(p, const YearMonth(2027, 1)), const Money(12001));
    });
  });

  group('Overrides', () {
    test('ändert nur den Monat, Zurücksetzen stellt Grundregel her', () {
      const m = YearMonth(2027, 5);
      final base = position(cents: 5000);
      final overridden = position(cents: 5000, overrides: {m: const Money(7500)});
      final calc = BudgetCalculator(BudgetData(persons: const [personA], positions: [overridden]));
      expect(calc.positionAmount(overridden, m), const Money(7500));
      expect(calc.positionAmount(overridden, m.addMonths(-1)), const Money(5000));
      expect(calc.positionAmount(overridden, m.addMonths(1)), const Money(5000));
      expect(calc.isOverridden(overridden, m), isTrue);

      // „Zurücksetzen“ = Override entfernt.
      final reset = BudgetCalculator(BudgetData(persons: const [personA], positions: [base]));
      expect(reset.positionAmount(base, m), const Money(5000));
      expect(reset.isOverridden(base, m), isFalse);
    });

    test('Override auch in Nicht-Fälligkeitsmonat möglich', () {
      final p = position(
        type: IntervalType.quarterly,
        start: const YearMonth(2027, 1),
        overrides: {const YearMonth(2027, 2): const Money(100)},
      );
      final calc = BudgetCalculator(BudgetData(persons: const [personA], positions: [p]));
      expect(calc.positionAmount(p, const YearMonth(2027, 2)), const Money(100));
      expect(calc.positionAmount(p, const YearMonth(2027, 3)), Money.zero);
    });

    test('Betragsänderung ab Monat', () {
      final p = Position(
        id: 'x',
        name: 'Miete',
        categoryId: null,
        payerId: 'a',
        schedule: const Schedule(type: IntervalType.monthly, start: YearMonth(2027, 1)),
        baseAmount: const Money(90000),
        split: const SplitRule(type: SplitType.single, shares: {'a': 0}),
        amountChanges: const [
          AmountChange(id: 'c1', from: YearMonth(2027, 7), amount: Money(95000)),
        ],
      );
      expect(p.scheduledAmount(const YearMonth(2027, 6)), const Money(90000));
      expect(p.scheduledAmount(const YearMonth(2027, 7)), const Money(95000));
      expect(p.scheduledAmount(const YearMonth(2030, 1)), const Money(95000));
    });
  });
}
