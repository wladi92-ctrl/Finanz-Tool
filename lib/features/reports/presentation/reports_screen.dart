import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/money/money.dart';
import '../../../core/time/year_month.dart';
import '../../../data/providers.dart';
import '../../../shared/widgets/charts.dart';
import '../../../shared/widgets/common.dart';
import '../../budget/domain/budget_calculator.dart';
import '../../budget/domain/models.dart';

/// Diagramme: Ausgaben nach Kategorie, freie Verfügung 12 Monate,
/// Sparsaldo über Zeit, Tilgungsverlauf.
class ReportsScreen extends ConsumerStatefulWidget {
  const ReportsScreen({super.key});

  @override
  ConsumerState<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends ConsumerState<ReportsScreen> {
  int _offset = 0;

  @override
  Widget build(BuildContext context) {
    final today = YearMonth.fromDate(ref.watch(todayProvider));
    final month = today.addMonths(_offset);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Auswertungen'),
        actions: [
          IconButton(
            tooltip: 'Vormonat',
            icon: const Icon(Icons.chevron_left),
            onPressed: () => setState(() => _offset--),
          ),
          IconButton(
            tooltip: 'Aktueller Monat',
            icon: const Icon(Icons.today),
            onPressed: () => setState(() => _offset = 0),
          ),
          IconButton(
            tooltip: 'Folgemonat',
            icon: const Icon(Icons.chevron_right),
            onPressed: () => setState(() => _offset++),
          ),
        ],
      ),
      body: AsyncDataView(
        value: ref.watch(budgetDataProvider),
        builder: (data) {
          final calc = BudgetCalculator(data);
          final horizonEnd = today.addMonths(data.settings.horizonYears * 12 - 1);
          final summaries = calc.range(month, 12);
          final theme = Theme.of(context);

          final byCategory = <String?, Money>{};
          for (final p in data.positions) {
            final key = data.categoryById(p.categoryId)?.id;
            byCategory[key] = (byCategory[key] ?? Money.zero) + calc.positionAmount(p, month);
          }
          final categoryItems = [
            for (final e in byCategory.entries)
              if (!e.value.isZero)
                (label: data.categoryById(e.key)?.name ?? 'Ohne Kategorie', value: e.value, compare: null),
          ]..sort((a, b) => b.value.compareTo(a.value));

          final savingsMonths = [for (var m = today; m <= horizonEnd; m = m.addMonths(1)) m];
          final potPlans = [for (final p in data.pots) (pot: p, plan: calc.potPlan(p, until: horizonEnd))];
          final debtPlans = [for (final d in data.debts) calc.debtPlan(d)];
          YearMonth? debtStart;
          YearMonth? debtEnd;
          for (final plan in debtPlans) {
            if (plan.months.isEmpty) continue;
            final s = plan.months.first.month;
            final e = plan.months.last.month;
            if (debtStart == null || s < debtStart) debtStart = s;
            if (debtEnd == null || e > debtEnd) debtEnd = e;
          }

          Widget section(String title, Widget child) => Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(title, style: theme.textTheme.titleMedium),
                      const SizedBox(height: 12),
                      child,
                    ],
                  ),
                ),
              );

          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              section(
                'Ausgaben nach Kategorie · ${month.longLabel} (Plan)',
                HorizontalBars(items: categoryItems),
              ),
              section(
                'Freie Verfügung ab ${month.shortLabel}',
                SignedBarChart(
                  values: [for (final s in summaries) s.free.cents],
                  labels: [for (final s in summaries) YearMonth.shortNames[s.month.month - 1]],
                ),
              ),
              if (potPlans.isNotEmpty)
                section(
                  'Sparsaldo bis ${horizonEnd.shortLabel}',
                  LineChartView(
                    series: [
                      ChartSeries(
                        label: 'Gesamt',
                        values: [
                          for (final m in savingsMonths) Money.sum(potPlans.map((p) => p.plan.balanceAt(m))).cents,
                        ],
                        color: seriesColors[0],
                      ),
                      if (potPlans.length > 1)
                        for (var i = 0; i < potPlans.length; i++)
                          ChartSeries(
                            label: potPlans[i].pot.name,
                            values: [for (final m in savingsMonths) potPlans[i].plan.balanceAt(m).cents],
                            color: seriesColors[(i + 1) % seriesColors.length],
                          ),
                    ],
                    startLabel: today.shortLabel,
                    endLabel: horizonEnd.shortLabel,
                  ),
                ),
              if (debtStart != null && debtEnd != null)
                section(
                  'Tilgungsverlauf (Restschuld)',
                  LineChartView(
                    markerIndex: debtStart.monthsUntil(today),
                    series: [
                      ChartSeries(
                        label: 'Gesamt',
                        values: [
                          for (var m = debtStart; m <= debtEnd; m = m.addMonths(1))
                            Money.sum(debtPlans.map((p) => p.balanceAfter(m))).cents,
                        ],
                        color: seriesColors[1],
                      ),
                      if (debtPlans.length > 1)
                        for (var i = 0; i < debtPlans.length; i++)
                          ChartSeries(
                            label: data.positionById(debtPlans[i].debt.positionId)?.name ?? 'Schuld',
                            values: [
                              for (var m = debtStart; m <= debtEnd; m = m.addMonths(1))
                                debtPlans[i].balanceAfter(m).cents,
                            ],
                            color: seriesColors[(i + 2) % seriesColors.length],
                          ),
                    ],
                    startLabel: debtStart.shortLabel,
                    endLabel: debtEnd.shortLabel,
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}
