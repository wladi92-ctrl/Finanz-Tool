import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/money/money.dart';
import '../../core/time/year_month.dart';
import '../../features/budget/domain/budget_calculator.dart';
import '../../features/budget/domain/models.dart';

/// Zeigt Laden/Fehler und ruft [builder] mit den Daten auf.
class AsyncDataView extends StatelessWidget {
  const AsyncDataView({super.key, required this.value, required this.builder});

  final AsyncValue<BudgetData> value;
  final Widget Function(BudgetData data) builder;

  @override
  Widget build(BuildContext context) {
    return switch (value) {
      AsyncData(:final value) => builder(value),
      AsyncError(:final error) => Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Text('Fehler beim Laden: $error'),
          ),
        ),
      _ => const Center(child: CircularProgressIndicator()),
    };
  }
}

String formatDate(DateTime d) =>
    '${d.day.toString().padLeft(2, '0')}.${d.month.toString().padLeft(2, '0')}.${d.year}';

/// Farben für den Monatsstatus (hell/dunkel-tauglich).
Color? statusBackground(BuildContext context, MonthStatus status) {
  final scheme = Theme.of(context).colorScheme;
  return switch (status) {
    MonthStatus.negative => scheme.errorContainer,
    MonthStatus.tight => Colors.amber.withValues(alpha: 0.35),
    MonthStatus.ok => null,
  };
}

Color? statusForeground(BuildContext context, MonthStatus status) {
  final scheme = Theme.of(context).colorScheme;
  return switch (status) {
    MonthStatus.negative => scheme.onErrorContainer,
    _ => null,
  };
}

/// Eingabefeld für Geldbeträge im deutschen Format.
class MoneyField extends StatelessWidget {
  const MoneyField({
    super.key,
    required this.controller,
    required this.label,
    this.allowEmpty = false,
    this.allowNegative = false,
    this.autofocus = false,
    this.onSubmitted,
  });

  final TextEditingController controller;
  final String label;
  final bool allowEmpty;
  final bool allowNegative;
  final bool autofocus;
  final ValueChanged<String>? onSubmitted;

  @override
  Widget build(BuildContext context) {
    return TextFormField(
      controller: controller,
      autofocus: autofocus,
      decoration: InputDecoration(labelText: label, suffixText: '€'),
      keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
      onFieldSubmitted: onSubmitted,
      validator: (text) {
        final value = text ?? '';
        if (value.trim().isEmpty) return allowEmpty ? null : 'Bitte Betrag eingeben';
        final money = Money.tryParse(value);
        if (money == null) return 'Ungültiger Betrag';
        if (!allowNegative && money.isNegative) return 'Betrag darf nicht negativ sein';
        return null;
      },
    );
  }
}

String moneyInputText(Money? money) => money == null ? '' : money.format(withSymbol: false);

/// Monatsauswahl: Jahr blättern, Monat antippen.
Future<YearMonth?> pickMonth(BuildContext context, YearMonth initial) {
  return showDialog<YearMonth>(
    context: context,
    builder: (context) => _MonthPickerDialog(initial: initial),
  );
}

class _MonthPickerDialog extends StatefulWidget {
  const _MonthPickerDialog({required this.initial});
  final YearMonth initial;

  @override
  State<_MonthPickerDialog> createState() => _MonthPickerDialogState();
}

class _MonthPickerDialogState extends State<_MonthPickerDialog> {
  late int _year = widget.initial.year;

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Row(
        children: [
          IconButton(
            tooltip: 'Vorjahr',
            onPressed: () => setState(() => _year--),
            icon: const Icon(Icons.chevron_left),
          ),
          Expanded(child: Text('$_year', textAlign: TextAlign.center)),
          IconButton(
            tooltip: 'Folgejahr',
            onPressed: () => setState(() => _year++),
            icon: const Icon(Icons.chevron_right),
          ),
        ],
      ),
      content: SizedBox(
        width: 320,
        child: Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (var m = 1; m <= 12; m++)
              ChoiceChip(
                label: SizedBox(width: 40, child: Text(YearMonth.shortNames[m - 1], textAlign: TextAlign.center)),
                selected: widget.initial == YearMonth(_year, m),
                onSelected: (_) => Navigator.of(context).pop(YearMonth(_year, m)),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Abbrechen')),
      ],
    );
  }
}

/// Anzeige + Auswahl eines Monats, optional leerbar.
class MonthField extends StatelessWidget {
  const MonthField({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
    this.nullable = false,
    this.emptyText = 'offen',
    this.fallback,
  });

  final String label;
  final YearMonth? value;
  final ValueChanged<YearMonth?> onChanged;
  final bool nullable;
  final String emptyText;
  final YearMonth? fallback;

  @override
  Widget build(BuildContext context) {
    final current = value;
    return InputDecorator(
      decoration: InputDecoration(
        labelText: label,
        suffixIcon: nullable && current != null
            ? IconButton(
                tooltip: 'Leeren',
                icon: const Icon(Icons.clear),
                onPressed: () => onChanged(null),
              )
            : null,
      ),
      child: InkWell(
        onTap: () async {
          final picked = await pickMonth(
            context,
            current ?? fallback ?? YearMonth.fromDate(DateTime.now()),
          );
          if (picked != null) onChanged(picked);
        },
        child: Text(current?.longLabel ?? emptyText),
      ),
    );
  }
}

Future<bool> confirm(BuildContext context, String title, String message, {String ok = 'Löschen'}) async {
  final result = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: Text(message),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('Abbrechen')),
        FilledButton(onPressed: () => Navigator.of(context).pop(true), child: Text(ok)),
      ],
    ),
  );
  return result ?? false;
}

void showMessage(BuildContext context, String message) {
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
}

/// Kleine Kennzahl-Kachel.
class KeyFigure extends StatelessWidget {
  const KeyFigure({super.key, required this.label, required this.value, this.color});

  final String label;
  final Money value;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: theme.textTheme.labelMedium),
        const SizedBox(height: 4),
        Text(
          value.format(),
          style: theme.textTheme.titleLarge?.copyWith(
            color: color ?? (value.isNegative ? theme.colorScheme.error : null),
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ],
    );
  }
}

/// „3,99“ -> 399 Basispunkte. Leere Eingabe -> null.
int? parsePercentBp(String text) {
  if (text.trim().isEmpty) return null;
  final value = Money.tryParse(text.replaceAll('%', ''));
  return value?.cents;
}

String percentInputText(int? bp) => bp == null ? '' : Money(bp).format(withSymbol: false);

/// Optionales Prozentfeld mit zwei Nachkommastellen.
class PercentField extends StatelessWidget {
  const PercentField({super.key, required this.controller, required this.label});

  final TextEditingController controller;
  final String label;

  @override
  Widget build(BuildContext context) {
    return TextFormField(
      controller: controller,
      decoration: InputDecoration(labelText: label, suffixText: '%'),
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      validator: (text) {
        if ((text ?? '').trim().isEmpty) return null;
        final bp = parsePercentBp(text!);
        if (bp == null || bp < 0 || bp > 10000) return 'Ungültiger Prozentsatz';
        return null;
      },
    );
  }
}

/// Fortschrittsbalken mit Beschriftung.
class ProgressLine extends StatelessWidget {
  const ProgressLine({super.key, required this.value, required this.label});

  /// 0..1
  final double value;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: LinearProgressIndicator(value: value < 0 ? 0.0 : (value > 1 ? 1.0 : value), minHeight: 8),
        ),
        const SizedBox(height: 4),
        Text(label, style: Theme.of(context).textTheme.bodySmall),
      ],
    );
  }
}

/// Anteil a/b für Fortschrittsanzeigen (nur Darstellung, keine Geldrechnung).
double ratio(Money part, Money total) => total.cents <= 0 ? 0 : part.cents / total.cents;
