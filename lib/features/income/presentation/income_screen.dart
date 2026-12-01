import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/domain/amount_change.dart';
import '../../../core/ids/ids.dart';
import '../../../core/money/money.dart';
import '../../../core/time/year_month.dart';
import '../../../data/providers.dart';
import '../../../data/repositories/budget_repository.dart';
import '../../../shared/widgets/common.dart';
import '../../budget/domain/models.dart';
import '../domain/income.dart';

class IncomeScreen extends ConsumerWidget {
  const IncomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Scaffold(
      appBar: AppBar(title: const Text('Einkommen')),
      body: AsyncDataView(
        value: ref.watch(budgetDataProvider),
        builder: (data) => ListView(
          padding: const EdgeInsets.only(bottom: 24),
          children: [
            for (final person in data.persons) _PersonSection(data: data, person: person),
          ],
        ),
      ),
    );
  }
}

class _PersonSection extends ConsumerWidget {
  const _PersonSection({required this.data, required this.person});
  final BudgetData data;
  final Person person;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final streams = data.incomes.where((i) => i.personId == person.id).toList();
    final specials = data.specialPayments.where((s) => s.personId == person.id).toList()
      ..sort((a, b) => a.month.compareTo(b.month));
    final theme = Theme.of(context);
    return Card(
      margin: const EdgeInsets.fromLTRB(16, 16, 16, 0),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ListTile(title: Text(person.name, style: theme.textTheme.titleMedium)),
            for (final s in streams)
              ListTile(
                leading: const Icon(Icons.work_outline),
                title: Text(s.name),
                subtitle: Text(_streamSubtitle(s)),
                trailing: Text(s.amount.format()),
                onTap: () => showIncomeDialog(context, data, person.id, s),
              ),
            for (final s in specials)
              ListTile(
                leading: const Icon(Icons.card_giftcard),
                title: Text(s.label),
                subtitle: Text('Sonderzahlung ${s.month.longLabel}'),
                trailing: Text(s.amount.format()),
                onTap: () => showSpecialDialog(context, person.id, s),
              ),
            OverflowBar(
              alignment: MainAxisAlignment.end,
              children: [
                TextButton.icon(
                  onPressed: () => showSpecialDialog(context, person.id, null),
                  icon: const Icon(Icons.add),
                  label: const Text('Sonderzahlung'),
                ),
                TextButton.icon(
                  onPressed: () => showIncomeDialog(context, data, person.id, null),
                  icon: const Icon(Icons.add),
                  label: const Text('Einkommen'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  static String _streamSubtitle(IncomeStream s) {
    final range = 'ab ${s.from.shortLabel}${s.to == null ? '' : ' bis ${s.to!.shortLabel}'}';
    if (s.changes.isEmpty) return range;
    final changes = s.changes.map((c) => '${c.from.shortLabel}: ${c.amount.format()}').join(', ');
    return '$range · Änderungen: $changes';
  }
}

Future<void> showIncomeDialog(BuildContext context, BudgetData data, String personId, IncomeStream? stream) {
  return showDialog<void>(
    context: context,
    builder: (_) => _IncomeDialog(personId: personId, stream: stream),
  );
}

class _IncomeDialog extends ConsumerStatefulWidget {
  const _IncomeDialog({required this.personId, this.stream});
  final String personId;
  final IncomeStream? stream;

  @override
  ConsumerState<_IncomeDialog> createState() => _IncomeDialogState();
}

class _IncomeDialogState extends ConsumerState<_IncomeDialog> {
  final _formKey = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.stream?.name ?? '');
  late final _amount = TextEditingController(text: moneyInputText(widget.stream?.amount));
  late YearMonth _from = widget.stream?.from ?? YearMonth.fromDate(DateTime.now());
  late YearMonth? _to = widget.stream?.to;
  late List<AmountChange> _changes = [...?widget.stream?.changes];

  @override
  void dispose() {
    _name.dispose();
    _amount.dispose();
    super.dispose();
  }

  Future<void> _addChange() async {
    final month = await pickMonth(context, _from.addMonths(1));
    if (month == null || !mounted) return;
    final controller = TextEditingController();
    final formKey = GlobalKey<FormState>();
    final amount = await showDialog<Money>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Neuer Betrag ab ${month.longLabel}'),
        content: Form(key: formKey, child: MoneyField(controller: controller, label: 'Betrag', autofocus: true)),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Abbrechen')),
          FilledButton(
            onPressed: () {
              if (formKey.currentState!.validate()) Navigator.of(context).pop(Money.tryParse(controller.text));
            },
            child: const Text('Übernehmen'),
          ),
        ],
      ),
    );
    if (amount == null || !mounted) return;
    setState(() {
      _changes = [
        ..._changes.where((c) => c.from != month),
        AmountChange(id: newId(), from: month, amount: amount),
      ]..sort((a, b) => a.from.compareTo(b.from));
    });
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    final to = _to;
    if (to != null && to < _from) return;
    await ref.read(budgetRepositoryProvider).saveIncome(IncomeDraft(
          id: widget.stream?.id,
          personId: widget.personId,
          name: _name.text,
          amount: Money.tryParse(_amount.text)!,
          from: _from,
          to: _to,
          changes: _changes,
        ));
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _delete() async {
    final stream = widget.stream;
    if (stream == null) return;
    await ref.read(budgetRepositoryProvider).deleteIncome(stream.id);
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.stream == null ? 'Einkommen anlegen' : 'Einkommen bearbeiten'),
      content: SizedBox(
        width: 420,
        child: Form(
          key: _formKey,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextFormField(
                  controller: _name,
                  decoration: const InputDecoration(labelText: 'Bezeichnung'),
                  validator: (v) => (v ?? '').trim().isEmpty ? 'Bitte Bezeichnung eingeben' : null,
                ),
                const SizedBox(height: 12),
                MoneyField(controller: _amount, label: 'Betrag pro Monat'),
                const SizedBox(height: 12),
                MonthField(label: 'Ab', value: _from, onChanged: (v) => setState(() => _from = v ?? _from)),
                const SizedBox(height: 12),
                MonthField(
                  label: 'Bis (optional)',
                  value: _to,
                  nullable: true,
                  emptyText: 'unbegrenzt',
                  fallback: _from,
                  onChanged: (v) => setState(() => _to = v),
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Text('Gehaltsänderungen', style: Theme.of(context).textTheme.titleSmall),
                    const Spacer(),
                    TextButton.icon(onPressed: _addChange, icon: const Icon(Icons.add), label: const Text('Ab Monat')),
                  ],
                ),
                for (final c in _changes)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    title: Text('ab ${c.from.longLabel}: ${c.amount.format()}'),
                    trailing: IconButton(
                      tooltip: 'Entfernen',
                      icon: const Icon(Icons.delete_outline),
                      onPressed: () => setState(() => _changes = [..._changes]..remove(c)),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
      actions: [
        if (widget.stream != null) TextButton(onPressed: _delete, child: const Text('Löschen')),
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Abbrechen')),
        FilledButton(onPressed: _save, child: const Text('Speichern')),
      ],
    );
  }
}

Future<void> showSpecialDialog(BuildContext context, String personId, SpecialPayment? payment) {
  return showDialog<void>(
    context: context,
    builder: (_) => _SpecialDialog(personId: personId, payment: payment),
  );
}

class _SpecialDialog extends ConsumerStatefulWidget {
  const _SpecialDialog({required this.personId, this.payment});
  final String personId;
  final SpecialPayment? payment;

  @override
  ConsumerState<_SpecialDialog> createState() => _SpecialDialogState();
}

class _SpecialDialogState extends ConsumerState<_SpecialDialog> {
  final _formKey = GlobalKey<FormState>();
  late final _label = TextEditingController(text: widget.payment?.label ?? '');
  late final _amount = TextEditingController(text: moneyInputText(widget.payment?.amount));
  late YearMonth _month = widget.payment?.month ?? YearMonth.fromDate(DateTime.now());

  @override
  void dispose() {
    _label.dispose();
    _amount.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    await ref.read(budgetRepositoryProvider).saveSpecialPayment(
          id: widget.payment?.id,
          personId: widget.personId,
          month: _month,
          amount: Money.tryParse(_amount.text)!,
          label: _label.text,
        );
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _delete() async {
    final payment = widget.payment;
    if (payment == null) return;
    await ref.read(budgetRepositoryProvider).deleteSpecialPayment(payment.id);
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.payment == null ? 'Sonderzahlung' : 'Sonderzahlung bearbeiten'),
      content: SizedBox(
        width: 380,
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                controller: _label,
                decoration: const InputDecoration(labelText: 'Bezeichnung (z. B. 13. Gehalt, Bonus)'),
                validator: (v) => (v ?? '').trim().isEmpty ? 'Bitte Bezeichnung eingeben' : null,
              ),
              const SizedBox(height: 12),
              MoneyField(controller: _amount, label: 'Betrag'),
              const SizedBox(height: 12),
              MonthField(label: 'Monat', value: _month, onChanged: (v) => setState(() => _month = v ?? _month)),
            ],
          ),
        ),
      ),
      actions: [
        if (widget.payment != null) TextButton(onPressed: _delete, child: const Text('Löschen')),
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Abbrechen')),
        FilledButton(onPressed: _save, child: const Text('Speichern')),
      ],
    );
  }
}
