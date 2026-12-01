import '../../../core/money/money.dart';
import '../../../core/time/year_month.dart';
import 'budget_calculator.dart';
import 'models.dart';

class MatrixCell {
  const MatrixCell({
    required this.month,
    required this.amount,
    required this.ruleAmount,
    required this.isOverride,
    required this.isDue,
    required this.noteCount,
  });

  final YearMonth month;
  final Money amount;

  /// Betrag laut Grundregel (ohne Override).
  final Money ruleAmount;
  final bool isOverride;
  final bool isDue;
  final int noteCount;
}

class MatrixRow {
  const MatrixRow({required this.position, required this.cells});
  final Position position;
  final List<MatrixCell> cells;
}

class MatrixGroup {
  const MatrixGroup({required this.category, required this.rows, required this.totals});

  /// null = ohne Kategorie.
  final Category? category;
  final List<MatrixRow> rows;
  final List<Money> totals;
}

class BudgetMatrix {
  const BudgetMatrix({
    required this.months,
    required this.groups,
    required this.summaries,
  });

  final List<YearMonth> months;
  final List<MatrixGroup> groups;
  final List<MonthSummary> summaries;
}

/// Positionen × Monate. Liest exakt dieselben Daten wie alle anderen Ansichten.
BudgetMatrix buildMatrix(BudgetCalculator calc, YearMonth from, int count) {
  final data = calc.data;
  final months = [for (var i = 0; i < count; i++) from.addMonths(i)];

  final noteCounts = <String, int>{};
  for (final note in data.notes) {
    final positionId = note.positionId;
    if (positionId == null) continue;
    final key = '$positionId|${note.month.index}';
    noteCounts[key] = (noteCounts[key] ?? 0) + 1;
  }

  MatrixRow rowFor(Position p) => MatrixRow(
        position: p,
        cells: [
          for (final m in months)
            MatrixCell(
              month: m,
              amount: calc.positionAmount(p, m),
              ruleAmount: calc.ruleAmount(p, m),
              isOverride: calc.isOverridden(p, m),
              isDue: p.schedule.isDue(m),
              noteCount: noteCounts['${p.id}|${m.index}'] ?? 0,
            ),
        ],
      );

  MatrixGroup groupFor(Category? category, List<Position> positions) {
    final rows = [for (final p in positions) rowFor(p)];
    final totals = [
      for (var i = 0; i < months.length; i++) Money.sum(rows.map((r) => r.cells[i].amount)),
    ];
    return MatrixGroup(category: category, rows: rows, totals: totals);
  }

  int byOrder(Position a, Position b) {
    final c = a.sortOrder.compareTo(b.sortOrder);
    return c != 0 ? c : a.name.toLowerCase().compareTo(b.name.toLowerCase());
  }

  final groups = <MatrixGroup>[];
  final categories = List.of(data.categories)
    ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
  for (final category in categories) {
    final positions = data.positions.where((p) => p.categoryId == category.id).toList()
      ..sort(byOrder);
    if (positions.isNotEmpty) groups.add(groupFor(category, positions));
  }
  final known = {for (final c in data.categories) c.id};
  final orphans = data.positions
      .where((p) => p.categoryId == null || !known.contains(p.categoryId))
      .toList()
    ..sort(byOrder);
  if (orphans.isNotEmpty) groups.add(groupFor(null, orphans));

  return BudgetMatrix(
    months: months,
    groups: groups,
    summaries: [for (final m in months) calc.summarize(m)],
  );
}
