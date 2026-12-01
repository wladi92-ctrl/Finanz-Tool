import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/providers.dart';
import '../../../shared/widgets/common.dart';
import '../../actuals/presentation/actuals_screen.dart';
import '../../budget/domain/budget_calculator.dart';
import '../../../core/money/money.dart';
import '../../../core/time/year_month.dart';
import '../../budget/domain/models.dart';
import '../../savings/domain/savings.dart';
import '../domain/dashboard.dart';

class DashboardScreen extends ConsumerWidget {
  const DashboardScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final today = ref.watch(todayProvider);
    final async = ref.watch(budgetDataProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Übersicht')),
      floatingActionButton: switch (async) {
        AsyncData(:final value) => FloatingActionButton.extended(
            onPressed: () => showQuickEntry(context, value),
            icon: const Icon(Icons.add),
            label: const Text('Ausgabe'),
          ),
        _ => null,
      },
      body: AsyncDataView(
        value: async,
        builder: (data) {
          final calc = BudgetCalculator(data);
          final dash = buildDashboard(calc, today);
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
            children: [
              _CurrentMonthCard(data: data, dash: dash),
              const SizedBox(height: 12),
              _BalanceCard(data: data, summary: dash.current),
              const SizedBox(height: 12),
              _ForecastCard(summaries: dash.next12),
              const SizedBox(height: 12),
              _UpcomingCard(items: dash.upcoming),
              const SizedBox(height: 12),
              _DebtsSavingsCard(data: data, calc: calc, today: YearMonth.fromDate(today)),
            ],
          );
        },
      ),
    );
  }
}

class _CurrentMonthCard extends StatelessWidget {
  const _CurrentMonthCard({required this.data, required this.dash});
  final BudgetData data;
  final DashboardData dash;

  @override
  Widget build(BuildContext context) {
    final c = dash.current;
    final self = dash.self;
    final selfName = data.personById(dash.selfPersonId)?.name;
    return Card(
      color: statusBackground(context, c.status),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(c.month.longLabel, style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 12),
            Text('Haushalt', style: Theme.of(context).textTheme.labelLarge),
            const SizedBox(height: 8),
            Wrap(
              spacing: 32,
              runSpacing: 12,
              children: [
                KeyFigure(label: 'Einkommen', value: c.income),
                KeyFigure(label: 'Ausgaben', value: c.expenses),
                KeyFigure(label: 'Frei verfügbar', value: c.free),
              ],
            ),
            if (self != null) ...[
              const Divider(height: 32),
              Text('Ich${selfName == null ? '' : ' ($selfName)'}',
                  style: Theme.of(context).textTheme.labelLarge),
              const SizedBox(height: 8),
              Wrap(
                spacing: 32,
                runSpacing: 12,
                children: [
                  KeyFigure(label: 'Einkommen', value: self.income),
                  KeyFigure(label: 'Mein Anteil', value: self.share),
                  KeyFigure(label: 'Frei verfügbar', value: self.free),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _BalanceCard extends StatelessWidget {
  const _BalanceCard({required this.data, required this.summary});
  final BudgetData data;
  final MonthSummary summary;

  @override
  Widget build(BuildContext context) {
    if (data.persons.length < 2) return const SizedBox.shrink();
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Ausgleich ${summary.month.longLabel}', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            if (summary.transfers.isEmpty) const Text('Ausgeglichen – niemand schuldet etwas.'),
            for (final t in summary.transfers)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Text(
                  '${data.personById(t.fromPersonId)?.name ?? '?'} → '
                  '${data.personById(t.toPersonId)?.name ?? '?'}: ${t.amount.format()}',
                  style: Theme.of(context).textTheme.bodyLarge,
                ),
              ),
            // Markieren und Historie: Bereich „Ausgleich“.
          ],
        ),
      ),
    );
  }
}

class _ForecastCard extends StatelessWidget {
  const _ForecastCard({required this.summaries});
  final List<MonthSummary> summaries;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Freie Verfügung – nächste 12 Monate', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final s in summaries)
                  Container(
                    width: 110,
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: statusBackground(context, s.status) ??
                          Theme.of(context).colorScheme.surfaceContainerHighest,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(s.month.shortLabel, style: Theme.of(context).textTheme.labelSmall),
                        Text(
                          s.free.format(),
                          style: TextStyle(
                            fontWeight: FontWeight.w600,
                            color: statusForeground(context, s.status),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _UpcomingCard extends StatelessWidget {
  const _UpcomingCard({required this.items});
  final List<UpcomingItem> items;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
              child: Text('Nächste 30 Tage', style: Theme.of(context).textTheme.titleMedium),
            ),
            if (items.isEmpty)
              const ListTile(title: Text('Keine Sonderzahlungen, Fälligkeiten oder Erinnerungen.')),
            for (final item in items)
              ListTile(
                dense: true,
                leading: Icon(switch (item.kind) {
                  UpcomingKind.specialPayment => Icons.card_giftcard,
                  UpcomingKind.reminder => Icons.notifications_outlined,
                  UpcomingKind.dueExpense => Icons.event,
                }),
                title: Text(item.title),
                subtitle: Text(formatDate(item.date)),
                trailing: item.amount == null ? null : Text(item.amount!.format()),
              ),
          ],
        ),
      ),
    );
  }
}

class _DebtsSavingsCard extends StatelessWidget {
  const _DebtsSavingsCard({required this.data, required this.calc, required this.today});
  final BudgetData data;
  final BudgetCalculator calc;
  final YearMonth today;

  @override
  Widget build(BuildContext context) {
    if (data.debts.isEmpty && data.pots.isEmpty) return const SizedBox.shrink();
    final rest = Money.sum(data.debts.map((d) => calc.debtPlan(d).balanceAfter(today)));
    final principal = Money.sum(data.debts.map((d) => d.principal));
    final saved = Money.sum(data.pots.map((p) => calc.potPlan(p).balanceAt(today)));
    final goals = [
      for (final pot in data.pots)
        for (final g in pot.goals) (pot: pot, status: evaluateGoal(g, calc.potPlan(pot), today)),
    ];
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Schulden und Sparen', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            Wrap(
              spacing: 32,
              runSpacing: 12,
              children: [
                if (data.debts.isNotEmpty) KeyFigure(label: 'Restschulden', value: rest),
                if (data.pots.isNotEmpty) KeyFigure(label: 'Erspartes', value: saved),
              ],
            ),
            if (data.debts.isNotEmpty) ...[
              const SizedBox(height: 12),
              ProgressLine(
                value: ratio(principal - rest, principal),
                label: 'Getilgt ${(principal - rest).format()} von ${principal.format()}',
              ),
            ],
            for (final g in goals) ...[
              const SizedBox(height: 12),
              ProgressLine(
                value: ratio(g.status.balanceAtTarget, g.status.goal.target),
                label: '${g.pot.name}: ${g.status.reachable ? 'Ziel erreichbar' : 'fehlen ${g.status.shortfall.format()}'} '
                    '(${g.status.goal.target.format()} bis ${g.status.goal.month.shortLabel})',
              ),
            ],
          ],
        ),
      ),
    );
  }
}
