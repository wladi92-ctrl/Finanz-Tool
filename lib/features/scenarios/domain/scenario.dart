import '../../../core/domain/amount_change.dart';
import '../../../core/money/money.dart';
import '../../../core/time/year_month.dart';
import '../../budget/domain/budget_calculator.dart';
import '../../budget/domain/models.dart';
import '../../income/domain/income.dart';

/// Eine Abweichung vom Basisplan. Szenarien speichern nur diese
/// Abweichungen – Änderungen am Basisplan wirken daher in allen Szenarien.
sealed class ScenarioAdjustment {
  const ScenarioAdjustment(this.id);
  final String id;
}

/// Einkommen im Zeitraum ersetzt (z. B. Elternzeit).
class IncomeAdjustment extends ScenarioAdjustment {
  const IncomeAdjustment({required String id, required this.streamId, required this.from, this.to, required this.amount})
      : super(id);
  final String streamId;
  final YearMonth from;
  final YearMonth? to;
  final Money amount;
}

/// Betrag einer Position im Zeitraum ersetzt (z. B. höhere Sparrate, Kosten entfallen).
class PositionAdjustment extends ScenarioAdjustment {
  const PositionAdjustment(
      {required String id, required this.positionId, required this.from, this.to, required this.amount})
      : super(id);
  final String positionId;
  final YearMonth from;
  final YearMonth? to;
  final Money amount;
}

/// Sonderzahlungen (optional nur einer Person) fließen komplett in einen Spartopf.
class SpecialToSavingsAdjustment extends ScenarioAdjustment {
  const SpecialToSavingsAdjustment({required String id, required this.potId, this.personId}) : super(id);
  final String potId;
  final String? personId;
}

class Scenario {
  const Scenario({required this.id, required this.name, this.adjustments = const []});
  final String id;
  final String name;
  final List<ScenarioAdjustment> adjustments;
}

class AppliedScenario {
  const AppliedScenario({required this.data, required this.orphaned});

  /// Planungsdaten mit Abweichungen.
  final BudgetData data;

  /// Abweichungen, deren Bezug im Basisplan nicht mehr existiert – werden ignoriert.
  final List<ScenarioAdjustment> orphaned;
}

/// Legt ein Szenario als Overlay über den Basisplan.
AppliedScenario applyScenario(BudgetData base, Scenario scenario, {required YearMonth horizonEnd}) {
  final orphaned = <ScenarioAdjustment>[];
  final positionOverrides = <String, Map<YearMonth, Money>>{};
  final incomeAdjust = <String, List<IncomeAdjustment>>{};
  final specials = <SpecialToSavingsAdjustment>[];

  for (final adjustment in scenario.adjustments) {
    switch (adjustment) {
      case final PositionAdjustment adj:
        if (base.positionById(adj.positionId) == null) {
          orphaned.add(adj);
        } else {
          final map = positionOverrides.putIfAbsent(adj.positionId, () => {});
          final last = adj.to ?? horizonEnd;
          for (var m = adj.from; m <= last; m = m.addMonths(1)) {
            map[m] = adj.amount;
          }
        }
      case final IncomeAdjustment adj:
        if (!base.incomes.any((i) => i.id == adj.streamId)) {
          orphaned.add(adj);
        } else {
          incomeAdjust.putIfAbsent(adj.streamId, () => []).add(adj);
        }
      case final SpecialToSavingsAdjustment adj:
        if (!base.pots.any((p) => p.id == adj.potId)) {
          orphaned.add(adj);
        } else {
          specials.add(adj);
        }
    }
  }

  Position withOverrides(Position p, Map<YearMonth, Money> extra) => Position(
        id: p.id,
        name: p.name,
        categoryId: p.categoryId,
        payerId: p.payerId,
        schedule: p.schedule,
        baseAmount: p.baseAmount,
        split: p.split,
        source: p.source,
        amountChanges: p.amountChanges,
        overrides: {...p.overrides, ...extra},
        smoothSplit: p.smoothSplit,
        sortOrder: p.sortOrder,
      );

  final incomes = [
    for (final stream in base.incomes)
      if (incomeAdjust[stream.id] case final adjustments?)
        _adjustIncome(stream, adjustments)
      else
        stream,
  ];

  var data = _copy(
    base,
    positions: [
      for (final p in base.positions)
        if (positionOverrides[p.id] case final extra?) withOverrides(p, extra) else p,
    ],
    incomes: incomes,
  );

  if (specials.isNotEmpty) {
    final calc = BudgetCalculator(data);
    final extra = <String, Map<YearMonth, Money>>{};
    for (final adj in specials) {
      final pot = data.pots.firstWhere((p) => p.id == adj.potId);
      final map = extra.putIfAbsent(pot.positionId, () => {});
      for (final special in data.specialPayments) {
        if (adj.personId != null && special.personId != adj.personId) continue;
        final current = map[special.month] ?? calc.savingsRate(pot, special.month);
        map[special.month] = current + special.amount;
      }
    }
    data = _copy(
      data,
      positions: [
        for (final p in data.positions)
          if (extra[p.id] case final e?) withOverrides(p, e) else p,
      ],
    );
  }
  return AppliedScenario(data: data, orphaned: orphaned);
}

IncomeStream _adjustIncome(IncomeStream stream, List<IncomeAdjustment> adjustments) {
  var changes = List<AmountChange>.of(stream.changes);
  for (final adj in adjustments) {
    final to = adj.to;
    final restore = to == null ? null : resolveAmount(stream.amount, changes, to.addMonths(1));
    changes = [
      for (final c in changes)
        if (c.from < adj.from || (to != null && c.from > to)) c,
      AmountChange(id: '${adj.id}-from', from: adj.from, amount: adj.amount),
      if (to != null && restore != null) AmountChange(id: '${adj.id}-to', from: to.addMonths(1), amount: restore),
    ];
  }
  return IncomeStream(
    id: stream.id,
    personId: stream.personId,
    name: stream.name,
    amount: stream.amount,
    from: stream.from,
    to: stream.to,
    changes: changes,
  );
}

BudgetData _copy(BudgetData d, {List<Position>? positions, List<IncomeStream>? incomes}) => BudgetData(
      persons: d.persons,
      categories: d.categories,
      positions: positions ?? d.positions,
      incomes: incomes ?? d.incomes,
      specialPayments: d.specialPayments,
      notes: d.notes,
      debts: d.debts,
      pots: d.pots,
      settlements: d.settlements,
      gifts: d.gifts,
      actuals: d.actuals,
      scenarios: d.scenarios,
      settings: d.settings,
      hasDemoData: d.hasDemoData,
    );

/// Kennzahlen eines Plans (Basis oder Szenario) über den Horizont.
class ScenarioResult {
  const ScenarioResult({
    required this.name,
    required this.months,
    required this.free,
    required this.savings,
    required this.debtFreeMonth,
    required this.allDebtsPayable,
    required this.orphaned,
  });

  final String name;
  final List<YearMonth> months;

  /// Freie Verfügung je Monat.
  final List<Money> free;

  /// Summe aller Spartöpfe je Monat.
  final List<Money> savings;
  final YearMonth? debtFreeMonth;
  final bool allDebtsPayable;
  final int orphaned;

  Money get freeTotal => Money.sum(free);
  Money get freeAvg12 {
    final n = free.length < 12 ? free.length : 12;
    if (n == 0) return Money.zero;
    return Money(Money.roundDiv(Money.sum(free.take(n)).cents, n));
  }

  int get negativeMonths => free.where((f) => f.isNegative).length;
  Money get savingsEnd => savings.isEmpty ? Money.zero : savings.last;

  Money savingsAfterYears(int years) {
    final i = years * 12 - 1;
    if (savings.isEmpty) return Money.zero;
    return savings[i < savings.length ? i : savings.length - 1];
  }
}

ScenarioResult evaluatePlan(String name, BudgetData data, YearMonth from, int months, {int orphaned = 0}) {
  final calc = BudgetCalculator(data);
  final until = from.addMonths(months - 1);
  final list = [for (var i = 0; i < months; i++) from.addMonths(i)];
  final plans = [for (final p in data.pots) calc.potPlan(p, until: until)];
  YearMonth? debtFree;
  var payable = true;
  for (final d in data.debts) {
    final end = calc.debtPlan(d).endMonth;
    if (end == null) {
      payable = false;
    } else if (debtFree == null || end > debtFree) {
      debtFree = end;
    }
  }
  return ScenarioResult(
    name: name,
    months: list,
    free: [for (final m in list) calc.summarize(m).free],
    savings: [for (final m in list) Money.sum(plans.map((p) => p.balanceAt(m)))],
    debtFreeMonth: debtFree,
    allDebtsPayable: payable,
    orphaned: orphaned,
  );
}
