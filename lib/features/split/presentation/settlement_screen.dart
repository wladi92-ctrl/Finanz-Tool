import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/time/year_month.dart';
import '../../../data/providers.dart';
import '../../../shared/widgets/common.dart';
import '../../budget/domain/budget_calculator.dart';
import '../../budget/domain/models.dart';
import '../domain/settlement_record.dart';

/// Wer schuldet wem wie viel – pro Monat, mit „ausgeglichen“-Historie.
class SettlementScreen extends ConsumerWidget {
  const SettlementScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final today = YearMonth.fromDate(ref.watch(todayProvider));
    return Scaffold(
      appBar: AppBar(title: const Text('Ausgleich')),
      body: AsyncDataView(
        value: ref.watch(budgetDataProvider),
        builder: (data) {
          if (data.persons.length < 2) {
            return const Center(child: Text('Ausgleich gibt es erst ab zwei Personen.'));
          }
          final calc = BudgetCalculator(data);
          final months = [for (var i = 2; i >= -12; i--) today.addMonths(i)];
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              for (final m in months) _MonthTile(data: data, settlement: calc.settlementFor(m), isCurrent: m == today),
            ],
          );
        },
      ),
    );
  }
}

class _MonthTile extends ConsumerWidget {
  const _MonthTile({required this.data, required this.settlement, required this.isCurrent});
  final BudgetData data;
  final MonthSettlement settlement;
  final bool isCurrent;

  String _name(String id) => data.personById(id)?.name ?? '?';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final s = settlement;
    final repo = ref.read(budgetRepositoryProvider);
    final (label, color) = switch (s.state) {
      SettlementState.none => ('nichts offen', scheme.surfaceContainerHighest),
      SettlementState.open => ('offen', scheme.tertiaryContainer),
      SettlementState.settled => ('ausgeglichen', scheme.primaryContainer),
      SettlementState.changed => ('geändert seit Ausgleich', scheme.errorContainer),
    };
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text(s.month.longLabel,
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(
                          fontWeight: isCurrent ? FontWeight.w700 : null,
                        )),
                const SizedBox(width: 8),
                Chip(label: Text(label), backgroundColor: color, visualDensity: VisualDensity.compact),
                const Spacer(),
                if (s.state == SettlementState.open || s.state == SettlementState.changed)
                  TextButton(
                    onPressed: () => repo.markSettled(s.month, [
                      for (final t in s.transfers) (from: t.fromPersonId, to: t.toPersonId, amount: t.amount),
                    ]),
                    child: const Text('Als ausgeglichen markieren'),
                  ),
                if (s.state == SettlementState.settled || s.state == SettlementState.changed)
                  TextButton(
                    onPressed: () => repo.clearSettlement(s.month),
                    child: const Text('Markierung entfernen'),
                  ),
              ],
            ),
            for (final t in s.transfers)
              Text('${_name(t.fromPersonId)} → ${_name(t.toPersonId)}: ${t.amount.format()}'),
            for (final r in s.records)
              Text(
                'Markiert am ${formatDate(r.settledAt)}: ${_name(r.fromPersonId)} → ${_name(r.toPersonId)} ${r.amount.format()}',
                style: Theme.of(context).textTheme.bodySmall,
              ),
          ],
        ),
      ),
    );
  }
}
