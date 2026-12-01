import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/money/money.dart';
import '../../../core/time/year_month.dart';
import '../../../data/providers.dart';
import '../../../shared/widgets/common.dart';
import '../domain/budget_calculator.dart';
import '../domain/matrix.dart';
import '../domain/models.dart';
import 'cell_dialog.dart';

const double _rowHeight = 40;
const double _cellWidth = 104;
const double _nameWidth = 180;
const int _monthCount = 12;

class MatrixScreen extends ConsumerStatefulWidget {
  const MatrixScreen({super.key});

  @override
  ConsumerState<MatrixScreen> createState() => _MatrixScreenState();
}

class _MatrixScreenState extends ConsumerState<MatrixScreen> {
  int _offset = 0;

  @override
  Widget build(BuildContext context) {
    final today = ref.watch(todayProvider);
    final start = YearMonth.fromDate(today).addMonths(_offset);
    return Scaffold(
      appBar: AppBar(
        title: Text('Matrix ${start.shortLabel} – ${start.addMonths(_monthCount - 1).shortLabel}'),
        actions: [
          IconButton(
            tooltip: '12 Monate zurück',
            icon: const Icon(Icons.keyboard_double_arrow_left),
            onPressed: () => setState(() => _offset -= 12),
          ),
          IconButton(
            tooltip: 'Einen Monat zurück',
            icon: const Icon(Icons.chevron_left),
            onPressed: () => setState(() => _offset--),
          ),
          IconButton(
            tooltip: 'Aktueller Monat',
            icon: const Icon(Icons.today),
            onPressed: () => setState(() => _offset = 0),
          ),
          IconButton(
            tooltip: 'Einen Monat vor',
            icon: const Icon(Icons.chevron_right),
            onPressed: () => setState(() => _offset++),
          ),
          IconButton(
            tooltip: '12 Monate vor',
            icon: const Icon(Icons.keyboard_double_arrow_right),
            onPressed: () => setState(() => _offset += 12),
          ),
        ],
      ),
      body: AsyncDataView(
        value: ref.watch(budgetDataProvider),
        builder: (data) {
          if (data.positions.isEmpty) {
            return const Center(child: Text('Noch keine Positionen. Lege sie unter „Positionen“ an.'));
          }
          final matrix = buildMatrix(BudgetCalculator(data), start, _monthCount);
          return _MatrixTable(data: data, matrix: matrix);
        },
      ),
    );
  }
}

/// Positionsspalte fixiert, Monatsspalten horizontal scrollbar.
class _MatrixTable extends StatelessWidget {
  const _MatrixTable({required this.data, required this.matrix});

  final BudgetData data;
  final BudgetMatrix matrix;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final headerStyle = theme.textTheme.labelLarge;
    final groupColor = theme.colorScheme.surfaceContainerHighest;

    final names = <Widget>[];
    final rows = <Widget>[];

    void addRow(Widget name, List<Widget> cells, {Color? background}) {
      names.add(Container(
        height: _rowHeight,
        color: background,
        alignment: Alignment.centerLeft,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        child: name,
      ));
      rows.add(Container(height: _rowHeight, color: background, child: Row(children: cells)));
    }

    Widget sumCell(Money m, {TextStyle? style, Color? color}) => Container(
          width: _cellWidth,
          color: color,
          alignment: Alignment.centerRight,
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Text(m.format(withSymbol: false), style: style),
        );

    addRow(
      Text('Position', style: headerStyle),
      [
        for (final m in matrix.months)
          Container(
            width: _cellWidth,
            alignment: Alignment.centerRight,
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Text(m.shortLabel, style: headerStyle),
          ),
      ],
    );

    for (final group in matrix.groups) {
      addRow(
        Text(group.category?.name ?? 'Ohne Kategorie',
            style: headerStyle, overflow: TextOverflow.ellipsis),
        [for (final t in group.totals) sumCell(t, style: headerStyle)],
        background: groupColor,
      );
      for (final row in group.rows) {
        addRow(
          Tooltip(
            message: row.position.name,
            child: Text(row.position.name, overflow: TextOverflow.ellipsis),
          ),
          [
            for (final cell in row.cells)
              _AmountCell(
                cell: cell,
                onTap: () => showCellDialog(context, data: data, position: row.position, cell: cell),
              ),
          ],
        );
      }
    }

    final bold = theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600);
    addRow(Text('Einkommen', style: bold), [for (final s in matrix.summaries) sumCell(s.income, style: bold)]);
    addRow(Text('Ausgaben', style: bold), [for (final s in matrix.summaries) sumCell(s.expenses, style: bold)]);
    addRow(
      Text('Frei verfügbar', style: bold),
      [
        for (final s in matrix.summaries)
          sumCell(
            s.free,
            style: bold?.copyWith(color: statusForeground(context, s.status)),
            color: statusBackground(context, s.status),
          ),
      ],
    );

    return SingleChildScrollView(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(width: _nameWidth, child: Column(children: names)),
          Container(width: 1, height: names.length * _rowHeight, color: theme.dividerColor),
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: rows),
            ),
          ),
        ],
      ),
    );
  }
}

class _AmountCell extends StatelessWidget {
  const _AmountCell({required this.cell, required this.onTap});

  final MatrixCell cell;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = cell.amount.isZero && !cell.isOverride ? '–' : cell.amount.format(withSymbol: false);
    return SizedBox(
      width: _cellWidth,
      height: _rowHeight,
      child: Material(
        color: cell.isOverride ? scheme.primaryContainer : Colors.transparent,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Row(
              children: [
                if (cell.isOverride)
                  Tooltip(
                    message: 'Überschrieben',
                    child: Icon(Icons.edit, size: 12, color: scheme.onPrimaryContainer),
                  ),
                if (cell.noteCount > 0)
                  Tooltip(
                    message: '${cell.noteCount} Notiz(en)',
                    child: Icon(Icons.sticky_note_2_outlined, size: 12, color: scheme.tertiary),
                  ),
                Expanded(
                  child: Text(
                    text,
                    textAlign: TextAlign.right,
                    style: TextStyle(
                      fontWeight: cell.isOverride ? FontWeight.w600 : null,
                      color: cell.isOverride ? scheme.onPrimaryContainer : null,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
