import 'package:finanztool/core/money/money.dart';
import 'package:finanztool/core/time/year_month.dart';
import 'package:finanztool/features/budget/domain/budget_calculator.dart';
import 'package:finanztool/features/budget/domain/models.dart';
import 'package:finanztool/features/budget/domain/schedule.dart';
import 'package:finanztool/features/debts/domain/debt.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers.dart';

const start = YearMonth(2027, 1);

void main() {
  group('Tilgung ohne Zins', () {
    test('Pausen und Ratenänderung: Restschuld, Enddatum, letzte Rate gekürzt', () {
      // 1.000 € offen, 150 €/Monat, Pause im März, ab Mai 200 €/Monat.
      const debt = Debt(
        id: 'd',
        positionId: 'p',
        principal: Money(100000),
        startMonth: start,
        rate: Money(15000),
        events: [
          DebtEvent(id: 'e', month: YearMonth(2027, 5), type: DebtEventType.rateChange, amount: Money(20000)),
        ],
      );
      final plan = computeDebtPlan(debt, {const YearMonth(2027, 3): Money.zero});
      // Jan 150, Feb 150, Mär Pause, Apr 150 -> 550 offen, Mai 200, Jun 200 -> 150, Jul 150 (gekürzt).
      expect(plan.balanceAfter(const YearMonth(2027, 3)), const Money(70000));
      expect(plan.monthAt(const YearMonth(2027, 3))!.paused, isTrue);
      expect(plan.balanceAfter(const YearMonth(2027, 4)), const Money(55000));
      expect(plan.balanceAfter(const YearMonth(2027, 6)), const Money(15000));
      expect(plan.endMonth, const YearMonth(2027, 7));
      expect(plan.months.last.regular, const Money(15000));
      expect(plan.months.last.closing, Money.zero);
      expect(plan.totalPaid, const Money(100000));
      // Nach dem Ende wird nichts mehr geplant.
      expect(plan.paymentIn(const YearMonth(2027, 8)), Money.zero);
    });

    test('Sondertilgung verkürzt die Laufzeit, nie Überzahlung', () {
      const debt = Debt(
        id: 'd',
        positionId: 'p',
        principal: Money(50000),
        startMonth: start,
        rate: Money(10000),
        events: [
          DebtEvent(id: 'x', month: YearMonth(2027, 2), type: DebtEventType.extraPayment, amount: Money(99999)),
        ],
      );
      final plan = computeDebtPlan(debt, const {});
      expect(plan.months.length, 2);
      expect(plan.months[1].regular, const Money(10000));
      expect(plan.months[1].extra, const Money(30000));
      expect(plan.totalPaid, const Money(50000));
    });

    test('Override höher als Restschuld wird gekürzt', () {
      const debt = Debt(id: 'd', positionId: 'p', principal: Money(30000), startMonth: start, rate: Money(10000));
      final plan = computeDebtPlan(debt, {start: const Money(500000)});
      expect(plan.months.single.regular, const Money(30000));
    });
  });

  group('Tilgung mit Zins', () {
    test('Annuität: Zinsen monatlich auf die Restschuld, cent-genau', () {
      // 10.000 €, 6 % p. a. -> 0,5 % pro Monat. 1. Monat: 50,00 € Zins.
      const debt = Debt(
        id: 'd',
        positionId: 'p',
        principal: Money(1000000),
        startMonth: start,
        rate: Money(30000),
        interestBp: 600,
      );
      final plan = computeDebtPlan(debt, const {});
      expect(plan.months.first.interest, const Money(5000));
      expect(plan.months.first.closing, const Money(1000000 + 5000 - 30000));
      // Summen stimmen exakt: Zahlungen = Darlehen + Zinsen.
      expect(plan.totalPaid, debt.principal + plan.totalInterest);
      expect(plan.months.last.closing, Money.zero);
      expect(plan.months.last.regular <= const Money(30000), isTrue);
      expect(plan.paidOff, isTrue);
    });

    test('Rate deckt Zinsen nicht: Ende nicht absehbar', () {
      const debt = Debt(
        id: 'd',
        positionId: 'p',
        principal: Money(1000000),
        startMonth: start,
        rate: Money(4000),
        interestBp: 600,
      );
      final plan = computeDebtPlan(debt, const {}, maxMonths: 240);
      expect(plan.paidOff, isFalse);
      expect(plan.endMonth, isNull);
    });

    test('Ballonrate: Restschuld zum Fälligkeitstermin = Schlussrate (± 1 Cent)', () {
      const balloonMonth = YearMonth(2030, 12); // 48 Raten
      const debt = Debt(
        id: 'd',
        positionId: 'p',
        principal: Money(2000000),
        startMonth: start,
        rate: Money(25000),
        interestBp: 399,
        balloon: Money(1100000),
        balloonMonth: balloonMonth,
      );
      final plan = computeDebtPlan(debt, const {});
      final due = plan.monthAt(balloonMonth)!;
      final restBeforeBalloon = due.opening + due.interest - due.regular - due.extra;
      expect((due.balloon - restBeforeBalloon).abs() <= const Money(1), isTrue);
      expect(due.closing, Money.zero);
      expect(plan.endMonth, balloonMonth);
      expect(plan.months.length, 48);
      expect(plan.totalPaid, debt.principal + plan.totalInterest);
    });

    test('Ballonrate ohne Zins entspricht exakt dem Vertragswert', () {
      const debt = Debt(
        id: 'd',
        positionId: 'p',
        principal: Money(1200000),
        startMonth: start,
        rate: Money(10000),
        balloon: Money(840000),
        balloonMonth: YearMonth(2029, 12),
      );
      final plan = computeDebtPlan(debt, const {});
      expect(plan.balloonPayment, debt.balloon);
    });
  });

  group('Tilgung im Budget', () {
    test('Rate fließt automatisch als Position ins Monatsbudget', () {
      const debt = Debt(id: 'd', positionId: 'kredit', principal: Money(25000), startMonth: start, rate: Money(10000));
      final kredit = position(id: 'kredit', cents: 10000).copyWithSource(PositionSource.debt);
      final calc = BudgetCalculator(BudgetData(persons: const [personA], positions: [kredit], debts: const [debt]));
      expect(calc.expenses(start), const Money(10000));
      expect(calc.expenses(const YearMonth(2027, 3)), const Money(5000));
      expect(calc.expenses(const YearMonth(2027, 4)), Money.zero);
      expect(calc.expenses(const YearMonth(2026, 12)), Money.zero);
    });
  });
}

extension on Position {
  Position copyWithSource(PositionSource source) => Position(
        id: id,
        name: name,
        categoryId: categoryId,
        payerId: payerId,
        schedule: Schedule(type: IntervalType.monthly, start: schedule.start),
        baseAmount: baseAmount,
        split: split,
        overrides: overrides,
        source: source,
      );
}
