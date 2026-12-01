import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/money/money.dart';
import '../../../data/providers.dart';
import '../../../shared/widgets/common.dart';
import '../domain/matrix.dart';
import '../domain/models.dart';

/// Monatswert einer Position bearbeiten: überschreiben, zurücksetzen, Notizen.
Future<void> showCellDialog(
  BuildContext context, {
  required BudgetData data,
  required Position position,
  required MatrixCell cell,
}) {
  return showDialog<void>(
    context: context,
    builder: (context) => _CellDialog(data: data, position: position, cell: cell),
  );
}

class _CellDialog extends ConsumerStatefulWidget {
  const _CellDialog({required this.data, required this.position, required this.cell});

  final BudgetData data;
  final Position position;
  final MatrixCell cell;

  @override
  ConsumerState<_CellDialog> createState() => _CellDialogState();
}

class _CellDialogState extends ConsumerState<_CellDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _amount =
      TextEditingController(text: moneyInputText(widget.cell.amount));

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    final value = Money.tryParse(_amount.text)!;
    await ref.read(budgetRepositoryProvider).setOverride(widget.position.id, widget.cell.month, value);
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _reset() async {
    await ref.read(budgetRepositoryProvider).clearOverride(widget.position.id, widget.cell.month);
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _addNote() async {
    final result = await showDialog<_NoteInput>(
      context: context,
      builder: (context) => const _NoteDialog(),
    );
    if (result == null) return;
    await ref.read(budgetRepositoryProvider).saveNote(
          positionId: widget.position.id,
          month: widget.cell.month,
          body: result.body,
          dueDate: result.dueDate,
          reminder: result.dueDate != null,
        );
  }

  @override
  Widget build(BuildContext context) {
    final month = widget.cell.month;
    final rule = widget.cell.ruleAmount;
    final due = !rule.isZero || widget.cell.isDue;
    final source = widget.position.source;
    // Notizen live aus dem Provider, damit neue sofort erscheinen.
    final allNotes = switch (ref.watch(budgetDataProvider)) {
      AsyncData(:final value) => value.notes,
      _ => widget.data.notes,
    };
    final notes =
        allNotes.where((n) => n.positionId == widget.position.id && n.month == month).toList();

    return AlertDialog(
      title: Text('${widget.position.name} · ${month.longLabel}'),
      content: SizedBox(
        width: 420,
        child: Form(
          key: _formKey,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(due
                    ? 'Grundregel: ${rule.format()}'
                    : 'Grundregel: in diesem Monat nicht fällig'),
                if (source == PositionSource.debt)
                  const Text('Tilgungsrate: Wert wird in den Tilgungsplan übernommen, 0 = Pause. '
                      'Mehr als die Restschuld wird nie geplant.'),
                if (source == PositionSource.savings)
                  const Text('Sparrate: Wert gilt direkt im Sparplan dieses Topfs.'),
                if (widget.cell.isOverride)
                  const Padding(
                    padding: EdgeInsets.only(top: 4),
                    child: Text('Dieser Monat ist überschrieben.'),
                  ),
                const SizedBox(height: 12),
                MoneyField(
                  controller: _amount,
                  label: 'Betrag in diesem Monat',
                  autofocus: true,
                  allowNegative: true,
                  onSubmitted: (_) => _save(),
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Text('Notizen', style: Theme.of(context).textTheme.titleSmall),
                    const Spacer(),
                    TextButton.icon(
                      onPressed: _addNote,
                      icon: const Icon(Icons.add),
                      label: const Text('Notiz'),
                    ),
                  ],
                ),
                if (notes.isEmpty) const Text('Keine Notizen.'),
                for (final note in notes)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    leading: note.reminder
                        ? Checkbox(
                            value: note.done,
                            onChanged: (v) =>
                                ref.read(budgetRepositoryProvider).setNoteDone(note.id, v ?? false),
                          )
                        : const Icon(Icons.sticky_note_2_outlined),
                    title: Text(note.body),
                    subtitle: note.dueDate == null ? null : Text('Fällig ${formatDate(note.dueDate!)}'),
                    trailing: IconButton(
                      tooltip: 'Notiz löschen',
                      icon: const Icon(Icons.delete_outline),
                      onPressed: () => ref.read(budgetRepositoryProvider).deleteNote(note.id),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
      actions: [
        if (widget.cell.isOverride)
          TextButton(onPressed: _reset, child: const Text('Auf Grundregel zurücksetzen')),
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Abbrechen')),
        FilledButton(onPressed: _save, child: const Text('Überschreiben')),
      ],
    );
  }
}

class _NoteInput {
  const _NoteInput(this.body, this.dueDate);
  final String body;
  final DateTime? dueDate;
}

class _NoteDialog extends StatefulWidget {
  const _NoteDialog();

  @override
  State<_NoteDialog> createState() => _NoteDialogState();
}

class _NoteDialogState extends State<_NoteDialog> {
  final _text = TextEditingController();
  DateTime? _due;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Notiz'),
      content: SizedBox(
        width: 360,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: _text,
              autofocus: true,
              maxLines: 3,
              decoration: const InputDecoration(labelText: 'Text'),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: Text(_due == null ? 'Keine Erinnerung' : 'Erinnerung am ${formatDate(_due!)}'),
                ),
                TextButton(
                  onPressed: () async {
                    final now = DateTime.now();
                    final picked = await showDatePicker(
                      context: context,
                      firstDate: DateTime(now.year - 5),
                      lastDate: DateTime(now.year + 30),
                      initialDate: _due ?? now,
                    );
                    if (!mounted || picked == null) return;
                    setState(() => _due = picked);
                  },
                  child: const Text('Datum'),
                ),
                if (_due != null)
                  IconButton(
                    tooltip: 'Erinnerung entfernen',
                    onPressed: () => setState(() => _due = null),
                    icon: const Icon(Icons.clear),
                  ),
              ],
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Abbrechen')),
        FilledButton(
          onPressed: () {
            if (_text.text.trim().isEmpty) return;
            Navigator.of(context).pop(_NoteInput(_text.text.trim(), _due));
          },
          child: const Text('Speichern'),
        ),
      ],
    );
  }
}
