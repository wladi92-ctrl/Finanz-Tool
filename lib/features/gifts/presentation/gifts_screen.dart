import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/money/money.dart';
import '../../../core/time/year_month.dart';
import '../../../data/providers.dart';
import '../../../shared/widgets/common.dart';
import '../../budget/domain/budget_calculator.dart';
import '../../budget/domain/models.dart';
import '../domain/gifts.dart';

class GiftsScreen extends ConsumerWidget {
  const GiftsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(budgetDataProvider);
    final today = YearMonth.fromDate(ref.watch(todayProvider));
    return Scaffold(
      appBar: AppBar(title: const Text('Geschenke')),
      floatingActionButton: switch (async) {
        AsyncData(:final value) when value.giftsPosition != null => FloatingActionButton.extended(
            onPressed: () => showGiftDialog(context, value, null),
            icon: const Icon(Icons.add),
            label: const Text('Anlass'),
          ),
        _ => null,
      },
      body: AsyncDataView(
        value: async,
        builder: (data) {
          final position = data.giftsPosition;
          if (position == null) return _CreatePosition(data: data);
          final calc = BudgetCalculator(data);
          final upcoming = [...data.gifts]..sort((a, b) => a.date.compareTo(b.date));
          final months = <YearMonth>{for (final g in upcoming) g.month}.toList()..sort();
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
            children: [
              Text(
                'Budgetposition „${position.name}“: Platzhalter ${position.baseAmount.format()}/Monat. '
                'Liegen die Anlässe eines Monats darüber, zählt deren Summe.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 12),
              if (upcoming.isEmpty) const Text('Noch keine Anlässe.'),
              for (final m in months) ...[
                Padding(
                  padding: const EdgeInsets.only(top: 12, bottom: 4),
                  child: Text(
                    '${m.longLabel} · Anlässe ${calc.giftsInMonth(position, m).format()} · '
                    'im Budget ${calc.positionAmount(position, m).format()}',
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(
                          color: m < today ? Theme.of(context).disabledColor : null,
                        ),
                  ),
                ),
                for (final g in upcoming.where((g) => g.month == m))
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Checkbox(
                      value: g.status == GiftStatus.bought,
                      onChanged: (v) => ref.read(budgetRepositoryProvider).saveGift(
                            id: g.id,
                            positionId: g.positionId,
                            name: g.name,
                            date: g.date,
                            budget: g.budget,
                            idea: g.idea,
                            status: v == true ? GiftStatus.bought : GiftStatus.planned,
                          ),
                    ),
                    title: Text(g.name),
                    subtitle: Text('${formatDate(g.date)}${g.idea.isEmpty ? '' : ' · ${g.idea}'}'),
                    trailing: Text(g.budget.format()),
                    onTap: () => showGiftDialog(context, data, g),
                  ),
              ],
            ],
          );
        },
      ),
    );
  }
}

class _CreatePosition extends ConsumerStatefulWidget {
  const _CreatePosition({required this.data});
  final BudgetData data;

  @override
  ConsumerState<_CreatePosition> createState() => _CreatePositionState();
}

class _CreatePositionState extends ConsumerState<_CreatePosition> {
  final _formKey = GlobalKey<FormState>();
  final _amount = TextEditingController();
  late String _payerId = widget.data.selfPersonId ?? widget.data.persons.first.id;

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  Future<void> _create() async {
    if (!_formKey.currentState!.validate()) return;
    String? categoryId;
    for (final c in widget.data.categories) {
      if (c.name == 'Geschenke') categoryId = c.id;
    }
    await ref.read(budgetRepositoryProvider).createGiftsPosition(
          placeholder: Money.tryParse(_amount.text)!,
          payerId: _payerId,
          split: SplitRule(type: SplitType.single, shares: {_payerId: 0}),
          categoryId: categoryId,
        );
  }

  @override
  Widget build(BuildContext context) {
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480),
        child: Form(
          key: _formKey,
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.all(24),
            children: [
              const Text('Lege zuerst die Budgetposition „Geschenke“ an. Der Platzhalter gilt für jeden Monat; '
                  'Aufteilung und Zahler lassen sich später unter „Positionen“ ändern.'),
              const SizedBox(height: 12),
              MoneyField(controller: _amount, label: 'Platzhalter pro Monat'),
              DropdownButtonFormField<String>(
                initialValue: _payerId,
                decoration: const InputDecoration(labelText: 'Zahler'),
                items: [
                  for (final p in widget.data.persons) DropdownMenuItem(value: p.id, child: Text(p.name)),
                ],
                onChanged: (v) => setState(() => _payerId = v ?? _payerId),
              ),
              const SizedBox(height: 16),
              FilledButton(onPressed: _create, child: const Text('Anlegen')),
            ],
          ),
        ),
      ),
    );
  }
}

Future<void> showGiftDialog(BuildContext context, BudgetData data, GiftOccasion? gift) {
  return showDialog<void>(context: context, builder: (_) => _GiftDialog(data: data, gift: gift));
}

class _GiftDialog extends ConsumerStatefulWidget {
  const _GiftDialog({required this.data, this.gift});
  final BudgetData data;
  final GiftOccasion? gift;

  @override
  ConsumerState<_GiftDialog> createState() => _GiftDialogState();
}

class _GiftDialogState extends ConsumerState<_GiftDialog> {
  final _formKey = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.gift?.name ?? '');
  late final _budget = TextEditingController(text: moneyInputText(widget.gift?.budget));
  late final _idea = TextEditingController(text: widget.gift?.idea ?? '');
  late DateTime _date = widget.gift?.date ?? DateTime.now();
  late GiftStatus _status = widget.gift?.status ?? GiftStatus.planned;

  @override
  void dispose() {
    _name.dispose();
    _budget.dispose();
    _idea.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    await ref.read(budgetRepositoryProvider).saveGift(
          id: widget.gift?.id,
          positionId: widget.gift?.positionId ?? widget.data.giftsPosition?.id,
          name: _name.text,
          date: _date,
          budget: Money.tryParse(_budget.text)!,
          idea: _idea.text,
          status: _status,
        );
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _delete() async {
    final gift = widget.gift;
    if (gift == null) return;
    await ref.read(budgetRepositoryProvider).deleteGift(gift.id);
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.gift == null ? 'Anlass' : 'Anlass bearbeiten'),
      content: SizedBox(
        width: 400,
        child: Form(
          key: _formKey,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextFormField(
                  controller: _name,
                  autofocus: true,
                  decoration: const InputDecoration(labelText: 'Person / Anlass'),
                  validator: (v) => (v ?? '').trim().isEmpty ? 'Bitte angeben' : null,
                ),
                MoneyField(controller: _budget, label: 'Budget'),
                TextFormField(controller: _idea, decoration: const InputDecoration(labelText: 'Idee')),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(child: Text('Datum: ${formatDate(_date)}')),
                    TextButton(
                      onPressed: () async {
                        final picked = await showDatePicker(
                          context: context,
                          initialDate: _date,
                          firstDate: DateTime(_date.year - 5),
                          lastDate: DateTime(_date.year + 10),
                        );
                        if (picked != null && mounted) setState(() => _date = picked);
                      },
                      child: const Text('Ändern'),
                    ),
                  ],
                ),
                SegmentedButton<GiftStatus>(
                  segments: [
                    for (final s in GiftStatus.values) ButtonSegment(value: s, label: Text(s.label)),
                  ],
                  selected: {_status},
                  onSelectionChanged: (s) => setState(() => _status = s.first),
                ),
              ],
            ),
          ),
        ),
      ),
      actions: [
        if (widget.gift != null) TextButton(onPressed: _delete, child: const Text('Löschen')),
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Abbrechen')),
        FilledButton(onPressed: _save, child: const Text('Speichern')),
      ],
    );
  }
}
