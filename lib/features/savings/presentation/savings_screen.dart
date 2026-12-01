import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/ids/ids.dart';
import '../../../core/money/money.dart';
import '../../../core/time/year_month.dart';
import '../../../data/providers.dart';
import '../../../data/repositories/budget_repository.dart';
import '../../../shared/widgets/common.dart';
import '../../budget/domain/budget_calculator.dart';
import '../../budget/domain/models.dart';
import '../../split/domain/split.dart';
import '../domain/savings.dart';

class SavingsScreen extends ConsumerWidget {
  const SavingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(budgetDataProvider);
    final today = YearMonth.fromDate(ref.watch(todayProvider));
    return Scaffold(
      appBar: AppBar(title: const Text('Sparen')),
      floatingActionButton: switch (async) {
        AsyncData(:final value) => FloatingActionButton.extended(
            onPressed: () => openPotEditor(context, value, null),
            icon: const Icon(Icons.add),
            label: const Text('Topf'),
          ),
        _ => null,
      },
      body: AsyncDataView(
        value: async,
        builder: (data) {
          if (data.pots.isEmpty) return const Center(child: Text('Noch keine Spartöpfe.'));
          final calc = BudgetCalculator(data);
          final total = Money.sum(data.pots.map((p) => calc.potPlan(p).balanceAt(today)));
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 88),
            children: [
              Text('Gesamt Ende ${today.longLabel}: ${total.format()}',
                  style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 12),
              for (final pot in data.pots) _PotCard(calc: calc, pot: pot, today: today),
            ],
          );
        },
      ),
    );
  }
}

class _PotCard extends StatelessWidget {
  const _PotCard({required this.calc, required this.pot, required this.today});
  final BudgetCalculator calc;
  final SavingsPot pot;
  final YearMonth today;

  @override
  Widget build(BuildContext context) {
    final plan = calc.potPlan(pot);
    return Card(
      child: InkWell(
        onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
          builder: (_) => PotDetailScreen(potId: pot.id),
        )),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(child: Text(pot.name, style: Theme.of(context).textTheme.titleMedium)),
                  Text(plan.balanceAt(today).format(), style: Theme.of(context).textTheme.titleMedium),
                ],
              ),
              Text('Sparrate ${today.shortLabel}: ${calc.savingsRate(pot, today).format()}'
                  '${pot.returnBp == null ? '' : ' · Rendite-Annahme ${percentInputText(pot.returnBp)} % (Schätzung)'}'),
              for (final goal in pot.goals) ...[
                const SizedBox(height: 8),
                _GoalLine(status: evaluateGoal(goal, plan, today)),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _GoalLine extends StatelessWidget {
  const _GoalLine({required this.status});
  final GoalStatus status;

  @override
  Widget build(BuildContext context) {
    final g = status.goal;
    final text = status.reachable
        ? 'Ziel ${g.target.format()} bis ${g.month.longLabel}: erreichbar (${status.balanceAtTarget.format()})'
        : 'Ziel ${g.target.format()} bis ${g.month.longLabel}: fehlen ${status.shortfall.format()} – '
            'nötig zusätzlich ${status.requiredExtraMonthly.format()}/Monat';
    return ProgressLine(value: ratio(status.balanceAtTarget, g.target), label: text);
  }
}

class PotDetailScreen extends ConsumerWidget {
  const PotDetailScreen({super.key, required this.potId});
  final String potId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final today = YearMonth.fromDate(ref.watch(todayProvider));
    return AsyncDataView(
      value: ref.watch(budgetDataProvider),
      builder: (data) {
        SavingsPot? pot;
        for (final p in data.pots) {
          if (p.id == potId) pot = p;
        }
        if (pot == null) return const Scaffold(body: Center(child: Text('Topf wurde gelöscht.')));
        final current = pot;
        final calc = BudgetCalculator(data);
        final plan = calc.potPlan(current);
        final repo = ref.read(budgetRepositoryProvider);
        final position = data.positionById(current.positionId);
        final shares = <String, Money>{};
        if (position != null) {
          for (final m in plan.months.where((m) => m.month <= today)) {
            if (m.contribution.isZero) continue;
            final split = computeShares(
              rule: position.split,
              amount: m.contribution,
              personIds: data.personIds,
              payerId: position.payerId,
              restPersonId: data.restCentPersonId,
            );
            for (final e in split.entries) {
              shares[e.key] = (shares[e.key] ?? Money.zero) + e.value;
            }
          }
        }
        return Scaffold(
          appBar: AppBar(
            title: Text(current.name),
            actions: [
              IconButton(
                tooltip: 'Bearbeiten',
                icon: const Icon(Icons.edit_outlined),
                onPressed: () => openPotEditor(context, data, current),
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
                  KeyFigure(label: 'Stand Ende ${today.shortLabel}', value: plan.balanceAt(today)),
                  KeyFigure(label: 'Ende Planungshorizont', value: plan.months.isEmpty ? current.startBalance : plan.months.last.closing),
                  KeyFigure(label: 'Sparrate ${today.shortLabel}', value: calc.savingsRate(current, today)),
                ],
              ),
              const SizedBox(height: 16),
              SizedBox(height: 200, child: BalanceChart(months: plan.months, today: today)),
              if (current.returnBp != null)
                Text('Enthält eine Rendite-Annahme von ${percentInputText(current.returnBp)} % p. a. – nur Schätzung.',
                    style: Theme.of(context).textTheme.bodySmall),
              if (shares.length > 1) ...[
                const SizedBox(height: 16),
                Text('Eingezahlt bis ${today.shortLabel} je Person', style: Theme.of(context).textTheme.titleSmall),
                for (final e in shares.entries)
                  Text('${data.personById(e.key)?.name ?? '?'}: ${e.value.format()}'),
              ],
              const SizedBox(height: 16),
              Text('Sparphasen', style: Theme.of(context).textTheme.titleSmall),
              if (current.phases.isEmpty) const Text('Keine – Rate über „Bearbeiten“ festlegen.'),
              for (final ph in [...current.phases]..sort((a, b) => a.from.compareTo(b.from)))
                Text('${ph.from.shortLabel} – ${ph.to?.shortLabel ?? 'offen'}: ${ph.rate.format()}/Monat'),
              const SizedBox(height: 16),
              Row(
                children: [
                  Text('Geplante Entnahmen', style: Theme.of(context).textTheme.titleSmall),
                  const Spacer(),
                  TextButton.icon(
                    onPressed: () => _addWithdrawal(context, ref, data, current),
                    icon: const Icon(Icons.add),
                    label: const Text('Entnahme'),
                  ),
                ],
              ),
              if (current.withdrawals.isEmpty) const Text('Keine.'),
              for (final w in [...current.withdrawals]..sort((a, b) => a.date.compareTo(b.date)))
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  title: Text(w.note.isEmpty ? 'Entnahme' : w.note),
                  subtitle: Text(w.debtId == null
                      ? formatDate(w.date)
                      : 'Schlussrate ${data.positionById(data.debtById(w.debtId)?.positionId)?.name ?? ''} · '
                          '${calc.withdrawalMonth(w).longLabel}'),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(calc.withdrawalAmount(w).format()),
                      IconButton(
                        tooltip: 'Entfernen',
                        icon: const Icon(Icons.delete_outline),
                        onPressed: () => repo.deleteWithdrawal(w.id),
                      ),
                    ],
                  ),
                ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Text('Ziele', style: Theme.of(context).textTheme.titleSmall),
                  const Spacer(),
                  TextButton.icon(
                    onPressed: () => _addGoal(context, ref, current),
                    icon: const Icon(Icons.add),
                    label: const Text('Ziel'),
                  ),
                ],
              ),
              if (current.goals.isEmpty) const Text('Keine.'),
              for (final g in current.goals)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Row(
                    children: [
                      Expanded(child: _GoalLine(status: evaluateGoal(g, plan, today))),
                      IconButton(
                        tooltip: 'Entfernen',
                        icon: const Icon(Icons.delete_outline),
                        onPressed: () => repo.deleteGoal(g.id),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  Future<void> _addWithdrawal(BuildContext context, WidgetRef ref, BudgetData data, SavingsPot pot) async {
    final result = await showDialog<_WithdrawalInput>(
      context: context,
      builder: (_) => _WithdrawalDialog(data: data),
    );
    if (result == null) return;
    await ref.read(budgetRepositoryProvider).saveWithdrawal(
          potId: pot.id,
          date: result.date,
          amount: result.amount,
          note: result.note,
          debtId: result.debtId,
        );
  }

  Future<void> _addGoal(BuildContext context, WidgetRef ref, SavingsPot pot) async {
    final controller = TextEditingController();
    final formKey = GlobalKey<FormState>();
    final amount = await showDialog<Money>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Zielbetrag'),
        content: Form(key: formKey, child: MoneyField(controller: controller, label: 'Zielbetrag', autofocus: true)),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Abbrechen')),
          FilledButton(
            onPressed: () {
              if (formKey.currentState!.validate()) Navigator.of(context).pop(Money.tryParse(controller.text));
            },
            child: const Text('Weiter'),
          ),
        ],
      ),
    );
    if (amount == null || !context.mounted) return;
    final month = await pickMonth(context, YearMonth.fromDate(DateTime.now()).addMonths(12));
    if (month == null) return;
    await ref.read(budgetRepositoryProvider).saveGoal(potId: pot.id, target: amount, date: month.firstDay);
  }
}

class _WithdrawalInput {
  const _WithdrawalInput(this.date, this.amount, this.note, this.debtId);
  final DateTime date;
  final Money amount;
  final String note;
  final String? debtId;
}

class _WithdrawalDialog extends StatefulWidget {
  const _WithdrawalDialog({required this.data});
  final BudgetData data;

  @override
  State<_WithdrawalDialog> createState() => _WithdrawalDialogState();
}

class _WithdrawalDialogState extends State<_WithdrawalDialog> {
  final _formKey = GlobalKey<FormState>();
  final _amount = TextEditingController();
  final _note = TextEditingController();
  YearMonth _month = YearMonth.fromDate(DateTime.now());
  String? _debtId;

  @override
  void dispose() {
    _amount.dispose();
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final balloonDebts = widget.data.debts.where((d) => d.balloonMonth != null).toList();
    return AlertDialog(
      title: const Text('Geplante Entnahme'),
      content: SizedBox(
        width: 420,
        child: Form(
          key: _formKey,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (balloonDebts.isNotEmpty)
                  DropdownButtonFormField<String?>(
                    initialValue: _debtId,
                    decoration: const InputDecoration(labelText: 'Für Schlussrate von'),
                    items: [
                      const DropdownMenuItem<String?>(value: null, child: Text('– keine Verknüpfung –')),
                      for (final d in balloonDebts)
                        DropdownMenuItem<String?>(
                          value: d.id,
                          child: Text(widget.data.positionById(d.positionId)?.name ?? 'Schuld'),
                        ),
                    ],
                    onChanged: (v) => setState(() => _debtId = v),
                  ),
                if (_debtId == null) ...[
                  MoneyField(controller: _amount, label: 'Betrag'),
                  MonthField(label: 'Monat', value: _month, onChanged: (v) => setState(() => _month = v ?? _month)),
                ] else
                  const Padding(
                    padding: EdgeInsets.only(top: 8),
                    child: Text('Betrag und Monat kommen aus der Schlussrate der Schuld.'),
                  ),
                TextFormField(
                  controller: _note,
                  decoration: const InputDecoration(labelText: 'Notiz (z. B. Urlaub, Hochzeit)'),
                ),
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Abbrechen')),
        FilledButton(
          onPressed: () {
            if (!_formKey.currentState!.validate()) return;
            final debt = widget.data.debtById(_debtId);
            final month = debt?.balloonMonth ?? _month;
            Navigator.of(context).pop(_WithdrawalInput(
              month.firstDay,
              debt == null ? Money.tryParse(_amount.text)! : (debt.balloon ?? Money.zero),
              _note.text.trim(),
              _debtId,
            ));
          },
          child: const Text('Speichern'),
        ),
      ],
    );
  }
}

/// Einfaches Liniendiagramm des Saldos (Darstellung, keine Rechnung).
class BalanceChart extends StatelessWidget {
  const BalanceChart({super.key, required this.months, required this.today});
  final List<PotMonth> months;
  final YearMonth today;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    if (months.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: CustomPaint(
            painter: _ChartPainter(
              values: [for (final m in months) m.closing.cents],
              todayIndex: months.first.month.monthsUntil(today),
              line: scheme.primary,
              zero: scheme.outlineVariant,
              marker: scheme.tertiary,
            ),
          ),
        ),
        Row(
          children: [
            Text(months.first.month.shortLabel, style: Theme.of(context).textTheme.labelSmall),
            const Spacer(),
            Text('max ${Money(months.map((m) => m.closing.cents).reduce((a, b) => a > b ? a : b)).format()}',
                style: Theme.of(context).textTheme.labelSmall),
            const Spacer(),
            Text(months.last.month.shortLabel, style: Theme.of(context).textTheme.labelSmall),
          ],
        ),
      ],
    );
  }
}

class _ChartPainter extends CustomPainter {
  _ChartPainter({
    required this.values,
    required this.todayIndex,
    required this.line,
    required this.zero,
    required this.marker,
  });

  final List<int> values;
  final int todayIndex;
  final Color line;
  final Color zero;
  final Color marker;

  @override
  void paint(Canvas canvas, Size size) {
    if (values.length < 2) return;
    var minV = values.first;
    var maxV = values.first;
    for (final v in values) {
      if (v < minV) minV = v;
      if (v > maxV) maxV = v;
    }
    if (minV > 0) minV = 0;
    final span = (maxV - minV) == 0 ? 1 : maxV - minV;
    double x(int i) => size.width * i / (values.length - 1);
    double y(int v) => size.height - size.height * (v - minV) / span;

    canvas.drawLine(Offset(0, y(0)), Offset(size.width, y(0)), Paint()..color = zero);
    if (todayIndex >= 0 && todayIndex < values.length) {
      canvas.drawLine(
        Offset(x(todayIndex), 0),
        Offset(x(todayIndex), size.height),
        Paint()
          ..color = marker
          ..strokeWidth = 1,
      );
    }
    final path = Path()..moveTo(x(0), y(values.first));
    for (var i = 1; i < values.length; i++) {
      path.lineTo(x(i), y(values[i]));
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = line
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );
  }

  @override
  bool shouldRepaint(covariant _ChartPainter old) =>
      old.values != values || old.todayIndex != todayIndex || old.line != line;
}

Future<void> openPotEditor(BuildContext context, BudgetData data, SavingsPot? pot) {
  return Navigator.of(context).push(MaterialPageRoute<void>(
    fullscreenDialog: true,
    builder: (_) => PotEditor(data: data, pot: pot),
  ));
}

class PotEditor extends ConsumerStatefulWidget {
  const PotEditor({super.key, required this.data, this.pot});
  final BudgetData data;
  final SavingsPot? pot;

  @override
  ConsumerState<PotEditor> createState() => _PotEditorState();
}

class _PotEditorState extends ConsumerState<PotEditor> {
  final _formKey = GlobalKey<FormState>();
  late final Position? _position = widget.pot == null ? null : widget.data.positionById(widget.pot!.positionId);
  late final _name = TextEditingController(text: widget.pot?.name ?? '');
  late final _start = TextEditingController(text: moneyInputText(widget.pot?.startBalance));
  late final _return = TextEditingController(text: percentInputText(widget.pot?.returnBp));
  late YearMonth _startMonth = widget.pot?.startMonth ?? YearMonth.fromDate(DateTime.now());
  late List<SavingsPhase> _phases = [...?widget.pot?.phases];
  late String? _categoryId = _position?.categoryId ?? _defaultCategory();
  late String _payerId = _position?.payerId ?? widget.data.selfPersonId ?? widget.data.persons.first.id;
  late bool _shared = _position?.split.type == SplitType.equal;
  String? _error;

  String? _defaultCategory() {
    for (final c in widget.data.categories) {
      if (c.name == 'Sparen') return c.id;
    }
    return null;
  }

  @override
  void dispose() {
    _name.dispose();
    _start.dispose();
    _return.dispose();
    super.dispose();
  }

  Future<void> _addPhase() async {
    final from = await pickMonth(context, _phases.isEmpty ? _startMonth : _phases.last.from.addMonths(12));
    if (from == null || !mounted) return;
    final controller = TextEditingController();
    final formKey = GlobalKey<FormState>();
    final rate = await showDialog<Money>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Sparrate ab ${from.longLabel}'),
        content: Form(key: formKey, child: MoneyField(controller: controller, label: 'Rate pro Monat', autofocus: true)),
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
    if (rate == null || !mounted) return;
    setState(() {
      // Vorherige offene Phase endet automatisch vor der neuen.
      _phases = [
        for (final p in _phases)
          if (p.from < from && (p.to == null || p.to! >= from))
            SavingsPhase(id: p.id, from: p.from, to: from.addMonths(-1), rate: p.rate)
          else if (p.from != from)
            p,
        SavingsPhase(id: newId(), from: from, rate: rate),
      ]..sort((a, b) => a.from.compareTo(b.from));
    });
  }

  Future<void> _save() async {
    setState(() => _error = null);
    if (!_formKey.currentState!.validate()) return;
    final position = _position;
    final SplitRule split;
    if (_shared) {
      split = const SplitRule(type: SplitType.equal);
    } else if (position != null &&
        (position.split.type == SplitType.percent || position.split.type == SplitType.fixed) &&
        validateSplit(position.split, widget.data.personIds) == null) {
      split = position.split;
    } else {
      split = SplitRule(type: SplitType.single, shares: {_payerId: 0});
    }
    await ref.read(budgetRepositoryProvider).savePot(PotDraft(
          id: widget.pot?.id,
          positionId: widget.pot?.positionId,
          name: _name.text,
          categoryId: _categoryId,
          payerId: _payerId,
          split: split,
          startBalance: Money.tryParse(_start.text)!,
          startMonth: _startMonth,
          returnBp: parsePercentBp(_return.text),
          phases: _phases,
        ));
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _delete() async {
    final pot = widget.pot;
    if (pot == null) return;
    final ok = await confirm(context, 'Topf löschen?', '„${pot.name}“ inklusive Phasen, Entnahmen, Zielen und Sparrate löschen?');
    if (!ok) return;
    await ref.read(budgetRepositoryProvider).deletePot(pot);
    if (!mounted) return;
    Navigator.of(context).popUntil((route) => route.isFirst);
  }

  @override
  Widget build(BuildContext context) {
    final persons = widget.data.persons;
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.pot == null ? 'Neuer Spartopf' : 'Spartopf bearbeiten'),
        actions: [
          if (widget.pot != null)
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
            MoneyField(controller: _start, label: 'Startsaldo', allowNegative: true),
            const SizedBox(height: 12),
            MonthField(label: 'Stand zu Beginn von', value: _startMonth, onChanged: (v) => setState(() => _startMonth = v ?? _startMonth)),
            const SizedBox(height: 12),
            PercentField(controller: _return, label: 'Rendite-Annahme p. a. (optional, Schätzung)'),
            const SizedBox(height: 24),
            Row(
              children: [
                Text('Sparphasen', style: Theme.of(context).textTheme.titleSmall),
                const Spacer(),
                TextButton.icon(onPressed: _addPhase, icon: const Icon(Icons.add), label: const Text('Phase ab Monat')),
              ],
            ),
            if (_phases.isEmpty) const Text('Keine – ohne Phase ist die Sparrate 0.'),
            for (final p in _phases)
              ListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                title: Text('${p.from.longLabel} – ${p.to?.longLabel ?? 'offen'}'),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text('${p.rate.format()}/Monat'),
                    IconButton(
                      tooltip: 'Entfernen',
                      icon: const Icon(Icons.delete_outline),
                      onPressed: () => setState(() => _phases = [..._phases]..remove(p)),
                    ),
                  ],
                ),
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
              decoration: const InputDecoration(labelText: 'Zahler der Sparrate'),
              items: [for (final p in persons) DropdownMenuItem(value: p.id, child: Text(p.name))],
              onChanged: (v) => setState(() => _payerId = v ?? _payerId),
            ),
            if (persons.length > 1)
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Gemeinsam sparen (gleichmäßig)'),
                subtitle: const Text('Andere Anteile: Position unter „Positionen“ (Prozent/Festbetrag) bleibt erhalten.'),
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
