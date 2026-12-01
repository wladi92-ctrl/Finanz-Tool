import '../../../core/money/money.dart';
import '../../../core/time/year_month.dart';

class SavingsPhase {
  const SavingsPhase({required this.id, required this.from, this.to, required this.rate});
  final String id;
  final YearMonth from;
  final YearMonth? to;
  final Money rate;

  bool covers(YearMonth month) {
    if (month < from) return false;
    final last = to;
    return last == null || month <= last;
  }
}

class Withdrawal {
  const Withdrawal({
    required this.id,
    required this.date,
    required this.amount,
    this.note = '',
    this.debtId,
  });

  final String id;
  final DateTime date;

  /// Bei Verknüpfung mit einer Schuld wird der Betrag aus deren Schlussrate
  /// übernommen (eine Datenquelle).
  final Money amount;
  final String note;
  final String? debtId;

  YearMonth get month => YearMonth.fromDate(date);
}

class SavingsGoal {
  const SavingsGoal({required this.id, required this.target, required this.date, this.note = ''});
  final String id;
  final Money target;
  final DateTime date;
  final String note;

  YearMonth get month => YearMonth.fromDate(date);
}

/// Spartopf. Die Sparrate ist die zugehörige Budgetposition ([positionId]):
/// Sparplan und Monatsbudget lesen dieselben Werte.
class SavingsPot {
  const SavingsPot({
    required this.id,
    required this.positionId,
    required this.name,
    required this.startBalance,
    required this.startMonth,
    this.returnBp,
    this.phases = const [],
    this.withdrawals = const [],
    this.goals = const [],
  });

  final String id;
  final String positionId;
  final String name;

  /// Kontostand zu Beginn von [startMonth].
  final Money startBalance;
  final YearMonth startMonth;

  /// Angenommene Rendite p. a. in Basispunkten – nur Schätzung.
  final int? returnBp;
  final List<SavingsPhase> phases;
  final List<Withdrawal> withdrawals;
  final List<SavingsGoal> goals;

  /// Sparrate laut Phasen. Bei Überschneidung gilt die später beginnende Phase.
  Money phaseRate(YearMonth month) {
    SavingsPhase? best;
    for (final p in phases) {
      if (!p.covers(month)) continue;
      if (best == null || p.from >= best.from) best = p;
    }
    return best?.rate ?? Money.zero;
  }
}

class PotMonth {
  const PotMonth({
    required this.month,
    required this.opening,
    required this.contribution,
    required this.withdrawals,
    required this.returns,
    required this.closing,
  });

  final YearMonth month;
  final Money opening;
  final Money contribution;
  final Money withdrawals;

  /// Geschätzte Rendite (nur bei gesetzter Annahme).
  final Money returns;
  final Money closing;
}

class PotPlan {
  const PotPlan({required this.pot, required this.months});
  final SavingsPot pot;
  final List<PotMonth> months;

  /// Saldo am Ende des Monats.
  Money balanceAt(YearMonth month) {
    if (months.isEmpty || month < months.first.month) return pot.startBalance;
    final i = months.first.month.monthsUntil(month);
    if (i >= months.length) return months.last.closing;
    return months[i].closing;
  }

  Money contributionsUntil(YearMonth month) =>
      Money.sum(months.where((m) => m.month <= month).map((m) => m.contribution));
}

/// Kumulierter Saldo: Startsaldo + Sparraten − Entnahmen (+ geschätzte Rendite).
///
/// [contribution] liefert die Sparrate je Monat aus der Budgetposition,
/// [withdrawalAmount] den Betrag einer Entnahme (verknüpfte Schlussraten).
PotPlan computePotPlan(
  SavingsPot pot, {
  required YearMonth until,
  required Money Function(YearMonth month) contribution,
  required Money Function(Withdrawal w) withdrawalAmount,
  required YearMonth Function(Withdrawal w) withdrawalMonth,
}) {
  final byMonth = <int, int>{};
  for (final w in pot.withdrawals) {
    final key = withdrawalMonth(w).index;
    byMonth[key] = (byMonth[key] ?? 0) + withdrawalAmount(w).cents;
  }
  final months = <PotMonth>[];
  var balance = pot.startBalance.cents;
  for (var m = pot.startMonth; m <= until; m = m.addMonths(1)) {
    final opening = balance;
    final returnBp = pot.returnBp;
    final returns = returnBp == null || balance <= 0 ? 0 : Money.roundDiv(balance * returnBp, 120000);
    final contrib = contribution(m).cents;
    final out = byMonth[m.index] ?? 0;
    balance = balance + returns + contrib - out;
    months.add(PotMonth(
      month: m,
      opening: Money(opening),
      contribution: Money(contrib),
      withdrawals: Money(out),
      returns: Money(returns),
      closing: Money(balance),
    ));
  }
  return PotPlan(pot: pot, months: months);
}

class GoalStatus {
  const GoalStatus({
    required this.goal,
    required this.balanceAtTarget,
    required this.shortfall,
    required this.requiredExtraMonthly,
    required this.monthsLeft,
  });

  final SavingsGoal goal;
  final Money balanceAtTarget;

  /// Fehlbetrag zum Zieldatum (0 = erreichbar).
  final Money shortfall;

  /// Zusätzliche Monatsrate ab jetzt, um das Ziel zu erreichen.
  final Money requiredExtraMonthly;
  final int monthsLeft;

  bool get reachable => shortfall.isZero;
}

GoalStatus evaluateGoal(SavingsGoal goal, PotPlan plan, YearMonth current) {
  final target = goal.month;
  final balance = plan.balanceAt(target);
  final gap = goal.target - balance;
  final shortfall = gap.isPositive ? gap : Money.zero;
  final monthsLeft = current.monthsUntil(target) + 1;
  final Money extra;
  if (shortfall.isZero) {
    extra = Money.zero;
  } else if (monthsLeft <= 0) {
    extra = shortfall;
  } else {
    extra = Money((shortfall.cents + monthsLeft - 1) ~/ monthsLeft);
  }
  return GoalStatus(
    goal: goal,
    balanceAtTarget: balance,
    shortfall: shortfall,
    requiredExtraMonthly: extra,
    monthsLeft: monthsLeft < 0 ? 0 : monthsLeft,
  );
}
