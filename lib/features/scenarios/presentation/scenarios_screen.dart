import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/ids/ids.dart';
import '../../../core/money/money.dart';
import '../../../core/time/year_month.dart';
import '../../../data/providers.dart';
import '../../../shared/widgets/charts.dart';
import '../../../shared/widgets/common.dart';
import '../../budget/domain/models.dart';
import '../domain/scenario.dart';

class ScenariosScreen extends ConsumerStatefulWidget {
  const ScenariosScreen({super.key});

  @override
  ConsumerState<ScenariosScreen> createState() => _ScenariosScreenState();
}

class _ScenariosScreenState extends ConsumerState<ScenariosScreen> {
  final Set<String> _selected = {};

  Future<void> _newScenario() async {
    final controller = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Neues Szenario'),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(labelText: 'Name (z. B. Elternzeit)'),
          onSubmitted: (v) => Navigator.of(context).pop(v),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Abbrechen')),
          FilledButton(onPressed: () => Navigator.of(context).pop(controller.text), child: const Text('Anlegen')),
        ],
      ),
    );
    if (name == null || name.trim().isEmpty) return;
    final id = await ref.read(budgetRepositoryProvider).saveScenario(name: name);
    if (mounted) setState(() => _selected.add(id));
  }

  @override
  Widget build(BuildContext context) {
    final today = YearMonth.fromDate(ref.watch(todayProvider));
    return Scaffold(
      appBar: AppBar(title: const Text('Szenarien')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _newScenario,
        icon: const Icon(Icons.add),
        label: const Text('Szenario'),
      ),
      body: AsyncDataView(
        value: ref.watch(budgetDataProvider),
        builder: (data) {
          final months = data.settings.horizonYears * 12;
          final end = today.addMonths(months - 1);
          final chosen = data.scenarios.where((s) => _selected.contains(s.id)).toList();
          final results = <ScenarioResult>[
            evaluatePlan('Basis', data, today, months),
            for (final s in chosen)
              () {
                final applied = applyScenario(data, s, horizonEnd: end);
                return evaluatePlan(s.name, applied.data, today, months, orphaned: applied.orphaned.length);
              }(),
          ];
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
            children: [
              const Text(
                'Szenarien speichern nur Abweichungen vom Basisplan. Änderst du den Basisplan, '
                'wirkt das in allen Szenarien.',
              ),
              const SizedBox(height: 12),
              if (data.scenarios.isEmpty) const Text('Noch keine Szenarien.'),
              for (final s in data.scenarios)
                _ScenarioCard(
                  data: data,
                  scenario: s,
                  selected: _selected.contains(s.id),
                  onSelected: (v) => setState(() => v ? _selected.add(s.id) : _selected.remove(s.id)),
                ),
              const SizedBox(height: 16),
              Text('Vergleich über ${data.settings.horizonYears} Jahre', style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 8),
              _ComparisonTable(results: results),
              const SizedBox(height: 16),
              Text('Sparsaldo (alle Töpfe)', style: Theme.of(context).textTheme.titleSmall),
              const SizedBox(height: 8),
              LineChartView(
                series: [
                  for (var i = 0; i < results.length; i++)
                    ChartSeries(
                      label: results[i].name,
                      values: [for (final v in results[i].savings) v.cents],
                      color: seriesColors[i % seriesColors.length],
                    ),
                ],
                startLabel: today.shortLabel,
                endLabel: end.shortLabel,
              ),
            ],
          );
        },
      ),
    );
  }
}

class _ComparisonTable extends StatelessWidget {
  const _ComparisonTable({required this.results});
  final List<ScenarioResult> results;

  @override
  Widget build(BuildContext context) {
    final rows = <(String, String Function(ScenarioResult))>[
      ('Ø frei/Monat (12 Mon.)', (ScenarioResult r) => r.freeAvg12.format()),
      ('Frei gesamt', (ScenarioResult r) => r.freeTotal.format()),
      ('Negative Monate', (ScenarioResult r) => '${r.negativeMonths}'),
      ('Sparsaldo nach 5 J.', (ScenarioResult r) => r.savingsAfterYears(5).format()),
      ('Sparsaldo nach 10 J.', (ScenarioResult r) => r.savingsAfterYears(10).format()),
      ('Sparsaldo Ende', (ScenarioResult r) => r.savingsEnd.format()),
      ('Schuldenfrei', (ScenarioResult r) => !r.allDebtsPayable ? 'nicht absehbar' : (r.debtFreeMonth?.longLabel ?? '–')),
      ('Verwaiste Abweichungen', (ScenarioResult r) => '${r.orphaned}'),
    ];
    Widget cell(String text, {bool bold = false, TextAlign align = TextAlign.right}) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 8),
          child: Text(text, textAlign: align, style: TextStyle(fontWeight: bold ? FontWeight.w600 : null)),
        );
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Table(
        defaultColumnWidth: const IntrinsicColumnWidth(),
        border: TableBorder(horizontalInside: BorderSide(color: Theme.of(context).dividerColor)),
        children: [
          TableRow(children: [
            cell('', align: TextAlign.left),
            for (var i = 0; i < results.length; i++)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 8),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(width: 10, height: 10, color: seriesColors[i % seriesColors.length]),
                    const SizedBox(width: 6),
                    Text(results[i].name, style: const TextStyle(fontWeight: FontWeight.w600)),
                  ],
                ),
              ),
          ]),
          for (final (label, value) in rows)
            TableRow(children: [
              cell(label, align: TextAlign.left),
              for (final r in results) cell(value(r)),
            ]),
        ],
      ),
    );
  }
}

class _ScenarioCard extends ConsumerWidget {
  const _ScenarioCard({required this.data, required this.scenario, required this.selected, required this.onSelected});
  final BudgetData data;
  final Scenario scenario;
  final bool selected;
  final ValueChanged<bool> onSelected;

  String _describe(ScenarioAdjustment a) {
    String range(YearMonth from, YearMonth? to) => '${from.shortLabel} – ${to?.shortLabel ?? 'offen'}';
    return switch (a) {
      PositionAdjustment(:final positionId, :final from, :final to, :final amount) =>
        '${data.positionById(positionId)?.name ?? '(gelöschte Position)'}: ${amount.format()} (${range(from, to)})',
      IncomeAdjustment(:final streamId, :final from, :final to, :final amount) =>
        'Einkommen ${_incomeName(streamId)}: ${amount.format()} (${range(from, to)})',
      SpecialToSavingsAdjustment(:final potId, :final personId) =>
        'Sonderzahlungen${personId == null ? '' : ' von ${data.personById(personId)?.name ?? '?'}'} → '
            '${_potName(potId)}',
    };
  }

  String _incomeName(String id) {
    for (final i in data.incomes) {
      if (i.id == id) return '${data.personById(i.personId)?.name ?? ''} ${i.name}'.trim();
    }
    return '(gelöscht)';
  }

  String _potName(String id) {
    for (final p in data.pots) {
      if (p.id == id) return p.name;
    }
    return '(gelöschter Topf)';
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final repo = ref.read(budgetRepositoryProvider);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Checkbox(value: selected, onChanged: (v) => onSelected(v ?? false)),
                Expanded(child: Text(scenario.name, style: Theme.of(context).textTheme.titleMedium)),
                IconButton(
                  tooltip: 'Abweichung hinzufügen',
                  icon: const Icon(Icons.add),
                  onPressed: () async {
                    final adj = await showDialog<ScenarioAdjustment>(
                      context: context,
                      builder: (_) => _AdjustmentDialog(data: data),
                    );
                    if (adj != null) await repo.addAdjustment(scenario.id, adj);
                  },
                ),
                IconButton(
                  tooltip: 'Szenario löschen',
                  icon: const Icon(Icons.delete_outline),
                  onPressed: () async {
                    final ok = await confirm(context, 'Szenario löschen?', '„${scenario.name}“ löschen?');
                    if (ok) await repo.deleteScenario(scenario.id);
                  },
                ),
              ],
            ),
            if (scenario.adjustments.isEmpty)
              const Padding(
                padding: EdgeInsets.only(left: 12),
                child: Text('Noch keine Abweichungen – entspricht dem Basisplan.'),
              ),
            for (final a in scenario.adjustments)
              ListTile(
                dense: true,
                title: Text(_describe(a)),
                trailing: IconButton(
                  tooltip: 'Entfernen',
                  icon: const Icon(Icons.close),
                  onPressed: () => repo.deleteAdjustment(a.id),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

enum _AdjType { position, income, special }

class _AdjustmentDialog extends StatefulWidget {
  const _AdjustmentDialog({required this.data});
  final BudgetData data;

  @override
  State<_AdjustmentDialog> createState() => _AdjustmentDialogState();
}

class _AdjustmentDialogState extends State<_AdjustmentDialog> {
  final _formKey = GlobalKey<FormState>();
  final _amount = TextEditingController();
  _AdjType _type = _AdjType.position;
  String? _target;
  String? _personId;
  YearMonth _from = YearMonth.fromDate(DateTime.now());
  YearMonth? _to;

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final data = widget.data;
    final targets = switch (_type) {
      _AdjType.position => [
          for (final p in data.positions) DropdownMenuItem<String>(value: p.id, child: Text(p.name)),
        ],
      _AdjType.income => [
          for (final i in data.incomes)
            DropdownMenuItem<String>(
              value: i.id,
              child: Text('${data.personById(i.personId)?.name ?? ''}: ${i.name}'),
            ),
        ],
      _AdjType.special => [
          for (final p in data.pots) DropdownMenuItem<String>(value: p.id, child: Text(p.name)),
        ],
    };
    return AlertDialog(
      title: const Text('Abweichung'),
      content: SizedBox(
        width: 440,
        child: Form(
          key: _formKey,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                SegmentedButton<_AdjType>(
                  segments: const [
                    ButtonSegment(value: _AdjType.position, label: Text('Position')),
                    ButtonSegment(value: _AdjType.income, label: Text('Einkommen')),
                    ButtonSegment(value: _AdjType.special, label: Text('Sonderz. → Sparen')),
                  ],
                  selected: {_type},
                  onSelectionChanged: (s) => setState(() {
                    _type = s.first;
                    _target = null;
                  }),
                ),
                const SizedBox(height: 8),
                DropdownButtonFormField<String>(
                  key: ValueKey(_type),
                  initialValue: _target,
                  decoration: InputDecoration(
                    labelText: switch (_type) {
                      _AdjType.position => 'Position (auch Sparrate/Tilgung)',
                      _AdjType.income => 'Einkommen',
                      _AdjType.special => 'Spartopf',
                    },
                  ),
                  items: targets,
                  validator: (v) => v == null ? 'Bitte wählen' : null,
                  onChanged: (v) => setState(() => _target = v),
                ),
                if (_type == _AdjType.special && data.persons.length > 1)
                  DropdownButtonFormField<String?>(
                    initialValue: _personId,
                    decoration: const InputDecoration(labelText: 'Sonderzahlungen von'),
                    items: [
                      const DropdownMenuItem<String?>(value: null, child: Text('allen Personen')),
                      for (final p in data.persons) DropdownMenuItem<String?>(value: p.id, child: Text(p.name)),
                    ],
                    onChanged: (v) => setState(() => _personId = v),
                  ),
                if (_type != _AdjType.special) ...[
                  MoneyField(controller: _amount, label: 'Betrag im Szenario (0 = entfällt)'),
                  MonthField(label: 'Ab', value: _from, onChanged: (v) => setState(() => _from = v ?? _from)),
                  MonthField(
                    label: 'Bis (optional)',
                    value: _to,
                    nullable: true,
                    emptyText: 'Ende des Horizonts',
                    fallback: _from,
                    onChanged: (v) => setState(() => _to = v),
                  ),
                ],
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
            final target = _target!;
            final to = _to;
            if (to != null && to < _from) return;
            final id = newId();
            final ScenarioAdjustment adj = switch (_type) {
              _AdjType.position => PositionAdjustment(
                  id: id, positionId: target, from: _from, to: to, amount: Money.tryParse(_amount.text)!),
              _AdjType.income => IncomeAdjustment(
                  id: id, streamId: target, from: _from, to: to, amount: Money.tryParse(_amount.text)!),
              _AdjType.special => SpecialToSavingsAdjustment(id: id, potId: target, personId: _personId),
            };
            Navigator.of(context).pop(adj);
          },
          child: const Text('Hinzufügen'),
        ),
      ],
    );
  }
}
