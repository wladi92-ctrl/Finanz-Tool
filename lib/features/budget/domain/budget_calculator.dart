import '../../../core/money/money.dart';
import '../../../core/time/year_month.dart';
import '../../debts/domain/debt.dart';
import '../../savings/domain/savings.dart';
import '../../split/domain/settlement.dart';
import '../../split/domain/settlement_record.dart';
import '../../split/domain/split.dart';
import 'models.dart';

enum MonthStatus { ok, tight, negative }

/// Monatswerte einer Person.
class PersonMonth {
  const PersonMonth({
    required this.personId,
    required this.income,
    required this.share,
    required this.paid,
    this.funding = Money.zero,
  });

  final String personId;
  final Money income;

  /// Eigener Anteil an den Kosten (wirtschaftlich).
  final Money share;

  /// Für die Abrechnung angesetzte Zahlungen (bei geglätteten Positionen
  /// anteilig je Monat).
  final Money paid;

  /// Anteil an Entnahmen aus Spartöpfen, die Budgetkosten decken
  /// (z. B. Schlussrate aus der Rücklage).
  final Money funding;

  /// Freie Verfügung dieser Person = Einkommen + Entnahmen − eigener Anteil.
  Money get free => income + funding - share;

  /// Positiv: bekommt Ausgleich. Negativ: schuldet Ausgleich.
  Money get balance => paid - share;
}

class MonthSummary {
  const MonthSummary({
    required this.month,
    required this.income,
    required this.expenses,
    required this.status,
    required this.perPerson,
    required this.transfers,
    this.savingsFunding = Money.zero,
  });

  final YearMonth month;
  final Money income;
  final Money expenses;
  final MonthStatus status;
  final Map<String, PersonMonth> perPerson;
  final List<Transfer> transfers;

  /// Entnahmen aus Spartöpfen, die mit einer Budgetzahlung verknüpft sind.
  final Money savingsFunding;

  /// Freie Verfügung des Haushalts = Einkommen + verknüpfte Entnahmen − Ausgaben.
  Money get free => income + savingsFunding - expenses;
}

/// Gesamte Monatsrechnung. Reine Funktion der Daten, keine UI-Logik.
class BudgetCalculator {
  BudgetCalculator(this.data);

  final BudgetData data;

  final Map<String, DebtPlan> _debtPlans = {};
  final Map<String, PotPlan> _potPlans = {};

  // ------------------------------------------------------------ Positionen

  /// Tatsächlicher Betrag der Position im Monat. Bei Schulden aus dem
  /// Tilgungsplan, bei Sparen aus Phasen bzw. Override – jeweils eine Quelle.
  Money positionAmount(Position position, YearMonth month) {
    switch (position.source) {
      case PositionSource.debt:
        final debt = data.debtForPosition(position.id);
        if (debt != null) return debtPlan(debt).paymentIn(month);
      case PositionSource.savings:
        final pot = data.potForPosition(position.id);
        if (pot != null) return savingsRate(pot, month);
      case PositionSource.gifts:
        return Money.max(_manualAmount(position, month), giftsInMonth(position, month));
      case PositionSource.manual:
        break;
    }
    return _manualAmount(position, month);
  }

  Money _manualAmount(Position position, YearMonth month) {
    final override = position.overrides[month];
    if (override != null) return override;
    if (!position.schedule.isDue(month)) return Money.zero;
    return position.scheduledAmount(month);
  }

  /// Summe der Geschenk-Anlässe im Monat, die zu dieser Position gehören.
  /// Anlässe ohne Positionsbezug zählen zur ersten Geschenke-Position.
  Money giftsInMonth(Position position, YearMonth month) {
    final isDefault = data.giftsPosition?.id == position.id;
    return Money.sum(data.gifts
        .where((g) => g.month == month && (g.positionId == position.id || (isDefault && g.positionId == null)))
        .map((g) => g.budget));
  }

  /// Betrag laut Grundregel, ohne Override dieses Monats.
  Money ruleAmount(Position position, YearMonth month) {
    switch (position.source) {
      case PositionSource.debt:
        final debt = data.debtForPosition(position.id);
        if (debt != null) {
          if (month < debt.startMonth) return Money.zero;
          return debt.rateAt(month);
        }
      case PositionSource.savings:
        final pot = data.potForPosition(position.id);
        if (pot != null) return month < pot.startMonth ? Money.zero : pot.phaseRate(month);
      case PositionSource.manual:
      case PositionSource.gifts:
        break;
    }
    if (!position.schedule.isDue(month)) return Money.zero;
    return position.scheduledAmount(month);
  }

  bool isOverridden(Position position, YearMonth month) =>
      position.overrides.containsKey(month);

  /// Betrag, der im Monat für die Abrechnung zwischen Personen angesetzt wird.
  /// Bei geglätteten Quartals-/Jahreskosten der Monatsanteil der Periode.
  Money settlementAmount(Position position, YearMonth month) {
    final period = position.schedule.periodMonths;
    if (!position.smoothSplit || period == null || position.source != PositionSource.manual) {
      return positionAmount(position, month);
    }
    var result = Money.zero;
    final cycle = position.schedule.cycleStartFor(month);
    if (cycle != null) {
      final total = positionAmount(position, cycle);
      result = total.splitEqually(period)[cycle.monthsUntil(month)];
    }
    if (!position.schedule.isDue(month)) {
      // Override in einem Nicht-Fälligkeitsmonat ist ein Zusatzbetrag.
      final extra = position.overrides[month];
      if (extra != null) result += extra;
    }
    return result;
  }

  // --------------------------------------------------------------- Schulden

  DebtPlan debtPlan(Debt debt) => _debtPlans.putIfAbsent(debt.id, () {
        final position = data.positionById(debt.positionId);
        return computeDebtPlan(debt, position?.overrides ?? const {});
      });

  // ----------------------------------------------------------------- Sparen

  /// Sparrate des Topfs im Monat: Override der Budgetposition, sonst Phase.
  Money savingsRate(SavingsPot pot, YearMonth month) {
    if (month < pot.startMonth) return Money.zero;
    final position = data.positionById(pot.positionId);
    final override = position?.overrides[month];
    if (override != null) return override;
    return pot.phaseRate(month);
  }

  Money withdrawalAmount(Withdrawal w) {
    final debt = data.debtById(w.debtId);
    if (debt == null) return w.amount;
    return debtPlan(debt).balloonPayment ?? w.amount;
  }

  YearMonth withdrawalMonth(Withdrawal w) {
    final debt = data.debtById(w.debtId);
    return debt?.balloonMonth ?? w.month;
  }

  YearMonth get planningEnd {
    final now = YearMonth.fromDate(DateTime.now());
    return now.addMonths(data.settings.horizonYears * 12);
  }

  PotPlan potPlan(SavingsPot pot, {YearMonth? until}) {
    final end = until ?? planningEnd;
    final cached = _potPlans[pot.id];
    if (cached != null && cached.months.isNotEmpty && cached.months.last.month >= end) {
      return cached;
    }
    final plan = computePotPlan(
      pot,
      until: end,
      contribution: (m) => savingsRate(pot, m),
      withdrawalAmount: withdrawalAmount,
      withdrawalMonth: withdrawalMonth,
    );
    _potPlans[pot.id] = plan;
    return plan;
  }

  /// Entnahmen in [month], die eine Schlussrate im Budget decken – je Schuld.
  Map<String, Money> _fundingByDebt(YearMonth month) {
    final result = <String, Money>{};
    for (final pot in data.pots) {
      for (final w in pot.withdrawals) {
        final debtId = w.debtId;
        if (debtId == null || data.debtById(debtId) == null) continue;
        if (withdrawalMonth(w) != month) continue;
        result[debtId] = (result[debtId] ?? Money.zero) + withdrawalAmount(w);
      }
    }
    return result;
  }

  // ---------------------------------------------------------------- Einkommen

  Money incomeOf(String personId, YearMonth month) {
    var total = Money.zero;
    for (final stream in data.incomes) {
      if (stream.personId == personId) total += stream.amountIn(month);
    }
    for (final special in data.specialPayments) {
      if (special.personId == personId && special.month == month) total += special.amount;
    }
    return total;
  }

  Money householdIncome(YearMonth month) {
    var total = Money.zero;
    for (final stream in data.incomes) {
      total += stream.amountIn(month);
    }
    for (final special in data.specialPayments) {
      if (special.month == month) total += special.amount;
    }
    return total;
  }

  Money expenses(YearMonth month) =>
      Money.sum(data.positions.map((p) => positionAmount(p, month)));

  MonthStatus statusFor(Money free) {
    if (free.isNegative) return MonthStatus.negative;
    final threshold = data.settings.tightThreshold;
    if (threshold != null && free < threshold) return MonthStatus.tight;
    return MonthStatus.ok;
  }

  // ----------------------------------------------------------------- Monat

  MonthSummary summarize(YearMonth month) {
    final ids = data.personIds;
    final restId = data.restCentPersonId;
    final shares = {for (final id in ids) id: Money.zero};
    final paid = {for (final id in ids) id: Money.zero};
    final funding = {for (final id in ids) id: Money.zero};
    var expenses = Money.zero;

    for (final position in data.positions) {
      expenses += positionAmount(position, month);
      final amount = settlementAmount(position, month);
      if (amount.isZero || ids.isEmpty) continue;
      final split = computeShares(
        rule: position.split,
        amount: amount,
        personIds: ids,
        payerId: position.payerId,
        restPersonId: restId,
      );
      if (paid.containsKey(position.payerId)) {
        paid[position.payerId] = paid[position.payerId]! + amount;
      }
      for (final entry in split.entries) {
        if (shares.containsKey(entry.key)) {
          shares[entry.key] = shares[entry.key]! + entry.value;
        }
      }
    }

    var savingsFunding = Money.zero;
    for (final entry in _fundingByDebt(month).entries) {
      savingsFunding += entry.value;
      final position = data.positionById(data.debtById(entry.key)?.positionId);
      if (position == null || ids.isEmpty) continue;
      final split = computeShares(
        rule: position.split,
        amount: entry.value,
        personIds: ids,
        payerId: position.payerId,
        restPersonId: restId,
      );
      for (final e in split.entries) {
        if (funding.containsKey(e.key)) funding[e.key] = funding[e.key]! + e.value;
      }
    }

    final perPerson = {
      for (final id in ids)
        id: PersonMonth(
          personId: id,
          income: incomeOf(id, month),
          share: shares[id]!,
          paid: paid[id]!,
          funding: funding[id]!,
        ),
    };
    final income = householdIncome(month);
    return MonthSummary(
      month: month,
      income: income,
      expenses: expenses,
      savingsFunding: savingsFunding,
      status: statusFor(income + savingsFunding - expenses),
      perPerson: perPerson,
      transfers: settle({for (final e in perPerson.entries) e.key: e.value.balance}, ids),
    );
  }

  List<MonthSummary> range(YearMonth from, int count) =>
      [for (var i = 0; i < count; i++) summarize(from.addMonths(i))];

  MonthSettlement settlementFor(YearMonth month) => MonthSettlement(
        month: month,
        transfers: summarize(month).transfers,
        records: [for (final r in data.settlements) if (r.month == month) r],
      );
}
