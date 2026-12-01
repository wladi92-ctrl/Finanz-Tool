import 'dart:convert';

import '../../../core/csv/csv.dart';
import '../../../core/money/money.dart';
import '../../../core/time/year_month.dart';
import '../../budget/domain/budget_calculator.dart';
import '../../budget/domain/matrix.dart';
import '../../budget/domain/models.dart';

String _m(Money m) => m.format(withSymbol: false);
String _d(DateTime d) =>
    '${d.day.toString().padLeft(2, '0')}.${d.month.toString().padLeft(2, '0')}.${d.year}';
String _safe(String name) => name.replaceAll(RegExp(r'[^A-Za-z0-9ÄÖÜäöüß_-]+'), '_');

/// Alle Tabellen als CSV-Dateien (Dateiname -> Bytes).
Map<String, List<int>> buildCsvExport(BudgetData data, YearMonth from, {int months = 24}) {
  final calc = BudgetCalculator(data);
  String person(String? id) => data.personById(id)?.name ?? '';
  String category(String? id) => data.categoryById(id)?.name ?? '';
  final files = <String, String>{};

  files['positionen.csv'] = toCsv([
    ['Name', 'Kategorie', 'Quelle', 'Rhythmus', 'Start', 'Ende', 'Betrag (Grundregel)', 'Zahler', 'Aufteilung'],
    for (final p in data.positions)
      [
        p.name,
        category(p.categoryId),
        p.source.name,
        p.schedule.type.label,
        p.schedule.start.toIso(),
        p.schedule.end?.toIso() ?? '',
        _m(p.baseAmount),
        person(p.payerId),
        p.split.type.label,
      ],
  ]);

  final matrix = buildMatrix(calc, from, months);
  files['monatsmatrix.csv'] = toCsv([
    ['Position', 'Kategorie', for (final m in matrix.months) m.toIso()],
    for (final g in matrix.groups)
      for (final r in g.rows)
        [
          r.position.name,
          g.category?.name ?? '',
          for (final c in r.cells) '${_m(c.amount)}${c.isOverride ? ' *' : ''}',
        ],
    ['Einkommen', '', for (final s in matrix.summaries) _m(s.income)],
    ['Entnahmen aus Sparen', '', for (final s in matrix.summaries) _m(s.savingsFunding)],
    ['Ausgaben', '', for (final s in matrix.summaries) _m(s.expenses)],
    ['Frei verfügbar', '', for (final s in matrix.summaries) _m(s.free)],
  ]);

  files['einkommen.csv'] = toCsv([
    ['Person', 'Bezeichnung', 'Betrag', 'Ab', 'Bis', 'Änderungen'],
    for (final i in data.incomes)
      [
        person(i.personId),
        i.name,
        _m(i.amount),
        i.from.toIso(),
        i.to?.toIso() ?? '',
        i.changes.map((c) => '${c.from.toIso()}: ${_m(c.amount)}').join(', '),
      ],
  ]);

  files['sonderzahlungen.csv'] = toCsv([
    ['Person', 'Bezeichnung', 'Monat', 'Betrag'],
    for (final s in data.specialPayments) [person(s.personId), s.label, s.month.toIso(), _m(s.amount)],
  ]);

  files['schulden.csv'] = toCsv([
    ['Name', 'Betrag vor 1. Rate', 'Erste Rate', 'Rate', 'Zins p. a. (%)', 'Schlussrate Vertrag', 'Fälligkeit', 'Ende laut Plan', 'Zinsen gesamt'],
    for (final d in data.debts)
      [
        data.positionById(d.positionId)?.name ?? '',
        _m(d.principal),
        d.startMonth.toIso(),
        _m(d.rate),
        Money(d.interestBp).format(withSymbol: false),
        d.balloon == null ? '' : _m(d.balloon!),
        d.balloonMonth?.toIso() ?? '',
        calc.debtPlan(d).endMonth?.toIso() ?? 'nicht absehbar',
        _m(calc.debtPlan(d).totalInterest),
      ],
  ]);
  for (final d in data.debts) {
    final plan = calc.debtPlan(d);
    files['tilgungsplan_${_safe(data.positionById(d.positionId)?.name ?? d.id)}.csv'] = toCsv([
      ['Monat', 'Restschuld vorher', 'Zins', 'Rate', 'Sondertilgung', 'Schlussrate', 'Restschuld nachher', 'Pause'],
      for (final m in plan.months)
        [
          m.month.toIso(),
          _m(m.opening),
          _m(m.interest),
          _m(m.regular),
          _m(m.extra),
          _m(m.balloon),
          _m(m.closing),
          m.paused ? 'ja' : '',
        ],
    ]);
  }

  for (final pot in data.pots) {
    final plan = calc.potPlan(pot);
    files['sparplan_${_safe(pot.name)}.csv'] = toCsv([
      ['Monat', 'Saldo vorher', 'Sparrate', 'Entnahmen', 'Rendite (Schätzung)', 'Saldo nachher'],
      for (final m in plan.months)
        [m.month.toIso(), _m(m.opening), _m(m.contribution), _m(m.withdrawals), _m(m.returns), _m(m.closing)],
    ]);
  }

  files['ziele.csv'] = toCsv([
    ['Topf', 'Zielbetrag', 'Zieldatum'],
    for (final pot in data.pots)
      for (final g in pot.goals) [pot.name, _m(g.target), _d(g.date)],
  ]);

  files['ist_buchungen.csv'] = toCsv([
    ['Datum', 'Betrag', 'Kategorie', 'Person', 'Notiz'],
    for (final t in data.actuals) [_d(t.date), _m(t.amount), category(t.categoryId), person(t.personId), t.note],
  ]);

  files['ausgleich.csv'] = toCsv([
    ['Monat', 'Von', 'An', 'Betrag', 'Markiert am'],
    for (final r in data.settlements)
      [r.month.toIso(), person(r.fromPersonId), person(r.toPersonId), _m(r.amount), _d(r.settledAt)],
  ]);

  files['geschenke.csv'] = toCsv([
    ['Anlass', 'Datum', 'Budget', 'Idee', 'Status'],
    for (final g in data.gifts) [g.name, _d(g.date), _m(g.budget), g.idea, g.status.label],
  ]);

  return {for (final e in files.entries) e.key: utf8.encode(e.value)};
}
