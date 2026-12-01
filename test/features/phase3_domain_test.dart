import 'dart:convert';

import 'package:finanztool/core/csv/csv.dart';
import 'package:finanztool/core/money/money.dart';
import 'package:finanztool/core/time/year_month.dart';
import 'package:finanztool/core/zip/zip_writer.dart';
import 'package:finanztool/features/actuals/domain/actuals.dart';
import 'package:finanztool/features/actuals/domain/bank_import.dart';
import 'package:finanztool/features/budget/domain/budget_calculator.dart';
import 'package:finanztool/features/budget/domain/models.dart';
import 'package:finanztool/features/budget/domain/schedule.dart';
import 'package:finanztool/features/gifts/domain/gifts.dart';
import 'package:finanztool/features/income/domain/income.dart';
import 'package:finanztool/features/reports/domain/csv_export.dart';
import 'package:finanztool/features/savings/domain/savings.dart';
import 'package:finanztool/features/scenarios/domain/scenario.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers.dart';

const jan = YearMonth(2027, 1);
const horizon = YearMonth(2028, 12);

BudgetData baseData({int rent = 100000, int salaryA = 300000}) => BudgetData(
      persons: const [personA, personB],
      incomes: [
        IncomeStream(id: 'ia', personId: 'a', name: 'Gehalt', amount: Money(salaryA), from: jan),
        const IncomeStream(id: 'ib', personId: 'b', name: 'Gehalt', amount: Money(200000), from: jan),
      ],
      specialPayments: const [
        SpecialPayment(id: 's', personId: 'a', month: YearMonth(2027, 11), amount: Money(150000), label: '13.'),
      ],
      positions: [
        position(id: 'miete', cents: rent),
        Position(
          id: 'spar',
          name: 'Rücklage',
          categoryId: null,
          payerId: 'a',
          schedule: const Schedule(type: IntervalType.monthly, start: jan),
          baseAmount: Money.zero,
          split: const SplitRule(type: SplitType.equal),
          source: PositionSource.savings,
        ),
      ],
      pots: const [
        SavingsPot(
          id: 'pot',
          positionId: 'spar',
          name: 'Rücklage',
          startBalance: Money.zero,
          startMonth: jan,
          phases: [SavingsPhase(id: 'f', from: jan, rate: Money(20000))],
        ),
      ],
    );

void main() {
  group('Szenarien', () {
    final elternzeit = Scenario(id: 'ez', name: 'Elternzeit', adjustments: const [
      IncomeAdjustment(id: 'x', streamId: 'ib', from: YearMonth(2027, 3), to: YearMonth(2027, 8), amount: Money(90000)),
    ]);
    final sparen = Scenario(id: 'sp', name: 'Mehr sparen', adjustments: const [
      PositionAdjustment(id: 'y', positionId: 'spar', from: YearMonth(2027, 1), amount: Money(50000)),
    ]);

    test('Abweichung wirkt nur im Szenario', () {
      final base = baseData();
      final ez = applyScenario(base, elternzeit, horizonEnd: horizon).data;
      final baseCalc = BudgetCalculator(base);
      final ezCalc = BudgetCalculator(ez);
      const may = YearMonth(2027, 5);
      expect(baseCalc.incomeOf('b', may), const Money(200000));
      expect(ezCalc.incomeOf('b', may), const Money(90000));
      expect(ezCalc.incomeOf('b', const YearMonth(2027, 2)), const Money(200000));
      expect(ezCalc.incomeOf('b', const YearMonth(2027, 9)), const Money(200000));
      // Basisdaten bleiben unverändert.
      expect(base.incomes[1].changes, isEmpty);
    });

    test('Änderung am Basisplan wirkt in allen Szenarien', () {
      final before = baseData(rent: 100000);
      final after = baseData(rent: 120000);
      for (final s in [elternzeit, sparen]) {
        final a = BudgetCalculator(applyScenario(before, s, horizonEnd: horizon).data);
        final b = BudgetCalculator(applyScenario(after, s, horizonEnd: horizon).data);
        expect(b.expenses(const YearMonth(2027, 5)) - a.expenses(const YearMonth(2027, 5)), const Money(20000),
            reason: s.name);
      }
    });

    test('höhere Sparrate im Szenario erhöht Sparsaldo, Basis bleibt', () {
      final base = baseData();
      final baseResult = evaluatePlan('Basis', base, jan, 12);
      final applied = applyScenario(base, sparen, horizonEnd: horizon);
      final result = evaluatePlan('Sparen', applied.data, jan, 12);
      expect(baseResult.savingsEnd, const Money(12 * 20000));
      expect(result.savingsEnd, const Money(12 * 50000));
      expect(result.freeTotal, baseResult.freeTotal - const Money(12 * 30000));
    });

    test('Sonderzahlung fließt komplett in den Sparplan', () {
      final base = baseData();
      final s = Scenario(id: 'st', name: '13. sparen', adjustments: const [
        SpecialToSavingsAdjustment(id: 'z', potId: 'pot'),
      ]);
      final data = applyScenario(base, s, horizonEnd: horizon).data;
      final calc = BudgetCalculator(data);
      const nov = YearMonth(2027, 11);
      expect(calc.savingsRate(data.pots.single, nov), const Money(20000 + 150000));
      final baseCalc = BudgetCalculator(base);
      // Frei verfügbar im November wie ohne Sonderzahlung, Topf um 1.500 € höher.
      expect(calc.summarize(nov).free, baseCalc.summarize(nov).free - const Money(150000));
      expect(calc.potPlan(data.pots.single, until: nov).balanceAt(nov),
          baseCalc.potPlan(base.pots.single, until: nov).balanceAt(nov) + const Money(150000));
    });

    test('verwaiste Abweichung wird ignoriert und gemeldet', () {
      final s = Scenario(id: 'o', name: 'alt', adjustments: const [
        PositionAdjustment(id: 'q', positionId: 'gibtsnicht', from: jan, amount: Money(1)),
      ]);
      final applied = applyScenario(baseData(), s, horizonEnd: horizon);
      expect(applied.orphaned, hasLength(1));
      expect(BudgetCalculator(applied.data).expenses(jan), BudgetCalculator(baseData()).expenses(jan));
    });
  });

  group('Geschenke', () {
    test('Platzhalter, mindestens Summe der Anlässe', () {
      final gifts = Position(
        id: 'g',
        name: 'Geschenke',
        categoryId: null,
        payerId: 'a',
        schedule: const Schedule(type: IntervalType.monthly, start: jan),
        baseAmount: const Money(5000),
        split: const SplitRule(type: SplitType.single, shares: {'a': 0}),
        source: PositionSource.gifts,
      );
      final calc = BudgetCalculator(BudgetData(
        persons: const [personA],
        positions: [gifts],
        gifts: [
          GiftOccasion(id: '1', positionId: 'g', name: 'X', date: DateTime(2027, 3, 3), budget: const Money(3000)),
          GiftOccasion(id: '2', positionId: 'g', name: 'Y', date: DateTime(2027, 4, 3), budget: const Money(6000)),
          GiftOccasion(id: '3', positionId: null, name: 'Z', date: DateTime(2027, 4, 9), budget: const Money(2500)),
        ],
      ));
      expect(calc.positionAmount(gifts, const YearMonth(2027, 2)), const Money(5000));
      expect(calc.positionAmount(gifts, const YearMonth(2027, 3)), const Money(5000));
      expect(calc.positionAmount(gifts, const YearMonth(2027, 4)), const Money(8500));
    });
  });

  group('Soll/Ist', () {
    test('Abweichung je Kategorie', () {
      final data = BudgetData(
        persons: const [personA],
        categories: const [Category(id: 'k1', name: 'Lebensmittel'), Category(id: 'k2', name: 'Freizeit')],
        positions: [
          Position(
            id: 'p',
            name: 'Essen',
            categoryId: 'k1',
            payerId: 'a',
            schedule: const Schedule(type: IntervalType.monthly, start: jan),
            baseAmount: const Money(50000),
            split: const SplitRule(type: SplitType.single, shares: {'a': 0}),
          ),
        ],
        actuals: [
          ActualTransaction(id: '1', date: DateTime(2027, 1, 3), amount: const Money(30000), categoryId: 'k1'),
          ActualTransaction(id: '2', date: DateTime(2027, 1, 9), amount: const Money(25000), categoryId: 'k1'),
          ActualTransaction(id: '3', date: DateTime(2027, 1, 9), amount: const Money(4000), categoryId: 'k2'),
          ActualTransaction(id: '4', date: DateTime(2027, 2, 1), amount: const Money(99999), categoryId: 'k2'),
        ],
      );
      final result = planVsActual(BudgetCalculator(data), jan);
      final food = result.rows.firstWhere((r) => r.category?.id == 'k1');
      final fun = result.rows.firstWhere((r) => r.category?.id == 'k2');
      expect(food.plan, const Money(50000));
      expect(food.actual, const Money(55000));
      expect(food.deviation, const Money(5000));
      expect(fun.plan, Money.zero);
      expect(fun.actual, const Money(4000));
      expect(result.actual, const Money(59000));
    });
  });

  group('CSV', () {
    test('Parser: Quotes, Semikolon, Umbrüche, BOM', () {
      const text = '﻿a;b;c\r\n"x;1";"Er sagte ""Hallo""";"zwei\nZeilen"\r\n\r\n';
      final rows = parseCsv(text);
      expect(rows, [
        ['a', 'b', 'c'],
        ['x;1', 'Er sagte "Hallo"', 'zwei\nZeilen'],
      ]);
    });

    test('Writer und Parser sind verlustfrei', () {
      final rows = [
        ['Name', 'Betrag'],
        ['Miete; warm', '1.234,56'],
        ['Zitat "x"', '-0,01'],
      ];
      expect(parseCsv(toCsv(rows)), rows);
    });

    test('Latin-1 wird erkannt', () {
      final bytes = latin1.encode('Empfänger;Betrag\nBäcker;-3,50\n');
      expect(decodeText(bytes), contains('Bäcker'));
    });

    test('Bankformat mit Vorspann: Mapping, Ausgaben, Duplikat-Hash', () {
      const csv = 'Kontonummer: DE00 1234;\n'
          'Zeitraum: 01.01.2027 - 31.01.2027;\n'
          '\n'
          'Buchungstag;Valutadatum;Beguenstigter/Zahlungspflichtiger;Verwendungszweck;Betrag;Waehrung\n'
          '02.01.2027;02.01.2027;Bäcker;Brötchen;-3,50;EUR\n'
          '02.01.2027;02.01.2027;Bäcker;Brötchen;-3,50;EUR\n'
          '05.01.2027;05.01.2027;Arbeitgeber;Gehalt;2.500,00;EUR\n'
          '07.01.27;07.01.2027;Supermarkt;Einkauf;-1.234,56;EUR\n'
          'Summe;;;;;\n';
      final rows = parseCsv(csv);
      final mapping = guessMapping(rows, ';');
      expect(mapping.headerRow, 2);
      expect(mapping.dateColumn, 0);
      expect(mapping.amountColumn, 4);
      expect(mapping.textColumns, containsAll([2, 3]));
      final preview = applyMapping(rows, mapping);
      expect(preview.transactions, hasLength(3));
      expect(preview.incomingIgnored, 1);
      expect(preview.skipped, 1);
      expect(preview.transactions.first.amount, const Money(350));
      expect(preview.transactions.last.amount, const Money(123456));
      expect(preview.transactions.last.date, DateTime(2027, 1, 7));
      // Zwei identische Buchungen bleiben zwei, aber stabil wiedererkennbar.
      expect(preview.transactions[0].hash, isNot(preview.transactions[1].hash));
      expect(applyMapping(rows, mapping).transactions[1].hash, preview.transactions[1].hash);
      // Mapping lässt sich speichern.
      expect(CsvMapping.fromJson(mapping.toJson())?.amountColumn, 4);
    });

    test('Export enthält alle Tabellen', () {
      final files = buildCsvExport(baseData(), jan);
      expect(files.keys, containsAll(['positionen.csv', 'monatsmatrix.csv', 'einkommen.csv', 'ist_buchungen.csv']));
      final matrix = utf8.decode(files['monatsmatrix.csv']!);
      expect(matrix, contains('Frei verfügbar'));
    });
  });

  group('ZIP', () {
    test('CRC32 und Struktur', () {
      expect(crc32(ascii.encode('123456789')), 0xCBF43926);
      final zip = buildZip({'a.csv': utf8.encode('x;y\r\n')}, timestamp: DateTime(2027, 1, 1));
      expect(zip.sublist(0, 4), [0x50, 0x4b, 0x03, 0x04]);
      expect(zip.sublist(zip.length - 22, zip.length - 18), [0x50, 0x4b, 0x05, 0x06]);
    });
  });
}
