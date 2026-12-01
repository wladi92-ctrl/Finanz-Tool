import '../../../core/money/money.dart';
import '../../../core/time/year_month.dart';
import '../../budget/domain/budget_calculator.dart';
import '../../budget/domain/models.dart';

/// Tatsächliche Ausgabe (Ist). Beträge positiv = Ausgabe.
class ActualTransaction {
  const ActualTransaction({
    required this.id,
    required this.date,
    required this.amount,
    this.categoryId,
    this.positionId,
    this.personId,
    this.note = '',
    this.importHash,
  });

  final String id;
  final DateTime date;
  final Money amount;
  final String? categoryId;
  final String? positionId;
  final String? personId;
  final String note;
  final String? importHash;

  YearMonth get month => YearMonth.fromDate(date);
}

class CategoryComparison {
  const CategoryComparison({required this.category, required this.plan, required this.actual});

  /// null = ohne Kategorie.
  final Category? category;
  final Money plan;
  final Money actual;

  /// Positiv = mehr ausgegeben als geplant.
  Money get deviation => actual - plan;
}

class PlanActualMonth {
  const PlanActualMonth({required this.month, required this.rows});
  final YearMonth month;
  final List<CategoryComparison> rows;

  Money get plan => Money.sum(rows.map((r) => r.plan));
  Money get actual => Money.sum(rows.map((r) => r.actual));
  Money get deviation => actual - plan;
}

/// Soll/Ist je Kategorie für einen Monat. Plan = Budgetpositionen der
/// Kategorie, Ist = erfasste/importierte Buchungen.
PlanActualMonth planVsActual(BudgetCalculator calc, YearMonth month) {
  final data = calc.data;
  final plan = <String?, Money>{};
  for (final p in data.positions) {
    final key = data.categoryById(p.categoryId)?.id;
    plan[key] = (plan[key] ?? Money.zero) + calc.positionAmount(p, month);
  }
  final actual = <String?, Money>{};
  for (final t in data.actuals) {
    if (t.month != month) continue;
    final key = data.categoryById(t.categoryId)?.id;
    actual[key] = (actual[key] ?? Money.zero) + t.amount;
  }
  final rows = <CategoryComparison>[];
  for (final c in data.categories) {
    final p = plan[c.id] ?? Money.zero;
    final a = actual[c.id] ?? Money.zero;
    if (p.isZero && a.isZero) continue;
    rows.add(CategoryComparison(category: c, plan: p, actual: a));
  }
  final p = plan[null] ?? Money.zero;
  final a = actual[null] ?? Money.zero;
  if (!p.isZero || !a.isZero) rows.add(CategoryComparison(category: null, plan: p, actual: a));
  return PlanActualMonth(month: month, rows: rows);
}
