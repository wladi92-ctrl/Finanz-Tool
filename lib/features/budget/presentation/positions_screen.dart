import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/providers.dart';
import '../../../shared/widgets/common.dart';
import '../domain/models.dart';
import '../domain/schedule.dart';
import 'position_editor.dart';

class PositionsScreen extends ConsumerWidget {
  const PositionsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(budgetDataProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Positionen')),
      floatingActionButton: switch (async) {
        AsyncData(:final value) => FloatingActionButton.extended(
            onPressed: () => openPositionEditor(context, value, null),
            icon: const Icon(Icons.add),
            label: const Text('Position'),
          ),
        _ => null,
      },
      body: AsyncDataView(
        value: async,
        builder: (data) {
          if (data.positions.isEmpty) {
            return const Center(child: Text('Noch keine Positionen.'));
          }
          final sections = <Widget>[];
          final categories = [...data.categories, null];
          for (final category in categories) {
            final positions = data.positions
                .where((p) => category == null
                    ? data.categoryById(p.categoryId) == null
                    : p.categoryId == category.id)
                .toList()
              ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
            if (positions.isEmpty) continue;
            sections.add(Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
              child: Text(category?.name ?? 'Ohne Kategorie',
                  style: Theme.of(context).textTheme.titleSmall),
            ));
            for (final p in positions) {
              sections.add(ListTile(
                title: Text(p.name),
                subtitle: Text(_subtitle(data, p)),
                trailing: Text(p.baseAmount.format()),
                onTap: () => openPositionEditor(context, data, p),
              ));
            }
          }
          return ListView(padding: const EdgeInsets.only(bottom: 88), children: sections);
        },
      ),
    );
  }

  static String _subtitle(BudgetData data, Position p) {
    final s = p.schedule;
    final interval = switch (s.type) {
      IntervalType.custom => 'Monate ${(s.customMonths.toList()..sort()).join(', ')}',
      IntervalType.once => 'einmalig ${s.start.shortLabel}',
      IntervalType.monthly => 'monatlich ab ${s.start.shortLabel}',
      _ => '${s.type.label} ab ${s.start.shortLabel}',
    };
    final payer = data.personById(p.payerId)?.name ?? '?';
    final end = s.end == null ? '' : ' bis ${s.end!.shortLabel}';
    return '$interval$end · zahlt $payer · ${p.split.type.label}';
  }
}
