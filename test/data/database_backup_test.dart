import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:finanztool/core/crypto/backup_crypto.dart';
import 'package:finanztool/core/money/money.dart';
import 'package:finanztool/core/time/year_month.dart';
import 'package:finanztool/data/backup/backup_service.dart';
import 'package:finanztool/data/db/database.dart';
import 'package:finanztool/data/repositories/budget_repository.dart';
import 'package:finanztool/features/budget/domain/models.dart';
import 'package:finanztool/features/budget/domain/schedule.dart';
import 'package:finanztool/features/actuals/domain/bank_import.dart';
import 'package:finanztool/features/budget/domain/budget_calculator.dart';
import 'package:finanztool/features/debts/domain/debt.dart';
import 'package:finanztool/features/demo/demo_data.dart';
import 'package:finanztool/features/savings/domain/savings.dart';
import 'package:finanztool/features/split/domain/settlement_record.dart';
import 'package:flutter_test/flutter_test.dart';

/// Schnelle KDF-Parameter nur für Tests.
const _testKdf = KdfParams(memoryKiB: 64, iterations: 1, parallelism: 1);

AppDatabase _memoryDb() => AppDatabase(NativeDatabase.memory());

Future<void> _fill(BudgetRepository repo) async {
  await repo.ensureDefaultCategories();
  final a = await repo.savePerson(name: 'Test A');
  final b = await repo.savePerson(name: 'Test B');
  await repo.setSetting(SettingKeys.selfPersonId, a);
  final p = await repo.savePosition(PositionDraft(
    name: 'Testmiete',
    categoryId: null,
    payerId: a,
    intervalType: IntervalType.monthly,
    start: const YearMonth(2027, 1),
    baseAmount: const Money(80000),
    split: SplitRule(type: SplitType.percent, shares: {a: 3333, b: 6667}),
  ));
  await repo.setOverride(p, const YearMonth(2027, 4), const Money(81234));
  await repo.saveIncome(IncomeDraft(
    personId: a,
    name: 'Gehalt',
    amount: const Money(250000),
    from: const YearMonth(2027, 1),
  ));
  await repo.saveNote(positionId: p, month: const YearMonth(2027, 4), body: 'Nachzahlung', reminder: true,
      dueDate: DateTime(2027, 4, 10));
  // Ein gelöschter Datensatz muss mit übertragen werden.
  final gone = await repo.saveCategory(name: 'Weg');
  await repo.deleteCategory(gone);
}

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  group('Schema v1', () {
    test('legt alle Tabellen an', () async {
      final db = _memoryDb();
      addTearDown(db.close);
      final rows = await db
          .customSelect("SELECT name FROM sqlite_master WHERE type = 'table' AND name NOT LIKE 'sqlite_%'")
          .get();
      final names = rows.map((r) => r.read<String>('name')).toSet();
      expect(names, containsAll(db.syncTableNames));
      expect(db.syncTableNames.length, 22);
      final version = await db.customSelect('PRAGMA user_version').getSingle();
      expect(version.data.values.first, AppDatabase.currentSchemaVersion);
    });
  });

  group('Repository', () {
    test('Override setzen und zurücksetzen', () async {
      final db = _memoryDb();
      addTearDown(db.close);
      final repo = BudgetRepository(db);
      final a = await repo.savePerson(name: 'A');
      final p = await repo.savePosition(PositionDraft(
        name: 'X',
        categoryId: null,
        payerId: a,
        intervalType: IntervalType.monthly,
        start: const YearMonth(2027, 1),
        baseAmount: const Money(1000),
        split: SplitRule(type: SplitType.single, shares: {a: 0}),
      ));
      await repo.setOverride(p, const YearMonth(2027, 2), const Money(1500));
      await repo.setOverride(p, const YearMonth(2027, 2), const Money(1600));
      var data = await repo.load();
      expect(data.positions.single.overrides, {const YearMonth(2027, 2): const Money(1600)});
      await repo.clearOverride(p, const YearMonth(2027, 2));
      data = await repo.load();
      expect(data.positions.single.overrides, isEmpty);
    });

    test('Schulden, Spartöpfe und Ausgleich speichern und laden', () async {
      final db = _memoryDb();
      addTearDown(db.close);
      final repo = BudgetRepository(db);
      final a = await repo.savePerson(name: 'A');
      final b = await repo.savePerson(name: 'B');
      final debtId = await repo.saveDebt(DebtDraft(
        name: 'Kredit',
        categoryId: null,
        payerId: a,
        split: SplitRule(type: SplitType.single, shares: {a: 0}),
        principal: const Money(100000),
        startMonth: const YearMonth(2027, 1),
        rate: const Money(10000),
        interestBp: 300,
        balloon: const Money(20000),
        balloonMonth: const YearMonth(2027, 9),
      ));
      await repo.addDebtEvent(debtId, DebtEventType.extraPayment, const YearMonth(2027, 2), const Money(5000));
      final potId = await repo.savePot(PotDraft(
        name: 'Topf',
        categoryId: null,
        payerId: a,
        split: SplitRule(type: SplitType.percent, shares: {a: 6000, b: 4000}),
        startBalance: const Money(50000),
        startMonth: const YearMonth(2027, 1),
        phases: const [SavingsPhase(id: 'x', from: YearMonth(2027, 1), rate: Money(10000))],
      ));
      await repo.saveWithdrawal(potId: potId, date: DateTime(2027, 9, 1), amount: const Money(1), debtId: debtId);
      await repo.saveGoal(potId: potId, target: const Money(100000), date: DateTime(2027, 12, 1));

      var data = await repo.load();
      expect(data.debts.single.events.single.amount, const Money(5000));
      expect(data.positions.where((p) => p.source == PositionSource.debt), hasLength(1));
      expect(data.pots.single.phases.single.rate, const Money(10000));
      expect(data.pots.single.withdrawals.single.debtId, debtId);
      expect(data.pots.single.goals, hasLength(1));

      final calc = BudgetCalculator(data);
      final settlement = calc.settlementFor(const YearMonth(2027, 1));
      expect(settlement.state, SettlementState.open);
      await repo.markSettled(const YearMonth(2027, 1), [
        for (final t in settlement.transfers) (from: t.fromPersonId, to: t.toPersonId, amount: t.amount),
      ]);
      data = await repo.load();
      expect(BudgetCalculator(data).settlementFor(const YearMonth(2027, 1)).state, SettlementState.settled);

      // Änderung nach dem Ausgleich wird erkannt.
      final potPosition = data.pots.single.positionId;
      await repo.setOverride(potPosition, const YearMonth(2027, 1), const Money(20000));
      data = await repo.load();
      expect(BudgetCalculator(data).settlementFor(const YearMonth(2027, 1)).state, SettlementState.changed);

      await repo.deleteDebt(data.debts.single);
      data = await repo.load();
      expect(data.debts, isEmpty);
      expect(data.pots.single.withdrawals.single.debtId, isNull);
    });

    test('Kontoumsatz-Import erkennt Duplikate auch beim zweiten Import', () async {
      final db = _memoryDb();
      addTearDown(db.close);
      final repo = BudgetRepository(db);
      final txs = [
        ParsedTransaction(date: DateTime(2027, 1, 2), amount: const Money(350), text: 'Bäcker', hash: 'h1'),
        ParsedTransaction(date: DateTime(2027, 1, 2), amount: const Money(350), text: 'Bäcker', hash: 'h2'),
      ];
      final first = await repo.importActuals(txs);
      expect(first.imported, 2);
      final second = await repo.importActuals([
        ...txs,
        ParsedTransaction(date: DateTime(2027, 1, 3), amount: const Money(100), text: 'Neu', hash: 'h3'),
      ]);
      expect(second.imported, 1);
      expect(second.duplicates, 2);
      expect((await repo.load()).actuals, hasLength(3));
      await repo.saveCsvMapping(const CsvMapping(
        name: 'Testbank',
        delimiter: ';',
        headerRow: 0,
        dateColumn: 0,
        amountColumn: 1,
      ));
      expect((await repo.loadCsvMappings()).single.name, 'Testbank');
    });

    test('Demo-Daten laden und rückstandslos löschen', () async {
      final db = _memoryDb();
      addTearDown(db.close);
      final repo = BudgetRepository(db);
      await DemoData(repo).load(DateTime(2027, 3, 15));
      var data = await repo.load();
      expect(data.hasDemoData, isTrue);
      expect(data.persons, hasLength(2));
      expect(data.positions, isNotEmpty);
      await repo.deleteDemoData();
      data = await repo.load();
      expect(data.hasDemoData, isFalse);
      expect(data.persons, isEmpty);
      for (final table in db.syncTableNames) {
        final count = await db.customSelect('SELECT COUNT(*) AS c FROM $table').getSingle();
        expect(count.read<int>('c'), 0, reason: table);
      }
    });
  });

  group('Backup', () {
    test('Export -> Import auf anderem Gerät ergibt identische Daten', () async {
      final source = _memoryDb();
      final target = _memoryDb();
      addTearDown(source.close);
      addTearDown(target.close);
      await _fill(BudgetRepository(source));

      final bytes = await BackupService(source, kdf: _testKdf).export('geheim123');
      final result = await BackupService(target, kdf: _testKdf).import(bytes, 'geheim123');
      expect(result.inserted, greaterThan(0));

      final a = await BackupService(source).dumpTables();
      final b = await BackupService(target).dumpTables();
      expect(b, equals(a));

      // Erneuter Import ändert nichts.
      final again = await BackupService(target, kdf: _testKdf).import(bytes, 'geheim123');
      expect(again.inserted, 0);
      expect(again.updated, 0);
    });

    test('Falsches Passwort: klare Fehlermeldung, kein Teilimport', () async {
      final source = _memoryDb();
      final target = _memoryDb();
      addTearDown(source.close);
      addTearDown(target.close);
      await _fill(BudgetRepository(source));
      final bytes = await BackupService(source, kdf: _testKdf).export('richtig123');

      await expectLater(
        BackupService(target, kdf: _testKdf).import(bytes, 'falsch'),
        throwsA(isA<WrongPasswordException>()),
      );
      final dump = await BackupService(target).dumpTables();
      expect(dump.values.every((rows) => rows.isEmpty), isTrue);
    });

    test('Zusammenführen: neuere Änderung gewinnt', () async {
      final db = _memoryDb();
      addTearDown(db.close);
      final service = BackupService(db);
      Map<String, Object?> person(String name, int updated) => {
            'id': 'p-1',
            'created_at': 1,
            'updated_at': updated,
            'deleted_at': null,
            'is_demo': false,
            'name': name,
            'sort_order': 0,
          };
      await service.merge({'persons': [person('Alt', 10)]});
      await service.merge({'persons': [person('Neu', 20)]});
      await service.merge({'persons': [person('Älter', 15)]});
      final data = await BudgetRepository(db).load();
      expect(data.persons.single.name, 'Neu');
    });

    test('Manipulierte Datei wird abgelehnt', () async {
      final db = _memoryDb();
      addTearDown(db.close);
      final bytes = await BackupService(db, kdf: _testKdf).export('geheim123');
      final tampered = List<int>.of(bytes);
      // Ein Zeichen im Base64-Chiffrat verändern.
      final text = String.fromCharCodes(tampered);
      final idx = text.indexOf('"ciphertext":"') + 20;
      tampered[idx] = tampered[idx] == 65 ? 66 : 65;
      await expectLater(
        BackupService(db, kdf: _testKdf).import(tampered, 'geheim123'),
        throwsA(anyOf(isA<WrongPasswordException>(), isA<BackupFormatException>())),
      );
    });
  });
}
