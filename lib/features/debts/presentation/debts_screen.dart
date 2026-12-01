import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/money/money.dart';
import '../../../core/time/year_month.dart';
import '../../../data/providers.dart';
import '../../../data/repositories/budget_repository.dart';
import '../../../shared/widgets/common.dart';
import '../../budget/domain/budget_calculator.dart';
import '../../budget/domain/models.dart';
import '../../split/domain/split.dart';
import '../domain/debt.dart';

class DebtsScreen extends ConsumerWidget {
  const DebtsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(budgetDataProvider);
    final today = YearMonth.fromDate(ref.watch(todayProvider));
    return Scaffold(
      appBar: AppBar(title: const Text('Schulden')),
      floatingActionButton: switch (async) {
        AsyncData(:final value) => FloatingActionButton.extended(
            onPressed: () => openDebtEditor(context, value, null),
            icon: const Icon(Icons.add),
            label: const Text('Schuld'),
          ),
        _ => null,
      },
      body: AsyncDataView(
        value: async,
        builder: (data) {
          if (data.debts.isEmpty) return const Center(child: Text('Keine Schulden erfasst.'));
          final calc = BudgetCalculator(data);
          final total = Money.sum(data.debts.map((d) => calc.debtPlan(d).balanceAfter(today)));
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 88),
            children: [
              Text('Restschuld gesamt nach ${today.longLabel}: ${total.format()}',
                  style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 12),
              for (final debt in data.debts)
                _DebtCard(data: data, plan: calc.debtPlan(debt), today: today),
            ],
          );
        },
      ),
    );
  }
}

class _DebtCard extends StatelessWidget {
  const _DebtCard({required this.data, required this.plan, required this.today});
  final BudgetData data;
  final DebtPlan plan;
  final YearMonth today;

  @override
  Widget build(BuildContext context) {
    final debt = plan.debt;
    final name = data.positionById(debt.positionId)?.name ?? 'Schuld';
    final rest = plan.balanceAfter(today);
    final repaid = debt.principal - rest;
    final end = plan.endMonth;
    return Card(
      child: InkWell(
        onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
          builder: (_) => DebtDetailScreen(debtId: debt.id),
        )),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(child: Text(name, style: Theme.of(context).textTheme.titleMedium)),
                  Text(rest.format(), style: Theme.of(context).textTheme.titleMedium),
                ],
              ),
              const SizedBox(height: 8),
              ProgressLine(
                value: ratio(repaid, debt.principal),
                label: 'getilgt ${repaid.format()} von ${debt.principal.format()} · '
                    '${end == null ? 'Ende nicht absehbar (Rate deckt Zinsen nicht)' : 'voraussichtlich fertig ${end.longLabel}'}',
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class DebtDetailScreen extends ConsumerWidget {
  const DebtDetailScreen({super.key, required this.debtId});
  final String debtId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final today = YearMonth.fromDate(ref.watch(todayProvider));
    return AsyncDataView(
      value: ref.watch(budgetDataProvider),
      builder: (data) {
        final debt = data.debtById(debtId);
        if (debt == null) return const Scaffold(body: Center(child: Text('Schuld wurde gelöscht.')));
        final calc = BudgetCalculator(data);
        final plan = calc.debtPlan(debt);
        final position = data.positionById(debt.positionId);
        final repo = ref.read(budgetRepositoryProvider);
        final balloonPlan = plan.balloonPayment;
        final contractBalloon = debt.balloon;
        return Scaffold(
          appBar: AppBar(
            title: Text(position?.name ?? 'Schuld'),
            actions: [
              IconButton(
                tooltip: 'Bearbeiten',
                icon: const Icon(Icons.edit_outlined),
                onPressed: () => openDebtEditor(context, data, debt),
              ),
            ],
          ),
          body: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Wrap(
                spacing: 32,
                runSpacing: 12,
                children: [
                  KeyFigure(label: 'Restschuld nach ${today.shortLabel}', value: plan.balanceAfter(today)),
                  KeyFigure(label: 'Bezahlt bis ${today.shortLabel}', value: plan.paidUntil(today)),
                  KeyFigure(label: 'Zinsen gesamt', value: plan.totalInterest),
                  KeyFigure(label: 'Zahlungen gesamt', value: plan.totalPaid),
                ],
              ),
              const SizedBox(height: 12),
              Text(plan.endMonth == null
                  ? 'Mit der aktuellen Rate nicht tilgbar.'
                  : 'Letzte Zahlung: ${plan.endMonth!.longLabel}'),
              if (balloonPlan != null)
                Text('Schlussrate laut Plan: ${balloonPlan.format()}'
                    '${contractBalloon != null && (balloonPlan - contractBalloon).abs() > const Money(100) ? ' – weicht vom Vertragswert ${contractBalloon.format()} ab' : ''}'),
              const SizedBox(height: 16),
              Row(
                children: [
                  Text('Ereignisse', style: Theme.of(context).textTheme.titleSmall),
                  const Spacer(),
                  TextButton.icon(
                    onPressed: () => _addEvent(context, ref, debt, DebtEventType.extraPayment),
                    icon: const Icon(Icons.add),
                    label: const Text('Sondertilgung'),
                  ),
                  TextButton.icon(
                    onPressed: () => _addEvent(context, ref, debt, DebtEventType.rateChange),
                    icon: const Icon(Icons.add),
                    label: const Text('Ratenänderung'),
                  ),
                ],
              ),
              if (debt.events.isEmpty) const Text('Keine.'),
              for (final e in [...debt.events]..sort((a, b) => a.month.compareTo(b.month)))
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  title: Text('${e.type.label} ${e.month.longLabel}'),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(e.amount.format()),
                      IconButton(
                        tooltip: 'Entfernen',
                        icon: const Icon(Icons.delete_outline),
                        onPressed: () => repo.deleteDebtEvent(e.id),
                      ),
                    ],
                  ),
                ),
              const SizedBox(height: 16),
              Text('Tilgungsplan (Monat antippen für Pause)', style: Theme.of(context).textTheme.titleSmall),
              const SizedBox(height: 8),
              _PlanTable(plan: plan, today: today, onTap: (m) => _togglePause(context, ref, debt, position, m)),
            ],
          ),
        );
      },
    );
  }

  Future<void> _addEvent(BuildContext context, WidgetRef ref, Debt debt, DebtEventType type) async {
    final today = YearMonth.fromDate(ref.read(todayProvider));
    final month = await pickMonth(context, today);
    if (month == null || !context.mounted) return;
    final controller = TextEditingController();
    final formKey = GlobalKey<FormState>();
    final amount = await showDialog<Money>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('${type.label} ${month.longLabel}'),
        content: Form(
          key: formKey,
          child: MoneyField(
            controller: controller,
            label: type == DebtEventType.rateChange ? 'Neue Rate' : 'Betrag',
            autofocus: true,
          ),
        ),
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
    if (amount == null) return;
    await ref.read(budgetRepositoryProvider).addDebtEvent(debt.id, type, month, amount);
  }

  Future<void> _togglePause(
      BuildContext context, WidgetRef ref, Debt debt, Position? position, YearMonth month) async {
    if (position == null) return;
    final repo = ref.read(budgetRepositoryProvider);
    final override = position.overrides[month];
    if (override != null) {
      final ok = await confirm(context, 'Monatswert zurücksetzen?',
          '${month.longLabel} ist ${override.isZero ? 'pausiert' : 'überschrieben (${override.format()})'}. '
              'Auf die reguläre Rate zurücksetzen?',
          ok: 'Zurücksetzen');
      if (ok) await repo.clearOverride(position.id, month);
      return;
    }
    final ok = await confirm(context, 'Rate pausieren?',
        'In ${month.longLabel} keine Rate zahlen? Zinsen laufen weiter, das Enddatum verschiebt sich.',
        ok: 'Pausieren');
    if (ok) await repo.setOverride(position.id, month, Money.zero);
  }
}

class _PlanTable extends StatelessWidget {
  const _PlanTable({required this.plan, required this.today, required this.onTap});
  final DebtPlan plan;
  final YearMonth today;
  final ValueChanged<YearMonth> onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    Widget cell(String text, {bool bold = false}) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 6),
          child: Text(
            text,
            textAlign: TextAlign.right,
            style: TextStyle(
              fontWeight: bold ? FontWeight.w600 : null,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        );
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Table(
        defaultColumnWidth: const IntrinsicColumnWidth(),
        children: [
          TableRow(children: [
            for (final h in ['Monat', 'Zins', 'Rate', 'Sondertilg.', 'Schlussrate', 'Restschuld']) cell(h, bold: true),
          ]),
          for (final m in plan.months)
            TableRow(
              decoration: BoxDecoration(
                color: m.month == today
                    ? theme.colorScheme.primaryContainer
                    : (m.paused ? theme.colorScheme.tertiaryContainer : null),
              ),
              children: [
                TableRowInkWell(onTap: () => onTap(m.month), child: cell(m.paused ? '${m.month.shortLabel} ⏸' : m.month.shortLabel)),
                cell(m.interest.format(withSymbol: false)),
                cell(m.regular.format(withSymbol: false)),
                cell(m.extra.isZero ? '' : m.extra.format(withSymbol: false)),
                cell(m.balloon.isZero ? '' : m.balloon.format(withSymbol: false)),
                cell(m.closing.format(withSymbol: false)),
              ],
            ),
        ],
      ),
    );
  }
}

Future<void> openDebtEditor(BuildContext context, BudgetData data, Debt? debt) {
  return Navigator.of(context).push(MaterialPageRoute<void>(
    fullscreenDialog: true,
    builder: (_) => DebtEditor(data: data, debt: debt),
  ));
}

class DebtEditor extends ConsumerStatefulWidget {
  const DebtEditor({super.key, required this.data, this.debt});
  final BudgetData data;
  final Debt? debt;

  @override
  ConsumerState<DebtEditor> createState() => _DebtEditorState();
}

class _DebtEditorState extends ConsumerState<DebtEditor> {
  final _formKey = GlobalKey<FormState>();
  late final Position? _position = widget.debt == null ? null : widget.data.positionById(widget.debt!.positionId);
  late final _name = TextEditingController(text: _position?.name ?? '');
  late final _principal = TextEditingController(text: moneyInputText(widget.debt?.principal));
  late final _rate = TextEditingController(text: moneyInputText(widget.debt?.rate));
  late final _interest = TextEditingController(
      text: widget.debt == null || widget.debt!.interestBp == 0 ? '' : percentInputText(widget.debt!.interestBp));
  late final _balloon = TextEditingController(text: moneyInputText(widget.debt?.balloon));
  late YearMonth _start = widget.debt?.startMonth ?? YearMonth.fromDate(DateTime.now());
  late YearMonth? _balloonMonth = widget.debt?.balloonMonth;
  late String? _categoryId = _position?.categoryId ?? _defaultCategory();
  late String _payerId = _position?.payerId ?? widget.data.selfPersonId ?? widget.data.persons.first.id;
  late bool _shared = _position?.split.type == SplitType.equal;
  String? _error;

  String? _defaultCategory() {
    for (final c in widget.data.categories) {
      if (c.name == 'Kredite') return c.id;
    }
    return null;
  }

  @override
  void dispose() {
    for (final c in [_name, _principal, _rate, _interest, _balloon]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    setState(() => _error = null);
    if (!_formKey.currentState!.validate()) return;
    final balloon = Money.tryParse(_balloon.text);
    final balloonMonth = _balloonMonth;
    if (balloonMonth != null && balloonMonth < _start) {
      setState(() => _error = 'Fälligkeit der Schlussrate liegt vor der ersten Rate.');
      return;
    }
    if (balloon != null && balloonMonth == null) {
      setState(() => _error = 'Bitte Fälligkeit der Schlussrate angeben.');
      return;
    }
    final position = _position;
    final SplitRule split;
    if (_shared) {
      split = const SplitRule(type: SplitType.equal);
    } else if (position != null &&
        position.split.type != SplitType.equal &&
        position.split.type != SplitType.single &&
        validateSplit(position.split, widget.data.personIds) == null) {
      split = position.split;
    } else {
      split = SplitRule(type: SplitType.single, shares: {_payerId: 0});
    }
    await ref.read(budgetRepositoryProvider).saveDebt(DebtDraft(
          id: widget.debt?.id,
          positionId: widget.debt?.positionId,
          name: _name.text,
          categoryId: _categoryId,
          payerId: _payerId,
          split: split,
          principal: Money.tryParse(_principal.text)!,
          startMonth: _start,
          rate: Money.tryParse(_rate.text)!,
          interestBp: parsePercentBp(_interest.text) ?? 0,
          balloon: balloon,
          balloonMonth: balloonMonth,
        ));
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _delete() async {
    final debt = widget.debt;
    if (debt == null) return;
    final ok = await confirm(context, 'Schuld löschen?', 'Schuld inklusive Tilgungsplan und Budgetposition löschen?');
    if (!ok) return;
    await ref.read(budgetRepositoryProvider).deleteDebt(debt);
    if (!mounted) return;
    Navigator.of(context).popUntil((route) => route.isFirst);
  }

  @override
  Widget build(BuildContext context) {
    final persons = widget.data.persons;
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.debt == null ? 'Neue Schuld' : 'Schuld bearbeiten'),
        actions: [
          if (widget.debt != null)
            IconButton(tooltip: 'Löschen', icon: const Icon(Icons.delete_outline), onPressed: _delete),
          TextButton(onPressed: _save, child: const Text('Speichern')),
        ],
      ),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            TextFormField(
              controller: _name,
              decoration: const InputDecoration(labelText: 'Name'),
              validator: (v) => (v ?? '').trim().isEmpty ? 'Bitte Namen eingeben' : null,
            ),
            const SizedBox(height: 12),
            MoneyField(controller: _principal, label: 'Offener Betrag / Darlehensbetrag vor der ersten Rate'),
            const SizedBox(height: 12),
            MonthField(label: 'Erste Rate', value: _start, onChanged: (v) => setState(() => _start = v ?? _start)),
            const SizedBox(height: 12),
            MoneyField(controller: _rate, label: 'Monatsrate'),
            const SizedBox(height: 12),
            PercentField(controller: _interest, label: 'Sollzins p. a. (leer = zinsfrei)'),
            const SizedBox(height: 12),
            MoneyField(controller: _balloon, label: 'Schlussrate laut Vertrag (optional)', allowEmpty: true),
            const SizedBox(height: 12),
            MonthField(
              label: 'Fälligkeit Schlussrate',
              value: _balloonMonth,
              nullable: true,
              emptyText: 'keine Schlussrate',
              fallback: _start,
              onChanged: (v) => setState(() => _balloonMonth = v),
            ),
            const SizedBox(height: 4),
            Text(
              'Bei Fälligkeit wird die tatsächliche Restschuld als Schlussrate geplant. '
              'Weicht sie vom Vertragswert ab, siehst du das im Tilgungsplan.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 16),
            DropdownButtonFormField<String?>(
              initialValue: widget.data.categoryById(_categoryId)?.id,
              decoration: const InputDecoration(labelText: 'Kategorie'),
              items: [
                const DropdownMenuItem<String?>(value: null, child: Text('Ohne Kategorie')),
                for (final c in widget.data.categories) DropdownMenuItem<String?>(value: c.id, child: Text(c.name)),
              ],
              onChanged: (v) => setState(() => _categoryId = v),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              initialValue: widget.data.personById(_payerId)?.id,
              decoration: const InputDecoration(labelText: 'Zahler'),
              items: [for (final p in persons) DropdownMenuItem(value: p.id, child: Text(p.name))],
              onChanged: (v) => setState(() => _payerId = v ?? _payerId),
            ),
            if (persons.length > 1)
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Gemeinsam tragen (gleichmäßig)'),
                subtitle: const Text('Andere Aufteilungen: Position unter „Positionen“ ansehen.'),
                value: _shared,
                onChanged: (v) => setState(() => _shared = v),
              ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 16),
                child: Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
              ),
          ],
        ),
      ),
    );
  }
}
