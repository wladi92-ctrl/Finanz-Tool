import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/money/money.dart';
import '../../../core/time/year_month.dart';
import '../../../data/providers.dart';
import '../../../data/repositories/budget_repository.dart';
import '../../../shared/widgets/common.dart';
import '../../budget/domain/schedule.dart';
import '../../demo/demo_data.dart';
import '../data/onboarding_service.dart';

/// Geführte Ersteinrichtung. Erscheint, solange keine Person angelegt ist.
class OnboardingScreen extends ConsumerStatefulWidget {
  const OnboardingScreen({super.key});

  @override
  ConsumerState<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends ConsumerState<OnboardingScreen> {
  static const _titles = [
    'Willkommen',
    'Personen',
    'Einkommen',
    'Fixkosten',
    'Schulden & Sparen',
    'Fertig',
  ];

  int _step = 0;
  bool _busy = false;
  final _personForm = GlobalKey<FormState>();
  final _incomeForm = GlobalKey<FormState>();
  final List<TextEditingController> _names = [TextEditingController(), TextEditingController()];
  final List<TextEditingController> _incomes = [TextEditingController(), TextEditingController()];
  int _selfIndex = 0;
  final List<OnboardingCost> _costs = [];
  final List<OnboardingDebt> _debts = [];
  final List<OnboardingPot> _pots = [];

  @override
  void dispose() {
    for (final c in [..._names, ..._incomes]) {
      c.dispose();
    }
    super.dispose();
  }

  List<String> get _personNames => [for (final c in _names) c.text.trim()];

  bool _validateStep() {
    switch (_step) {
      case 1:
        return _personForm.currentState?.validate() ?? false;
      case 2:
        return _incomeForm.currentState?.validate() ?? false;
      default:
        return true;
    }
  }

  void _next() {
    if (!_validateStep()) return;
    setState(() => _step++);
  }

  Future<void> _finish() async {
    setState(() => _busy = true);
    final today = ref.read(todayProvider);
    try {
      await OnboardingService(ref.read(budgetRepositoryProvider)).complete(OnboardingInput(
        personNames: _personNames,
        selfIndex: _selfIndex,
        incomes: [
          for (final c in _incomes) c.text.trim().isEmpty ? null : Money.tryParse(c.text),
        ],
        incomeStart: YearMonth.fromDate(today),
        costs: _costs,
        debts: _debts,
        pots: _pots,
      ));
    } catch (e) {
      if (mounted) {
        setState(() => _busy = false);
        showMessage(context, 'Speichern fehlgeschlagen: $e');
      }
    }
  }

  Future<void> _loadDemo() async {
    setState(() => _busy = true);
    try {
      await DemoData(ref.read(budgetRepositoryProvider)).load(ref.read(todayProvider));
    } catch (e) {
      if (mounted) {
        setState(() => _busy = false);
        showMessage(context, 'Demo-Daten konnten nicht geladen werden: $e');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final last = _step == _titles.length - 1;
    return Scaffold(
      appBar: AppBar(title: Text('Einrichtung · ${_titles[_step]}')),
      body: _busy
          ? const Center(child: CircularProgressIndicator())
          : Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 640),
                child: _buildStep(context),
              ),
            ),
      bottomNavigationBar: _step == 0 || _busy
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Row(
                  children: [
                    TextButton(onPressed: () => setState(() => _step--), child: const Text('Zurück')),
                    const Spacer(),
                    Text('${_step + 1}/${_titles.length}'),
                    const Spacer(),
                    FilledButton(
                      onPressed: last ? () => _finish() : _next,
                      child: Text(last ? 'Abschließen' : 'Weiter'),
                    ),
                  ],
                ),
              ),
            ),
    );
  }

  Widget _buildStep(BuildContext context) {
    return switch (_step) {
      0 => _welcome(context),
      1 => _personsStep(context),
      2 => _incomeStep(context),
      3 => _costsStep(context),
      4 => _laterStep(context),
      _ => _summaryStep(context),
    };
  }

  Widget _welcome(BuildContext context) {
    final theme = Theme.of(context);
    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        Text('Finanztool', style: theme.textTheme.headlineMedium),
        const SizedBox(height: 12),
        const Text(
          'Monatsbudget, Kostenaufteilung, Schulden und Sparplan an einem Ort. '
          'Alle Daten bleiben lokal auf diesem Gerät. Es sind keine Werte vorbelegt.',
        ),
        const SizedBox(height: 32),
        FilledButton.icon(
          onPressed: () => setState(() => _step = 1),
          icon: const Icon(Icons.arrow_forward),
          label: const Text('Einrichten'),
        ),
        const SizedBox(height: 12),
        OutlinedButton.icon(
          onPressed: _loadDemo,
          icon: const Icon(Icons.science_outlined),
          label: const Text('Mit Demo-Daten ausprobieren'),
        ),
        const SizedBox(height: 8),
        Text(
          'Demo-Daten sind erfunden, klar markiert und lassen sich jederzeit rückstandslos löschen.',
          style: theme.textTheme.bodySmall,
        ),
        const SizedBox(height: 24),
        Text(
          'Backup von einem anderen Gerät? Erst einrichten, dann unter Einstellungen importieren.',
          style: theme.textTheme.bodySmall,
        ),
      ],
    );
  }

  Widget _personsStep(BuildContext context) {
    return Form(
      key: _personForm,
      child: ListView(
        padding: const EdgeInsets.all(24),
        children: [
          const Text('Wer gehört zum Haushalt?'),
          const SizedBox(height: 12),
          for (var i = 0; i < _names.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                children: [
                  Expanded(
                    child: TextFormField(
                      controller: _names[i],
                      decoration: InputDecoration(labelText: 'Person ${i + 1}'),
                      validator: (v) => (v ?? '').trim().isEmpty ? 'Bitte Namen eingeben' : null,
                      onChanged: (_) => setState(() {}),
                    ),
                  ),
                  if (_names.length > 1)
                    IconButton(
                      tooltip: 'Entfernen',
                      icon: const Icon(Icons.remove_circle_outline),
                      onPressed: () => setState(() {
                        _names.removeAt(i);
                        _incomes.removeAt(i);
                        if (_selfIndex >= _names.length) _selfIndex = 0;
                        _costs.removeWhere((c) => c.payerIndex >= _names.length);
                        _debts.removeWhere((c) => c.payerIndex >= _names.length);
                        _pots.removeWhere((c) => c.payerIndex >= _names.length);
                      }),
                    ),
                ],
              ),
            ),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: () => setState(() {
                _names.add(TextEditingController());
                _incomes.add(TextEditingController());
              }),
              icon: const Icon(Icons.add),
              label: const Text('Person'),
            ),
          ),
          const SizedBox(height: 16),
          DropdownButtonFormField<int>(
            key: ValueKey('self-${_names.length}'),
            initialValue: _selfIndex,
            decoration: const InputDecoration(labelText: 'Das bin ich („Ich“-Perspektive)'),
            items: [
              for (var i = 0; i < _names.length; i++)
                DropdownMenuItem(
                  value: i,
                  child: Text(_names[i].text.trim().isEmpty ? 'Person ${i + 1}' : _names[i].text.trim()),
                ),
            ],
            onChanged: (v) => setState(() => _selfIndex = v ?? 0),
          ),
        ],
      ),
    );
  }

  Widget _incomeStep(BuildContext context) {
    return Form(
      key: _incomeForm,
      child: ListView(
        padding: const EdgeInsets.all(24),
        children: [
          const Text(
            'Monatliches Nettoeinkommen je Person (optional). Sonderzahlungen und '
            'Gehaltsänderungen lassen sich später unter „Einkommen“ ergänzen.',
          ),
          const SizedBox(height: 12),
          for (var i = 0; i < _names.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: MoneyField(controller: _incomes[i], label: _personNames[i], allowEmpty: true),
            ),
        ],
      ),
    );
  }

  Widget _costsStep(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        const Text('Feste Kosten erfassen (optional). Alles Weitere unter „Positionen“.'),
        const SizedBox(height: 12),
        for (final cost in _costs)
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(cost.name),
            subtitle: Text('${cost.interval.label} · zahlt ${_personNames[cost.payerIndex]} · '
                '${cost.shared ? 'gleichmäßig geteilt' : 'trägt Zahler allein'}'),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(cost.amount.format()),
                IconButton(
                  tooltip: 'Entfernen',
                  icon: const Icon(Icons.delete_outline),
                  onPressed: () => setState(() => _costs.remove(cost)),
                ),
              ],
            ),
          ),
        const SizedBox(height: 8),
        Align(
          alignment: Alignment.centerLeft,
          child: FilledButton.tonalIcon(
            onPressed: () async {
              final cost = await showDialog<OnboardingCost>(
                context: context,
                builder: (_) => _CostDialog(personNames: _personNames, today: ref.read(todayProvider)),
              );
              if (cost != null && mounted) setState(() => _costs.add(cost));
            },
            icon: const Icon(Icons.add),
            label: const Text('Fixkosten hinzufügen'),
          ),
        ),
      ],
    );
  }

  Widget _laterStep(BuildContext context) {
    final today = ref.read(todayProvider);
    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        const Text('Schulden/Kredite und Sparkonten (optional). Details wie Sondertilgungen, '
            'Sparphasen und Ziele später unter „Schulden“ bzw. „Sparen“.'),
        const SizedBox(height: 16),
        Text('Schulden', style: Theme.of(context).textTheme.titleSmall),
        for (final d in _debts)
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(d.name),
            subtitle: Text('offen ${d.open.format()} · Rate ${d.rate.format()} ab ${d.firstRate.shortLabel}'),
            trailing: IconButton(
              tooltip: 'Entfernen',
              icon: const Icon(Icons.delete_outline),
              onPressed: () => setState(() => _debts.remove(d)),
            ),
          ),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: () async {
              final debt = await showDialog<OnboardingDebt>(
                context: context,
                builder: (_) => _DebtDialog(personNames: _personNames, today: today),
              );
              if (debt != null && mounted) setState(() => _debts.add(debt));
            },
            icon: const Icon(Icons.add),
            label: const Text('Schuld hinzufügen'),
          ),
        ),
        const SizedBox(height: 16),
        Text('Sparkonten', style: Theme.of(context).textTheme.titleSmall),
        for (final p in _pots)
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(p.name),
            subtitle: Text('Stand ${p.balance.format()} · Rate ${p.rate.format()}/Monat'),
            trailing: IconButton(
              tooltip: 'Entfernen',
              icon: const Icon(Icons.delete_outline),
              onPressed: () => setState(() => _pots.remove(p)),
            ),
          ),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: () async {
              final pot = await showDialog<OnboardingPot>(
                context: context,
                builder: (_) => _PotDialog(personNames: _personNames),
              );
              if (pot != null && mounted) setState(() => _pots.add(pot));
            },
            icon: const Icon(Icons.add),
            label: const Text('Sparkonto hinzufügen'),
          ),
        ),
      ],
    );
  }

  Widget _summaryStep(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        Text('Personen: ${_personNames.join(', ')}'),
        Text('Ich: ${_personNames[_selfIndex]}'),
        const SizedBox(height: 8),
        Text('Einkommen erfasst: ${_incomes.where((c) => c.text.trim().isNotEmpty).length} von ${_names.length}'),
        Text('Fixkosten: ${_costs.length}'),
        Text('Schulden: ${_debts.length} · Sparkonten: ${_pots.length}'),
        const SizedBox(height: 16),
        const Text('Standard-Kategorien werden angelegt und lassen sich in den Einstellungen ändern.'),
      ],
    );
  }
}

class _CostDialog extends StatefulWidget {
  const _CostDialog({required this.personNames, required this.today});
  final List<String> personNames;
  final DateTime today;

  @override
  State<_CostDialog> createState() => _CostDialogState();
}

class _CostDialogState extends State<_CostDialog> {
  final _formKey = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _amount = TextEditingController();
  IntervalType _interval = IntervalType.monthly;
  late YearMonth _start = YearMonth.fromDate(widget.today);
  int _payer = 0;
  bool _shared = false;
  String _category = defaultCategoryNames.first;

  @override
  void dispose() {
    _name.dispose();
    _amount.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Fixkosten'),
      content: SizedBox(
        width: 420,
        child: Form(
          key: _formKey,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextFormField(
                  controller: _name,
                  autofocus: true,
                  decoration: const InputDecoration(labelText: 'Name'),
                  validator: (v) => (v ?? '').trim().isEmpty ? 'Bitte Namen eingeben' : null,
                ),
                const SizedBox(height: 8),
                MoneyField(controller: _amount, label: 'Betrag'),
                const SizedBox(height: 8),
                DropdownButtonFormField<String>(
                  initialValue: _category,
                  decoration: const InputDecoration(labelText: 'Kategorie'),
                  items: [for (final c in defaultCategoryNames) DropdownMenuItem(value: c, child: Text(c))],
                  onChanged: (v) => setState(() => _category = v ?? _category),
                ),
                const SizedBox(height: 8),
                DropdownButtonFormField<IntervalType>(
                  initialValue: _interval,
                  decoration: const InputDecoration(labelText: 'Rhythmus'),
                  items: [
                    for (final t in [IntervalType.monthly, IntervalType.quarterly, IntervalType.yearly])
                      DropdownMenuItem(value: t, child: Text(t.label)),
                  ],
                  onChanged: (v) => setState(() => _interval = v ?? _interval),
                ),
                if (_interval != IntervalType.monthly) ...[
                  const SizedBox(height: 8),
                  MonthField(
                    label: 'Nächster Fälligkeitsmonat',
                    value: _start,
                    onChanged: (v) => setState(() => _start = v ?? _start),
                  ),
                ],
                const SizedBox(height: 8),
                DropdownButtonFormField<int>(
                  initialValue: _payer,
                  decoration: const InputDecoration(labelText: 'Zahler (von wessen Konto)'),
                  items: [
                    for (var i = 0; i < widget.personNames.length; i++)
                      DropdownMenuItem(value: i, child: Text(widget.personNames[i])),
                  ],
                  onChanged: (v) => setState(() => _payer = v ?? 0),
                ),
                if (widget.personNames.length > 1)
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Gleichmäßig auf alle aufteilen'),
                    subtitle: const Text('Aus = trägt der Zahler allein. Genauere Regeln später unter „Positionen“.'),
                    value: _shared,
                    onChanged: (v) => setState(() => _shared = v),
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
            Navigator.of(context).pop(OnboardingCost(
              name: _name.text.trim(),
              amount: Money.tryParse(_amount.text)!,
              interval: _interval,
              start: _interval == IntervalType.monthly ? YearMonth.fromDate(widget.today) : _start,
              payerIndex: _payer,
              shared: _shared,
              categoryName: _category,
            ));
          },
          child: const Text('Hinzufügen'),
        ),
      ],
    );
  }
}

class _DebtDialog extends StatefulWidget {
  const _DebtDialog({required this.personNames, required this.today});
  final List<String> personNames;
  final DateTime today;

  @override
  State<_DebtDialog> createState() => _DebtDialogState();
}

class _DebtDialogState extends State<_DebtDialog> {
  final _formKey = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _open = TextEditingController();
  final _rate = TextEditingController();
  final _interest = TextEditingController();
  final _balloon = TextEditingController();
  late YearMonth _first = YearMonth.fromDate(widget.today);
  YearMonth? _balloonMonth;
  int _payer = 0;

  @override
  void dispose() {
    for (final c in [_name, _open, _rate, _interest, _balloon]) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Schuld / Kredit'),
      content: SizedBox(
        width: 420,
        child: Form(
          key: _formKey,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextFormField(
                  controller: _name,
                  autofocus: true,
                  decoration: const InputDecoration(labelText: 'Name'),
                  validator: (v) => (v ?? '').trim().isEmpty ? 'Bitte Namen eingeben' : null,
                ),
                MoneyField(controller: _open, label: 'Offener Betrag vor der ersten Rate'),
                MoneyField(controller: _rate, label: 'Monatsrate'),
                MonthField(
                  label: 'Erste Rate',
                  value: _first,
                  onChanged: (v) => setState(() => _first = v ?? _first),
                ),
                PercentField(controller: _interest, label: 'Sollzins p. a. (optional)'),
                MoneyField(controller: _balloon, label: 'Schlussrate (optional)', allowEmpty: true),
                MonthField(
                  label: 'Fälligkeit Schlussrate',
                  value: _balloonMonth,
                  nullable: true,
                  emptyText: 'keine',
                  fallback: _first,
                  onChanged: (v) => setState(() => _balloonMonth = v),
                ),
                DropdownButtonFormField<int>(
                  initialValue: _payer,
                  decoration: const InputDecoration(labelText: 'Zahler'),
                  items: [
                    for (var i = 0; i < widget.personNames.length; i++)
                      DropdownMenuItem(value: i, child: Text(widget.personNames[i])),
                  ],
                  onChanged: (v) => setState(() => _payer = v ?? 0),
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
            Navigator.of(context).pop(OnboardingDebt(
              name: _name.text.trim(),
              open: Money.tryParse(_open.text)!,
              rate: Money.tryParse(_rate.text)!,
              firstRate: _first,
              payerIndex: _payer,
              interestBp: parsePercentBp(_interest.text) ?? 0,
              balloon: Money.tryParse(_balloon.text),
              balloonMonth: _balloonMonth,
            ));
          },
          child: const Text('Hinzufügen'),
        ),
      ],
    );
  }
}

class _PotDialog extends StatefulWidget {
  const _PotDialog({required this.personNames});
  final List<String> personNames;

  @override
  State<_PotDialog> createState() => _PotDialogState();
}

class _PotDialogState extends State<_PotDialog> {
  final _formKey = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _balance = TextEditingController();
  final _rate = TextEditingController();
  int _payer = 0;
  bool _shared = false;

  @override
  void dispose() {
    for (final c in [_name, _balance, _rate]) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Sparkonto / Topf'),
      content: SizedBox(
        width: 420,
        child: Form(
          key: _formKey,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextFormField(
                  controller: _name,
                  autofocus: true,
                  decoration: const InputDecoration(labelText: 'Name (z. B. Rücklage, Urlaub)'),
                  validator: (v) => (v ?? '').trim().isEmpty ? 'Bitte Namen eingeben' : null,
                ),
                MoneyField(controller: _balance, label: 'Aktueller Stand'),
                MoneyField(controller: _rate, label: 'Monatliche Sparrate'),
                DropdownButtonFormField<int>(
                  initialValue: _payer,
                  decoration: const InputDecoration(labelText: 'Zahler'),
                  items: [
                    for (var i = 0; i < widget.personNames.length; i++)
                      DropdownMenuItem(value: i, child: Text(widget.personNames[i])),
                  ],
                  onChanged: (v) => setState(() => _payer = v ?? 0),
                ),
                if (widget.personNames.length > 1)
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Gemeinsam sparen (gleichmäßig)'),
                    value: _shared,
                    onChanged: (v) => setState(() => _shared = v),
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
            Navigator.of(context).pop(OnboardingPot(
              name: _name.text.trim(),
              balance: Money.tryParse(_balance.text)!,
              rate: Money.tryParse(_rate.text)!,
              payerIndex: _payer,
              shared: _shared,
            ));
          },
          child: const Text('Hinzufügen'),
        ),
      ],
    );
  }
}
