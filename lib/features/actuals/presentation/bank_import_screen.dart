import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/csv/csv.dart';
import '../../../data/providers.dart';
import '../../../shared/widgets/common.dart';
import '../domain/bank_import.dart';

/// CSV-Import von Kontoumsätzen mit Spalten-Mapping und Duplikaterkennung.
class BankImportScreen extends ConsumerStatefulWidget {
  const BankImportScreen({super.key});

  @override
  ConsumerState<BankImportScreen> createState() => _BankImportScreenState();
}

class _BankImportScreenState extends ConsumerState<BankImportScreen> {
  List<List<String>>? _rows;
  String? _fileName;
  CsvMapping? _mapping;
  List<CsvMapping> _saved = [];
  String? _categoryId;
  bool _busy = false;
  final _mappingName = TextEditingController();

  @override
  void initState() {
    super.initState();
    ref.read(budgetRepositoryProvider).loadCsvMappings().then((list) {
      if (mounted) setState(() => _saved = list);
    });
  }

  @override
  void dispose() {
    _mappingName.dispose();
    super.dispose();
  }

  Future<void> _pick() async {
    final file = await FilePicker.pickFile();
    if (file == null) return;
    final bytes = await file.readAsBytes();
    final text = decodeText(bytes);
    final delimiter = detectDelimiter(text);
    final rows = parseCsv(text, delimiter: delimiter);
    if (!mounted) return;
    var mapping = guessMapping(rows, delimiter);
    // Gespeichertes Mapping mit passender Kopfzeile bevorzugen.
    for (final saved in _saved) {
      if (saved.delimiter == delimiter &&
          saved.headerRow < rows.length &&
          saved.amountColumn < rows[saved.headerRow].length &&
          saved.dateColumn < rows[saved.headerRow].length &&
          applyMapping(rows, saved).transactions.isNotEmpty) {
        mapping = saved;
        break;
      }
    }
    setState(() {
      _rows = rows;
      _fileName = file.name;
      _mapping = mapping;
      _mappingName.text = mapping.name;
    });
  }

  Future<void> _import() async {
    final rows = _rows;
    final mapping = _mapping;
    if (rows == null || mapping == null) return;
    setState(() => _busy = true);
    final repo = ref.read(budgetRepositoryProvider);
    final selfId = switch (ref.read(budgetDataProvider)) {
      AsyncData(:final value) => value.selfPersonId,
      _ => null,
    };
    final named = mapping.copyWith(name: _mappingName.text.trim().isEmpty ? 'Bank' : _mappingName.text.trim());
    await repo.saveCsvMapping(named);
    final result = await repo.importActuals(
      applyMapping(rows, named).transactions,
      personId: selfId,
      categoryId: _categoryId,
    );
    if (!mounted) return;
    setState(() => _busy = false);
    showMessage(context, '${result.imported} Buchungen importiert, ${result.duplicates} Duplikate übersprungen.');
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final rows = _rows;
    final mapping = _mapping;
    return Scaffold(
      appBar: AppBar(title: const Text('Kontoumsätze importieren')),
      body: _busy
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                const Text(
                  'CSV-Export deiner Bank wählen (Sparkasse, DKB, ING, Volksbank, comdirect …). '
                  'Abbuchungen werden als Ist-Ausgaben übernommen. Bereits importierte Buchungen werden erkannt.',
                ),
                const SizedBox(height: 12),
                FilledButton.icon(
                  onPressed: _pick,
                  icon: const Icon(Icons.folder_open),
                  label: Text(_fileName ?? 'Datei wählen'),
                ),
                if (rows != null && mapping != null) ...[
                  const SizedBox(height: 16),
                  _MappingEditor(
                    rows: rows,
                    mapping: mapping,
                    onChanged: (m) => setState(() => _mapping = m),
                  ),
                  TextField(
                    controller: _mappingName,
                    decoration: const InputDecoration(labelText: 'Format speichern als (z. B. Sparkasse Giro)'),
                  ),
                  const SizedBox(height: 12),
                  _Preview(preview: applyMapping(rows, mapping)),
                  const SizedBox(height: 12),
                  switch (ref.watch(budgetDataProvider)) {
                    AsyncData(:final value) => DropdownButtonFormField<String?>(
                        initialValue: _categoryId,
                        decoration: const InputDecoration(labelText: 'Kategorie für alle (optional, später änderbar)'),
                        items: [
                          const DropdownMenuItem<String?>(value: null, child: Text('Ohne Kategorie')),
                          for (final c in value.categories)
                            DropdownMenuItem<String?>(value: c.id, child: Text(c.name)),
                        ],
                        onChanged: (v) => setState(() => _categoryId = v),
                      ),
                    _ => const SizedBox.shrink(),
                  },
                  const SizedBox(height: 16),
                  FilledButton(onPressed: _import, child: const Text('Importieren')),
                ],
              ],
            ),
    );
  }
}

class _MappingEditor extends StatelessWidget {
  const _MappingEditor({required this.rows, required this.mapping, required this.onChanged});
  final List<List<String>> rows;
  final CsvMapping mapping;
  final ValueChanged<CsvMapping> onChanged;

  @override
  Widget build(BuildContext context) {
    final header = mapping.headerRow < rows.length ? rows[mapping.headerRow] : const <String>[];
    String colName(int i) => header[i].trim().isEmpty ? 'Spalte ${i + 1}' : header[i].trim();
    final columns = [for (var i = 0; i < header.length; i++) DropdownMenuItem(value: i, child: Text(colName(i)))];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            const Text('Kopfzeile: '),
            IconButton(
              tooltip: 'Eine Zeile früher',
              onPressed: mapping.headerRow > 0 ? () => onChanged(mapping.copyWith(headerRow: mapping.headerRow - 1)) : null,
              icon: const Icon(Icons.remove),
            ),
            Text('Zeile ${mapping.headerRow + 1}'),
            IconButton(
              tooltip: 'Eine Zeile später',
              onPressed: mapping.headerRow < rows.length - 1
                  ? () => onChanged(mapping.copyWith(headerRow: mapping.headerRow + 1))
                  : null,
              icon: const Icon(Icons.add),
            ),
            Expanded(
              child: Text(header.take(4).join(' | '), overflow: TextOverflow.ellipsis),
            ),
          ],
        ),
        if (header.isNotEmpty) ...[
          DropdownButtonFormField<int>(
            key: ValueKey('date-${mapping.headerRow}'),
            initialValue: mapping.dateColumn < header.length ? mapping.dateColumn : 0,
            decoration: const InputDecoration(labelText: 'Datum'),
            items: columns,
            onChanged: (v) => onChanged(mapping.copyWith(dateColumn: v)),
          ),
          DropdownButtonFormField<int>(
            key: ValueKey('amount-${mapping.headerRow}'),
            initialValue: mapping.amountColumn < header.length ? mapping.amountColumn : 0,
            decoration: const InputDecoration(labelText: 'Betrag'),
            items: columns,
            onChanged: (v) => onChanged(mapping.copyWith(amountColumn: v)),
          ),
          const SizedBox(height: 8),
          const Text('Text aus Spalten:'),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (var i = 0; i < header.length; i++)
                FilterChip(
                  label: Text(colName(i)),
                  selected: mapping.textColumns.contains(i),
                  onSelected: (on) => onChanged(mapping.copyWith(
                    textColumns: on ? [...mapping.textColumns, i] : ([...mapping.textColumns]..remove(i)),
                  )),
                ),
            ],
          ),
        ],
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Gutschriften ignorieren'),
          value: mapping.ignoreIncoming,
          onChanged: (v) => onChanged(mapping.copyWith(ignoreIncoming: v)),
        ),
      ],
    );
  }
}

class _Preview extends StatelessWidget {
  const _Preview({required this.preview});
  final ImportPreview preview;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '${preview.transactions.length} Ausgaben erkannt · ${preview.incomingIgnored} Gutschriften ignoriert · '
          '${preview.skipped} Zeilen nicht lesbar',
          style: Theme.of(context).textTheme.titleSmall,
        ),
        for (final t in preview.transactions.take(15))
          ListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            title: Text(t.text.isEmpty ? '–' : t.text, maxLines: 1, overflow: TextOverflow.ellipsis),
            subtitle: Text(formatDate(t.date)),
            trailing: Text(t.amount.format()),
          ),
        if (preview.transactions.length > 15) Text('… und ${preview.transactions.length - 15} weitere'),
      ],
    );
  }
}
