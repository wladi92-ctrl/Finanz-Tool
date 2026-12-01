import 'package:finanztool/core/domain/amount_change.dart';
import 'package:finanztool/core/money/money.dart';
import 'package:finanztool/core/time/year_month.dart';
import 'package:finanztool/features/budget/domain/budget_calculator.dart';
import 'package:finanztool/features/budget/domain/matrix.dart';
import 'package:finanztool/features/budget/domain/models.dart';
import 'package:finanztool/features/budget/domain/schedule.dart';
import 'package:finanztool/features/income/domain/income.dart';
import 'package:finanztool/features/split/domain/split.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers.dart';

void main() {
  group('Freie Verfügung', () {
    final data = BudgetData(
      persons: const [personA, personB],
      incomes: const [
        IncomeStream(
          id: 'i1',
          personId: 'a',
          name: 'Gehalt',
          amount: Money(300000),
          from: YearMonth(2027, 1),
          changes: [AmountChange(id: 'c', from: YearMonth(2027, 6), amount: Money(320000))],
        ),
        IncomeStream(id: 'i2', personId: 'b', name: 'Gehalt', amount: Money(200000), from: YearMonth(2027, 1)),
      ],
      specialPayments: const [
        SpecialPayment(id: 's1', personId: 'a', month: YearMonth(2027, 11), amount: Money(150000), label: '13.'),
      ],
      positions: [
        position(id: 'miete', cents: 100000),
        position(id: 'vers', cents: 30000, type: IntervalType.quarterly, payerId: 'b'),
      ],
    );
    final calc = BudgetCalculator(data);

    test('Einkommen − Ausgaben', () {
      final jan = calc.summarize(const YearMonth(2027, 1));
      expect(jan.income, const Money(500000));
      expect(jan.expenses, const Money(130000));
      expect(jan.free, const Money(370000));
      final feb = calc.summarize(const YearMonth(2027, 2));
      expect(feb.expenses, const Money(100000));
      expect(feb.free, const Money(400000));
    });

    test('mit Gehaltsänderung', () {
      final jun = calc.summarize(const YearMonth(2027, 6));
      expect(jun.income, const Money(520000));
      expect(jun.free, const Money(520000 - 100000));
    });

    test('mit Sonderzahlung', () {
      final nov = calc.summarize(const YearMonth(2027, 11));
      expect(nov.income, const Money(520000 + 150000));
      expect(nov.free, const Money(670000 - 100000));
      expect(nov.perPerson['a']!.income, const Money(470000));
    });

    test('Status negativ und knapp', () {
      final tight = BudgetCalculator(BudgetData(
        persons: const [personA],
        settings: const BudgetSettings(tightThreshold: Money(50000)),
        incomes: const [
          IncomeStream(id: 'i', personId: 'a', name: 'x', amount: Money(100000), from: YearMonth(2027, 1)),
        ],
        positions: [
          position(cents: 60000),
          position(id: 'p2', cents: 50000, type: IntervalType.once, start: const YearMonth(2027, 2)),
        ],
      ));
      expect(tight.summarize(const YearMonth(2027, 1)).status, MonthStatus.tight);
      expect(tight.summarize(const YearMonth(2027, 2)).status, MonthStatus.negative);
      expect(tight.summarize(const YearMonth(2027, 3)).status, MonthStatus.tight);
    });
  });

  group('Aufteilung', () {
    test('33,33 % / 66,67 % auf 100,00 € ergibt exakt 100,00 €', () {
      final shares = computeShares(
        rule: const SplitRule(type: SplitType.percent, shares: {'a': 3333, 'b': 6667}),
        amount: const Money(10000),
        personIds: const ['a', 'b'],
        payerId: 'a',
        restPersonId: 'a',
      );
      expect(shares['a'], const Money(3333));
      expect(shares['b'], const Money(6667));
      expect(Money.sum(shares.values), const Money(10000));
    });

    test('Rest-Cent deterministisch an festgelegte Person', () {
      final shares = computeShares(
        rule: const SplitRule(type: SplitType.equal),
        amount: const Money(1001),
        personIds: const ['a', 'b'],
        payerId: 'a',
        restPersonId: 'b',
      );
      expect(shares, {'a': const Money(500), 'b': const Money(501)});
    });

    test('Prozent mit Rundungsrest: Summe immer exakt', () {
      for (var cents = 1; cents < 2000; cents += 7) {
        final shares = computeShares(
          rule: const SplitRule(type: SplitType.percent, shares: {'a': 3333, 'b': 3333, 'c': 3334}),
          amount: Money(cents),
          personIds: const ['a', 'b', 'c'],
          payerId: 'a',
          restPersonId: 'c',
        );
        expect(Money.sum(shares.values), Money(cents));
      }
    });

    test('Validierung', () {
      expect(validateSplit(const SplitRule(type: SplitType.percent, shares: {'a': 5000, 'b': 4000}), ['a', 'b']),
          isNotNull);
      expect(validateSplit(const SplitRule(type: SplitType.percent, shares: {'a': 5000, 'b': 5000}), ['a', 'b']),
          isNull);
      expect(validateSplit(const SplitRule(type: SplitType.single, shares: {'x': 0}), ['a', 'b']), isNotNull);
    });
  });

  group('Ausgleich', () {
    test('A zahlt, B ist zu 50 % Nutznießer: B schuldet A 50 %', () {
      final calc = BudgetCalculator(BudgetData(
        persons: const [personA, personB],
        positions: [
          position(
            cents: 8000,
            payerId: 'a',
            split: const SplitRule(type: SplitType.percent, shares: {'a': 5000, 'b': 5000}),
          ),
        ],
      ));
      final m = calc.summarize(const YearMonth(2027, 1));
      expect(m.perPerson['a']!.balance, const Money(4000));
      expect(m.perPerson['b']!.balance, const Money(-4000));
      expect(m.transfers.single.fromPersonId, 'b');
      expect(m.transfers.single.toPersonId, 'a');
      expect(m.transfers.single.amount, const Money(4000));
    });

    test('Verrechnung mit geglätteten Quartalskosten der anderen Person', () {
      // A zahlt 1.000 € (50/50), B zahlt 300 €/Quartal (50/50, geglättet).
      final calc = BudgetCalculator(BudgetData(
        persons: const [personA, personB],
        positions: [
          position(id: 'fix', cents: 100000, payerId: 'a'),
          position(
            id: 'vers',
            cents: 30000,
            payerId: 'b',
            type: IntervalType.quarterly,
            start: const YearMonth(2027, 1),
            smooth: true,
          ),
        ],
      ));
      for (var i = 0; i < 6; i++) {
        final m = calc.summarize(const YearMonth(2027, 1).addMonths(i));
        expect(m.transfers.single.fromPersonId, 'b');
        expect(m.transfers.single.amount, const Money(45000), reason: 'Monat $i');
      }
      // Haushaltsbudget belastet weiterhin nur den Fälligkeitsmonat.
      expect(calc.summarize(const YearMonth(2027, 1)).expenses, const Money(130000));
      expect(calc.summarize(const YearMonth(2027, 2)).expenses, const Money(100000));
    });

    test('Person-Sicht: freie Verfügung = Einkommen − eigener Anteil', () {
      final calc = BudgetCalculator(BudgetData(
        persons: const [personA, personB],
        incomes: const [
          IncomeStream(id: 'i', personId: 'a', name: 'x', amount: Money(250000), from: YearMonth(2027, 1)),
        ],
        positions: [position(cents: 100000, payerId: 'a')],
      ));
      final a = calc.summarize(const YearMonth(2027, 1)).perPerson['a']!;
      expect(a.share, const Money(50000));
      expect(a.free, const Money(200000));
    });
  });

  group('Geldrechnung über 120 Monate', () {
    test('cent-genau, keine Rundungsfehler', () {
      final data = BudgetData(
        persons: const [personA, personB],
        settings: const BudgetSettings(restCentPersonId: 'b'),
        incomes: const [
          IncomeStream(id: 'i1', personId: 'a', name: 'x', amount: Money(287133), from: YearMonth(2027, 1)),
          IncomeStream(id: 'i2', personId: 'b', name: 'y', amount: Money(199999), from: YearMonth(2027, 1)),
        ],
        positions: [
          position(id: 'p1', cents: 98765, split: const SplitRule(type: SplitType.percent, shares: {'a': 3333, 'b': 6667})),
          position(id: 'p2', cents: 3333, payerId: 'b'),
          position(id: 'p3', cents: 100001, type: IntervalType.yearly, smooth: true),
          position(id: 'p4', cents: 29999, type: IntervalType.quarterly, payerId: 'b', smooth: true,
              split: const SplitRule(type: SplitType.percent, shares: {'a': 1, 'b': 9999})),
        ],
      );
      final calc = BudgetCalculator(data);
      final months = calc.range(const YearMonth(2027, 1), 120);

      var income = 0;
      var expenses = 0;
      var free = 0;
      var settled = 0;
      for (final m in months) {
        income += m.income.cents;
        expenses += m.expenses.cents;
        free += m.free.cents;
        // Anteile + Zahlungen gleichen sich in jedem Monat exakt aus.
        final balanceSum = m.perPerson.values.fold<int>(0, (s, p) => s + p.balance.cents);
        expect(balanceSum, 0);
        settled += m.perPerson.values.fold<int>(0, (s, p) => s + p.share.cents);
      }
      expect(income, (287133 + 199999) * 120);
      expect(expenses, 98765 * 120 + 3333 * 120 + 100001 * 10 + 29999 * 40);
      expect(free, income - expenses);
      // Über volle Perioden sind geglättete und tatsächliche Kosten identisch.
      expect(settled, expenses);
    });
  });

  group('Matrix', () {
    test('liest dieselben Werte wie die Monatsrechnung', () {
      final data = BudgetData(
        persons: const [personA],
        categories: const [Category(id: 'k', name: 'Wohnen')],
        positions: [
          Position(
            id: 'p',
            name: 'Miete',
            categoryId: 'k',
            payerId: 'a',
            schedule: const Schedule(type: IntervalType.monthly, start: YearMonth(2027, 1)),
            baseAmount: const Money(90000),
            split: const SplitRule(type: SplitType.single, shares: {'a': 0}),
            overrides: {const YearMonth(2027, 3): const Money(91000)},
          ),
          position(id: 'o', cents: 500),
        ],
      );
      final calc = BudgetCalculator(data);
      final matrix = buildMatrix(calc, const YearMonth(2027, 1), 12);
      expect(matrix.groups.length, 2);
      expect(matrix.groups.first.category?.name, 'Wohnen');
      final cells = matrix.groups.first.rows.single.cells;
      expect(cells[2].amount, const Money(91000));
      expect(cells[2].isOverride, isTrue);
      for (var i = 0; i < 12; i++) {
        final groupSum = Money.sum(matrix.groups.map((g) => g.totals[i]));
        expect(groupSum, matrix.summaries[i].expenses);
      }
    });
  });
}
