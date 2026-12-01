import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/money/money.dart';
import '../../../core/time/year_month.dart';
import '../../../data/providers.dart';
import '../../../shared/widgets/charts.dart';
import '../../../shared/widgets/common.dart';
import '../../budget/domain/budget_calculator.dart';
import '../../budget/domain/models.dart';
import '../domain/actuals.dart';
import 'bank_import_screen.dart';

class ActualsScreen extends ConsumerStatefulWidget {
  const ActualsScreen({super.key});

  @override
  ConsumerState<ActualsScreen> createState() => _ActualsScreenState();
}

class _ActualsScreenState extends ConsumerState<ActualsScreen> {
  int _offset = 0;

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(budgetDataProvider);
    final month = YearMonth.fromDate(ref.watch(todayProvider)).addMonths(_offset);
    return Scaffold(
      appBar: AppBar(
        title: Text('Soll/Ist ${month.shortLabel}'),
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
          IconButton(
            tooltip: 'Kontoumsätze importieren (CSV)',
            icon: const Icon(Icons.upload_file),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => const BankImportScreen()),
            ),
          ),
        ],
      ),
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
          final comparison = planVsActual(BudgetCalculator(data), month);
          final transactions = data.actuals.where((t) => t.month == month).toList();
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
            children: [
              Wrap(
                spacing: 32,
                runSpacing: 12,
                children: [
                  KeyFigure(label: 'Plan', value: comparison.plan),
                  KeyFigure(label: 'Ist', value: comparison.actual),
                  KeyFigure(
                    label: 'Abweichung',
                    value: comparison.deviation,
                    color: comparison.deviation.isPositive ? Theme.of(context).colorScheme.error : null,
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                'Plan = alle Budgetpositionen der Kategorie im Monat. Fixkosten, die nicht als Ist erfasst '
                'werden, erscheinen daher als „unter Plan“.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 16),
              Text('Je Kategorie (grau = Plan)', style: Theme.of(context).textTheme.titleSmall),
              const SizedBox(height: 8),
              HorizontalBars(items: [
                for (final r in comparison.rows)
                  (label: r.category?.name ?? 'Ohne Kategorie', value: r.actual, compare: r.plan),
              ]),
              const SizedBox(height: 8),
              for (final r in comparison.rows)
                if (!r.deviation.isZero)
                  Text(
                    '${r.category?.name ?? 'Ohne Kategorie'}: Ist ${r.actual.format()} / Plan ${r.plan.format()} '
                    '(${r.deviation.isPositive ? '+' : ''}${r.deviation.format()})',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
              const SizedBox(height: 16),
              Text('Buchungen (${transactions.length})', style: Theme.of(context).textTheme.titleSmall),
              if (transactions.isEmpty) const Text('Keine Buchungen in diesem Monat.'),
              for (final t in transactions) _TransactionTile(data: data, transaction: t),
            ],
          );
        },
      ),
    );
  }
}

class _TransactionTile extends ConsumerWidget {
  const _TransactionTile({required this.data, required this.transaction});
  final BudgetData data;
  final ActualTransaction transaction;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = transaction;
    final repo = ref.read(budgetRepositoryProvider);
    return ListTile(
      contentPadding: EdgeInsets.zero,
      title: Text(t.note.isEmpty ? (data.categoryById(t.categoryId)?.name ?? 'Ausgabe') : t.note,
          maxLines: 2, overflow: TextOverflow.ellipsis),
      subtitle: Row(
        children: [
          Text(formatDate(t.date)),
          const SizedBox(width: 12),
          Flexible(
            child: DropdownButton<String?>(
              value: data.categoryById(t.categoryId)?.id,
              isDense: true,
              isExpanded: true,
              hint: const Text('Kategorie wählen'),
              items: [
                const DropdownMenuItem<String?>(value: null, child: Text('Ohne Kategorie')),
                for (final c in data.categories) DropdownMenuItem<String?>(value: c.id, child: Text(c.name)),
              ],
              onChanged: (v) => repo.setActualCategory(t.id, v),
            ),
          ),
        ],
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(t.amount.format()),
          IconButton(
            tooltip: 'Löschen',
            icon: const Icon(Icons.delete_outline),
            onPressed: () => repo.deleteActual(t.id),
          ),
        ],
      ),
    );
  }
}

/// Schnelleingabe: Betrag tippen, Kategorie antippen – fertig.
/// (FAB = 1. Tipp, Kategorie = 2. Tipp.)
Future<void> showQuickEntry(BuildContext context, BudgetData data) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => _QuickEntrySheet(data: data),
  );
}

class _QuickEntrySheet extends ConsumerStatefulWidget {
  const _QuickEntrySheet({required this.data});
  final BudgetData data;

  @override
  ConsumerState<_QuickEntrySheet> createState() => _QuickEntrySheetState();
}

class _QuickEntrySheetState extends ConsumerState<_QuickEntrySheet> {
  final _amount = TextEditingController();
  final _note = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _amount.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _save(String? categoryId) async {
    final amount = Money.tryParse(_amount.text);
    if (amount == null || amount.isZero || amount.isNegative) {
      setState(() => _error = 'Bitte Betrag eingeben');
      return;
    }
    final messenger = ScaffoldMessenger.of(context);
    final repo = ref.read(budgetRepositoryProvider);
    final id = await repo.saveActual(
      date: ref.read(todayProvider),
      amount: amount,
      categoryId: categoryId,
      personId: widget.data.selfPersonId,
      note: _note.text,
    );
    if (!mounted) return;
    Navigator.of(context).pop();
    messenger.showSnackBar(SnackBar(
      content: Text('${amount.format()} erfasst'),
      action: SnackBarAction(label: 'Rückgängig', onPressed: () => repo.deleteActual(id)),
    ));
  }

  /// Kategorien mit den meisten bisherigen Buchungen zuerst.
  List<Category> _orderedCategories() {
    final counts = <String, int>{};
    for (final t in widget.data.actuals) {
      final id = t.categoryId;
      if (id != null) counts[id] = (counts[id] ?? 0) + 1;
    }
    return [...widget.data.categories]
      ..sort((a, b) {
        final c = (counts[b.id] ?? 0).compareTo(counts[a.id] ?? 0);
        return c != 0 ? c : a.sortOrder.compareTo(b.sortOrder);
      });
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(16, 0, 16, 16 + MediaQuery.viewInsetsOf(context).bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            controller: _amount,
            autofocus: true,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            style: Theme.of(context).textTheme.headlineSmall,
            decoration: InputDecoration(labelText: 'Betrag', suffixText: '€', errorText: _error),
          ),
          TextField(
            controller: _note,
            decoration: const InputDecoration(labelText: 'Notiz (optional)'),
          ),
          const SizedBox(height: 12),
          Text('Kategorie antippen zum Speichern', style: Theme.of(context).textTheme.labelMedium),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final c in _orderedCategories())
                ActionChip(label: Text(c.name), onPressed: () => _save(c.id)),
              ActionChip(label: const Text('Ohne Kategorie'), onPressed: () => _save(null)),
            ],
          ),
        ],
      ),
    );
  }
}
