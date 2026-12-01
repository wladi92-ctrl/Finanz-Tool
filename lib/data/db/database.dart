import 'package:drift/drift.dart';

import 'tables.dart';

part 'database.g.dart';

@DriftDatabase(tables: [
  Persons,
  Categories,
  Positions,
  SplitShares,
  AmountChanges,
  MonthOverrides,
  MonthNotes,
  IncomeStreams,
  IncomeChanges,
  SpecialPayments,
  Debts,
  DebtEvents,
  SavingsPots,
  SavingsPhases,
  Withdrawals,
  SavingsGoals,
  GiftOccasions,
  Settlements,
  Scenarios,
  ScenarioDeltas,
  ActualTransactions,
  AppSettings,
])
class AppDatabase extends _$AppDatabase {
  AppDatabase(super.executor);

  /// Bei jeder Schemaänderung erhöhen und einen Schritt in [migration] ergänzen.
  static const int currentSchemaVersion = 1;

  @override
  int get schemaVersion => currentSchemaVersion;

  @override
  MigrationStrategy get migration => MigrationStrategy(
        onCreate: (m) => m.createAll(),
        onUpgrade: (m, from, to) async {
          // TODO(phase2): Migrationsschritte v1 -> v2 hier ergänzen
          // (drift_dev make-migrations + Migrationstests je Schritt).
          if (from > to) {
            throw StateError('Datenbank ist neuer als die App ($from > $to).');
          }
        },
      );

  /// Namen aller Tabellen, die gesichert und zusammengeführt werden.
  List<String> get syncTableNames => [for (final t in allTables) t.actualTableName];
}
