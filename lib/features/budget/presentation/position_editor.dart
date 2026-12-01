import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/domain/amount_change.dart';
import '../../../core/ids/ids.dart';
import '../../../core/money/money.dart';
import '../../../core/time/year_month.dart';
import '../../../data/providers.dart';
import '../../../data/repositories/budget_repository.dart';
import '../../../shared/widgets/common.dart';
import '../../split/domain/split.dart';
import '../domain/models.dart';
import '../domain/schedule.dart';

Future<void> openPositionEditor(BuildContext context, BudgetData data, Position? position) {
  return Navigator.of(context).push(MaterialPageRoute<void>(
    fullscreenDialog: true,
    builder: (_) => PositionEditor(data: data, position: position),
  ));
}

class PositionEditor extends ConsumerStatefulWidget {
  const PositionEditor({super.key, required this.data, this.position});

  final BudgetData data;
  final Position? position;

  @override
  ConsumerState<PositionEditor> createState() => _PositionEditorState();
}

class _PositionEditorState extends ConsumerState<PositionEditor> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _name;
  late final TextEditingController _amount;
  String? _categoryId;
  late String _payerId;
  late IntervalType _interval;
  late YearMonth _start;
  YearMonth? _end;
  late Set<int> _customMonths;
  late SplitType _splitType;
  late bool _smooth;
  late List<AmountChange> _changes;

  /// Eingaben je Person für Prozent/Festbetrag, Auswahl für gleichmäßig/eine Person.
  final Map<String, TextEditingController> _shareInputs = {};
  late Set<String> _participants;
  String? _singlePerson;
  String? _error;

  List<Person> get _persons => widget.data.persons;

  bool get _derived => (widget.position?.source ?? PositionSource.manual) != PositionSource.manual &&
      (widget.position?.source ?? PositionSource.manual) != PositionSource.gifts;

  @override
  void initState() {
    super.initState();
    final p = widget.position;
    _name = TextEditingController(text: p?.name ?? '');
    _amount = TextEditingController(text: p == null ? '' : moneyInputText(p.baseAmount));
    _categoryId = p?.categoryId;
    _payerId = p?.payerId ?? widget.data.selfPersonId ?? _persons.first.id;
    _interval = p?.schedule.type ?? IntervalType.monthly;
    _start = p?.schedule.start ?? YearMonth.fromDate(DateTime.now());
    _end = p?.schedule.end;
    _customMonths = {...?p?.schedule.customMonths};
    _splitType = p?.split.type ?? SplitType.single;
    _smooth = p?.smoothSplit ?? false;
    _changes = [...?p?.amountChanges];
    final shares = p?.split.shares ?? const <String, int>{};
    _participants = _splitType == SplitType.equal && shares.isNotEmpty
        ? shares.keys.toSet()
        : {for (final person in _persons) person.id};
    _singlePerson = _splitType == SplitType.single && shares.isNotEmpty ? shares.keys.first : null;
    for (final person in _persons) {
      final value = shares[person.id];
      final text = switch (_splitType) {
        SplitType.percent when value != null => Money(value).format(withSymbol: false),
        SplitType.fixed when value != null => Money(value).format(withSymbol: false),
        _ => '',
      };
      _shareInputs[person.id] = TextEditingController(text: text);
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _amount.dispose();
    for (final c in _shareInputs.values) {
      c.dispose();
    }
    super.dispose();
  }

  SplitRule? _buildSplit() {
    switch (_splitType) {
      case SplitType.single:
        return SplitRule(type: SplitType.single, shares: {(_singlePerson ?? _payerId): 0});
      case SplitType.equal:
        return SplitRule(type: SplitType.equal, shares: {for (final id in _participants) id: 0});
      case SplitType.percent:
      case SplitType.fixed:
        final shares = <String, int>{};
        for (final entry in _shareInputs.entries) {
          final text = entry.value.text.trim();
          if (text.isEmpty) continue;
          // Prozent wird wie ein Betrag mit 2 Nachkommastellen gelesen: 33,33 -> 3333 Basispunkte.
          final parsed = Money.tryParse(text);
          if (parsed == null) return null;
          shares[entry.key] = parsed.cents;
        }
        return SplitRule(type: _splitType, shares: shares);
    }
  }

  Future<void> _save() async {
    setState(() => _error = null);
    if (!_formKey.currentState!.validate()) return;
    final split = _buildSplit();
    if (split == null) {
      setState(() => _error = 'Ungültige Eingabe bei der Aufteilung.');
      return;
    }
    final splitError = validateSplit(split, widget.data.personIds);
    if (splitError != null) {
      setState(() => _error = splitError);
      return;
    }
    if (_interval == IntervalType.custom && _customMonths.isEmpty) {
      setState(() => _error = 'Bitte mindestens einen Monat wählen.');
      return;
    }
    final end = _end;
    if (end != null && end < _start) {
      setState(() => _error = 'Ende liegt vor dem Start.');
      return;
    }
    final source = widget.position?.source ?? PositionSource.manual;
    await ref.read(budgetRepositoryProvider).savePosition(
        PositionDraft(
          id: widget.position?.id,
          name: _name.text,
          categoryId: _categoryId,
          payerId: _payerId,
          intervalType: _interval,
          start: _start,
          end: _end,
          customMonths: _customMonths,
          baseAmount: Money.tryParse(_amount.text) ?? widget.position!.baseAmount,
          split: split,
          smoothSplit: _smooth && (_interval == IntervalType.quarterly || _interval == IntervalType.yearly),
          amountChanges: _changes,
        ),
        source: source);
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _delete() async {
    final position = widget.position;
    if (position == null) return;
    final ok = await confirm(context, 'Position löschen?',
        '„${position.name}“ inklusive Monatswerten und Notizen löschen?');
    if (!ok) return;
    await ref.read(budgetRepositoryProvider).deletePosition(position.id);
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _addChange() async {
    final month = await pickMonth(context, _start.addMonths(1));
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
              if (formKey.currentState!.validate()) {
                Navigator.of(context).pop(Money.tryParse(controller.text));
              }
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

  @override
  Widget build(BuildContext context) {
    final isNew = widget.position == null;
    final canSmooth = _interval == IntervalType.quarterly || _interval == IntervalType.yearly;
    return Scaffold(
      appBar: AppBar(
        title: Text(isNew ? 'Neue Position' : 'Position bearbeiten'),
        actions: [
          if (!isNew && !_derived)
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
            DropdownButtonFormField<String?>(
              initialValue: widget.data.categoryById(_categoryId)?.id,
              decoration: const InputDecoration(labelText: 'Kategorie'),
              items: [
                const DropdownMenuItem<String?>(value: null, child: Text('Ohne Kategorie')),
                for (final c in widget.data.categories)
                  DropdownMenuItem<String?>(value: c.id, child: Text(c.name)),
              ],
              onChanged: (v) => setState(() => _categoryId = v),
            ),
            const SizedBox(height: 12),
            if (_derived)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Text(
                  widget.position!.source == PositionSource.debt
                      ? 'Betrag und Rhythmus kommen aus dem Tilgungsplan (Bereich „Schulden“). '
                          'Hier nur Name, Kategorie, Zahler und Aufteilung.'
                      : 'Betrag und Rhythmus kommen aus den Sparphasen (Bereich „Sparen“). '
                          'Hier nur Name, Kategorie, Zahler und Aufteilung.',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              )
            else ...[
              MoneyField(controller: _amount, label: 'Betrag (Grundregel)', allowNegative: true),
              const SizedBox(height: 12),
            ],
            DropdownButtonFormField<String>(
              initialValue: widget.data.personById(_payerId)?.id,
              decoration: const InputDecoration(labelText: 'Zahler (von wessen Konto)'),
              items: [
                for (final p in _persons) DropdownMenuItem(value: p.id, child: Text(p.name)),
              ],
              validator: (v) => v == null ? 'Bitte Zahler wählen' : null,
              onChanged: (v) => setState(() => _payerId = v ?? _payerId),
            ),
            if (!_derived) ...[
            const SizedBox(height: 24),
            Text('Intervall', style: Theme.of(context).textTheme.titleSmall),
            const SizedBox(height: 8),
            DropdownButtonFormField<IntervalType>(
              initialValue: _interval,
              decoration: const InputDecoration(labelText: 'Rhythmus'),
              items: [
                for (final t in IntervalType.values) DropdownMenuItem(value: t, child: Text(t.label)),
              ],
              onChanged: (v) => setState(() => _interval = v ?? _interval),
            ),
            const SizedBox(height: 12),
            MonthField(
              label: switch (_interval) {
                IntervalType.once => 'Monat',
                IntervalType.quarterly || IntervalType.yearly => 'Erster Fälligkeitsmonat',
                _ => 'Ab',
              },
              value: _start,
              onChanged: (v) => setState(() => _start = v ?? _start),
            ),
            if (_interval != IntervalType.once) ...[
              const SizedBox(height: 12),
              MonthField(
                label: 'Bis (optional)',
                value: _end,
                nullable: true,
                emptyText: 'unbegrenzt',
                fallback: _start,
                onChanged: (v) => setState(() => _end = v),
              ),
            ],
            if (_interval == IntervalType.custom) ...[
              const SizedBox(height: 12),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (var m = 1; m <= 12; m++)
                    FilterChip(
                      label: Text(YearMonth.shortNames[m - 1]),
                      selected: _customMonths.contains(m),
                      onSelected: (on) => setState(() {
                        on ? _customMonths.add(m) : _customMonths.remove(m);
                      }),
                    ),
                ],
              ),
            ],
            ],
            const SizedBox(height: 24),
            Text('Aufteilung', style: Theme.of(context).textTheme.titleSmall),
            const SizedBox(height: 8),
            DropdownButtonFormField<SplitType>(
              initialValue: _splitType,
              decoration: const InputDecoration(labelText: 'Wer trägt die Kosten?'),
              items: [
                for (final t in SplitType.values) DropdownMenuItem(value: t, child: Text(t.label)),
              ],
              onChanged: (v) => setState(() => _splitType = v ?? _splitType),
            ),
            const SizedBox(height: 12),
            ..._splitInputs(),
            if (canSmooth && _persons.length > 1)
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                value: _smooth,
                onChanged: (v) => setState(() => _smooth = v),
                title: const Text('Abrechnung monatlich glätten'),
                subtitle: const Text(
                    'Bei der Verrechnung zwischen den Personen wird der Anteil gleichmäßig '
                    'auf die Monate der Periode verteilt. Das Budget belastet weiter den Fälligkeitsmonat.'),
              ),
            if (!_derived) ...[
            const SizedBox(height: 24),
            Row(
              children: [
                Text('Betragsänderungen', style: Theme.of(context).textTheme.titleSmall),
                const Spacer(),
                TextButton.icon(onPressed: _addChange, icon: const Icon(Icons.add), label: const Text('Ab Monat')),
              ],
            ),
            if (_changes.isEmpty) const Text('Keine.'),
            for (final change in _changes)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text('ab ${change.from.longLabel}'),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(change.amount.format()),
                    IconButton(
                      tooltip: 'Entfernen',
                      icon: const Icon(Icons.delete_outline),
                      onPressed: () => setState(() => _changes = [..._changes]..remove(change)),
                    ),
                  ],
                ),
              ),
            ],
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

  List<Widget> _splitInputs() {
    switch (_splitType) {
      case SplitType.single:
        return [
          DropdownButtonFormField<String>(
            initialValue: widget.data.personById(_singlePerson ?? _payerId)?.id,
            decoration: const InputDecoration(labelText: 'Trägt 100 %'),
            items: [for (final p in _persons) DropdownMenuItem(value: p.id, child: Text(p.name))],
            onChanged: (v) => setState(() => _singlePerson = v),
          ),
        ];
      case SplitType.equal:
        return [
          Wrap(
            spacing: 8,
            children: [
              for (final p in _persons)
                FilterChip(
                  label: Text(p.name),
                  selected: _participants.contains(p.id),
                  onSelected: (on) => setState(() {
                    on ? _participants.add(p.id) : _participants.remove(p.id);
                  }),
                ),
            ],
          ),
        ];
      case SplitType.percent:
      case SplitType.fixed:
        final percent = _splitType == SplitType.percent;
        return [
          for (final p in _persons)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: TextField(
                controller: _shareInputs[p.id],
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: InputDecoration(labelText: p.name, suffixText: percent ? '%' : '€'),
              ),
            ),
          Text(
            percent
                ? 'Summe muss 100 % ergeben. Rest-Cent gehen an die in den Einstellungen festgelegte Person.'
                : 'Differenz zum Gesamtbetrag geht an die Rest-Cent-Person.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ];
    }
  }
}
