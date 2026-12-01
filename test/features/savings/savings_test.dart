import 'package:finanztool/core/money/money.dart';
import 'package:finanztool/core/time/year_month.dart';
import 'package:finanztool/features/budget/domain/budget_calculator.dart';
import 'package:finanztool/features/budget/domain/models.dart';
import 'package:finanztool/features/budget/domain/schedule.dart';
import 'package:finanztool/features/debts/domain/debt.dart';
import 'package:finanztool/features/savings/domain/savings.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers.dart';

const start = YearMonth(2027, 1);

Position savingsPosition({Map<YearMonth, Money> overrides = const {}}) => Position(
      id: 'spar',
      name: 'Rücklage',
      categoryId: null,
      payerId: 'a',
      schedule: const Schedule(type: IntervalType.monthly, start: start),
      baseAmount: Money.zero,
      split: const SplitRule(type: SplitType.equal),
      source: PositionSource.savings,
      overrides: overrides,
    );

SavingsPot pot({List<Withdrawal> withdrawals = const [], List<SavingsGoal> goals = const [], int? returnBp}) =>
    SavingsPot(
      id: 'pot',
      positionId: 'spar',
      name: 'Rücklage',
      startBalance: const Money(100000),
      startMonth: start,
      returnBp: returnBp,
      phases: const [
        SavingsPhase(id: 'f1', from: start, to: YearMonth(2027, 6), rate: Money(20000)),
        SavingsPhase(id: 'f2', from: YearMonth(2027, 7), rate: Money(30000)),
      ],
      withdrawals: withdrawals,
      goals: goals,
    );

BudgetCalculator calcFor(SavingsPot p, {Map<YearMonth, Money> overrides = const {}, List<Debt> debts = const [], List<Position> extra = const []}) =>
    BudgetCalculator(BudgetData(
      persons: const [personA, personB],
      positions: [savingsPosition(overrides: overrides), ...extra],
      pots: [p],
      debts: debts,
    ));

void main() {
  group('Sparplan', () {
    test('Phasenwechsel ändert die Rate ab dem richtigen Monat', () {
      final p = pot();
      final calc = calcFor(p);
      expect(calc.savingsRate(p, const YearMonth(2027, 6)), const Money(20000));
      expect(calc.savingsRate(p, const YearMonth(2027, 7)), const Money(30000));
      final plan = calc.potPlan(p, until: const YearMonth(2027, 12));
      expect(plan.balanceAt(const YearMonth(2027, 6)), const Money(100000 + 6 * 20000));
      expect(plan.balanceAt(const YearMonth(2027, 7)), const Money(100000 + 6 * 20000 + 30000));
    });

    test('Entnahme reduziert den Saldo genau im Entnahmemonat', () {
      final p = pot(withdrawals: [
        Withdrawal(id: 'w', date: DateTime(2027, 4, 15), amount: const Money(150000), note: 'Urlaub'),
      ]);
      final plan = calcFor(p).potPlan(p, until: const YearMonth(2027, 12));
      expect(plan.balanceAt(const YearMonth(2027, 3)), const Money(160000));
      expect(plan.balanceAt(const YearMonth(2027, 4)), const Money(160000 + 20000 - 150000));
      expect(plan.months[3].withdrawals, const Money(150000));
      expect(plan.months[2].withdrawals, Money.zero);
      expect(plan.months[4].withdrawals, Money.zero);
    });

    test('Rendite-Annahme wird monatlich auf den Saldo gerechnet', () {
      final p = pot(returnBp: 1200); // 1 % pro Monat
      final plan = calcFor(p).potPlan(p, until: start);
      expect(plan.months.first.returns, const Money(1000));
      expect(plan.balanceAt(start), const Money(100000 + 1000 + 20000));
    });

    test('Ziel: erreichbar, Fehlbetrag, nötige Monatsrate', () {
      final reachable = SavingsGoal(id: 'g1', target: const Money(200000), date: DateTime(2027, 6, 1));
      final missing = SavingsGoal(id: 'g2', target: const Money(500000), date: DateTime(2027, 12, 1));
      final p = pot(goals: [reachable, missing]);
      final plan = calcFor(p).potPlan(p, until: const YearMonth(2028, 12));
      final ok = evaluateGoal(reachable, plan, start);
      expect(ok.reachable, isTrue);
      expect(ok.shortfall, Money.zero);
      final notOk = evaluateGoal(missing, plan, start);
      // Dez 27: 1.000 + 6*200 + 6*300 = 4.000 € -> 1.000 € fehlen, 12 Monate -> 83,34 €.
      expect(notOk.balanceAtTarget, const Money(400000));
      expect(notOk.reachable, isFalse);
      expect(notOk.shortfall, const Money(100000));
      expect(notOk.requiredExtraMonthly, const Money(8334));
      expect(notOk.requiredExtraMonthly * notOk.monthsLeft >= notOk.shortfall, isTrue);
    });
  });

  group('Single Source Budget <-> Sparplan', () {
    test('Budget-Override der Sparrate ändert den Sparplan-Saldo', () {
      final p = pot();
      const march = YearMonth(2027, 3);
      final before = calcFor(p);
      final after = calcFor(p, overrides: {march: const Money(50000)});
      expect(after.positionAmount(savingsPosition(overrides: {march: const Money(50000)}), march), const Money(50000));
      final diff = after.potPlan(p, until: march).balanceAt(march) - before.potPlan(p, until: march).balanceAt(march);
      expect(diff, const Money(30000));
    });

    test('Änderung im Sparplan (Phase) ändert das Budget', () {
      final p = pot();
      final calc = calcFor(p);
      final position = calc.data.positionById('spar')!;
      expect(calc.positionAmount(position, const YearMonth(2027, 2)), const Money(20000));
      expect(calc.positionAmount(position, const YearMonth(2027, 8)), const Money(30000));
      expect(calc.expenses(const YearMonth(2027, 8)), const Money(30000));
    });
  });

  group('Schlussrate aus der Rücklage', () {
    test('verknüpfte Entnahme übernimmt Betrag und Monat der Schlussrate, Budget bleibt neutral', () {
      const due = YearMonth(2027, 6);
      const debt = Debt(
        id: 'd',
        positionId: 'kredit',
        principal: Money(100000),
        startMonth: start,
        rate: Money(10000),
        balloon: Money(40000),
        balloonMonth: due,
      );
      final kredit = Position(
        id: 'kredit',
        name: 'Kredit',
        categoryId: null,
        payerId: 'a',
        schedule: const Schedule(type: IntervalType.monthly, start: start),
        baseAmount: const Money(10000),
        split: const SplitRule(type: SplitType.single, shares: {'a': 0}),
        source: PositionSource.debt,
      );
      final p = pot(withdrawals: [
        Withdrawal(id: 'w', date: DateTime(2020), amount: const Money(1), debtId: 'd'),
      ]);
      final calc = calcFor(p, debts: const [debt], extra: [kredit]);
      final w = p.withdrawals.single;
      expect(calc.withdrawalMonth(w), due);
      expect(calc.withdrawalAmount(w), const Money(40000));
      final june = calc.summarize(due);
      // Juni: Rate 100 + Schlussrate 400 (Rest nach 6 Raten) + Sparrate 200, 400 aus der Rücklage.
      expect(june.expenses, const Money(10000 + 40000 + 20000));
      expect(june.savingsFunding, const Money(40000));
      expect(june.free, june.income + const Money(40000) - june.expenses);
      expect(june.perPerson['a']!.funding, const Money(40000));
      final plan = calc.potPlan(p, until: due);
      expect(plan.months.last.withdrawals, const Money(40000));
    });
  });
}
