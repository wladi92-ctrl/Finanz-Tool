import 'package:drift/drift.dart';

/// Gemeinsame Spalten aller synchronisierbaren Tabellen.
/// UUID als ID, Zeitstempel in ms seit Epoch, Soft-Delete, Demo-Kennzeichen.
mixin SyncColumns on Table {
  TextColumn get id => text()();
  IntColumn get createdAt => integer()();
  IntColumn get updatedAt => integer()();
  IntColumn get deletedAt => integer().nullable()();
  BoolColumn get isDemo => boolean().withDefault(const Constant(false))();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

// Monate werden als YearMonth.index gespeichert, Beträge in Cent.

@DataClassName('PersonRow')
class Persons extends Table with SyncColumns {
  TextColumn get name => text()();
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();
}

@DataClassName('CategoryRow')
class Categories extends Table with SyncColumns {
  TextColumn get name => text()();
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();
}

@DataClassName('PositionRow')
class Positions extends Table with SyncColumns {
  TextColumn get name => text()();
  TextColumn get categoryId => text().nullable()();
  TextColumn get payerId => text()();
  TextColumn get source => text().withDefault(const Constant('manual'))();
  TextColumn get intervalType => text()();
  IntColumn get startMonth => integer()();
  IntColumn get endMonth => integer().nullable()();
  IntColumn get customMonthsMask => integer().withDefault(const Constant(0))();
  IntColumn get baseAmountCents => integer()();
  TextColumn get splitType => text()();
  BoolColumn get smoothSplit => boolean().withDefault(const Constant(false))();
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();
}

@DataClassName('SplitShareRow')
class SplitShares extends Table with SyncColumns {
  TextColumn get positionId => text()();
  TextColumn get personId => text()();

  /// Basispunkte bei Prozent, Cent bei festem Betrag, sonst 0.
  IntColumn get shareValue => integer().withDefault(const Constant(0))();
}

@DataClassName('AmountChangeRow')
class AmountChanges extends Table with SyncColumns {
  TextColumn get positionId => text()();
  IntColumn get fromMonth => integer()();
  IntColumn get amountCents => integer()();
}

@DataClassName('MonthOverrideRow')
class MonthOverrides extends Table with SyncColumns {
  TextColumn get positionId => text()();
  IntColumn get month => integer()();
  IntColumn get amountCents => integer()();
}

@DataClassName('MonthNoteRow')
class MonthNotes extends Table with SyncColumns {
  TextColumn get positionId => text().nullable()();
  IntColumn get month => integer()();
  TextColumn get body => text()();
  IntColumn get dueDateMs => integer().nullable()();
  BoolColumn get reminder => boolean().withDefault(const Constant(false))();
  BoolColumn get done => boolean().withDefault(const Constant(false))();
}

@DataClassName('IncomeStreamRow')
class IncomeStreams extends Table with SyncColumns {
  TextColumn get personId => text()();
  TextColumn get name => text()();
  IntColumn get amountCents => integer()();
  IntColumn get fromMonth => integer()();
  IntColumn get toMonth => integer().nullable()();
}

@DataClassName('IncomeChangeRow')
class IncomeChanges extends Table with SyncColumns {
  TextColumn get streamId => text()();
  IntColumn get fromMonth => integer()();
  IntColumn get amountCents => integer()();
}

@DataClassName('SpecialPaymentRow')
class SpecialPayments extends Table with SyncColumns {
  TextColumn get personId => text()();
  IntColumn get month => integer()();
  IntColumn get amountCents => integer()();
  TextColumn get label => text()();
}

// ---- Ab Phase 2 genutzt, Schema aber schon in v1 angelegt ----

@DataClassName('DebtRow')
class Debts extends Table with SyncColumns {
  TextColumn get positionId => text()();
  IntColumn get principalCents => integer()();
  IntColumn get startMonth => integer()();
  IntColumn get rateCents => integer()();
  IntColumn get interestBp => integer().nullable()();
  IntColumn get balloonCents => integer().nullable()();
  IntColumn get balloonMonth => integer().nullable()();
}

@DataClassName('DebtEventRow')
class DebtEvents extends Table with SyncColumns {
  TextColumn get debtId => text()();
  IntColumn get month => integer()();

  /// pause | extraPayment | rateChange
  TextColumn get eventType => text()();
  IntColumn get amountCents => integer().nullable()();
}

@DataClassName('SavingsPotRow')
class SavingsPots extends Table with SyncColumns {
  TextColumn get positionId => text().nullable()();
  TextColumn get name => text()();
  IntColumn get startBalanceCents => integer()();
  IntColumn get startMonth => integer()();
  IntColumn get returnBp => integer().nullable()();
}

@DataClassName('SavingsPhaseRow')
class SavingsPhases extends Table with SyncColumns {
  TextColumn get potId => text()();
  IntColumn get fromMonth => integer()();
  IntColumn get toMonth => integer().nullable()();
  IntColumn get rateCents => integer()();
}

@DataClassName('WithdrawalRow')
class Withdrawals extends Table with SyncColumns {
  TextColumn get potId => text()();
  IntColumn get dateMs => integer()();
  IntColumn get amountCents => integer()();
  TextColumn get note => text().withDefault(const Constant(''))();
  TextColumn get debtId => text().nullable()();
}

@DataClassName('SavingsGoalRow')
class SavingsGoals extends Table with SyncColumns {
  TextColumn get potId => text()();
  IntColumn get targetCents => integer()();
  IntColumn get targetDateMs => integer()();
}

@DataClassName('GiftOccasionRow')
class GiftOccasions extends Table with SyncColumns {
  TextColumn get positionId => text().nullable()();
  TextColumn get name => text()();
  IntColumn get dateMs => integer()();
  IntColumn get budgetCents => integer()();
  TextColumn get idea => text().withDefault(const Constant(''))();

  /// planned | bought
  TextColumn get status => text().withDefault(const Constant('planned'))();
}

@DataClassName('SettlementRow')
class Settlements extends Table with SyncColumns {
  IntColumn get month => integer()();
  TextColumn get fromPersonId => text()();
  TextColumn get toPersonId => text()();
  IntColumn get amountCents => integer()();
  IntColumn get settledAtMs => integer()();
}

@DataClassName('ScenarioRow')
class Scenarios extends Table with SyncColumns {
  TextColumn get name => text()();
  IntColumn get colorArgb => integer().withDefault(const Constant(0))();
}

@DataClassName('ScenarioDeltaRow')
class ScenarioDeltas extends Table with SyncColumns {
  TextColumn get scenarioId => text()();

  /// add | modify | remove
  TextColumn get op => text()();
  TextColumn get entityType => text()();
  TextColumn get entityId => text()();
  TextColumn get field => text().nullable()();
  TextColumn get valueJson => text().nullable()();
}

@DataClassName('ActualTransactionRow')
class ActualTransactions extends Table with SyncColumns {
  IntColumn get dateMs => integer()();
  IntColumn get amountCents => integer()();
  TextColumn get categoryId => text().nullable()();
  TextColumn get positionId => text().nullable()();
  TextColumn get personId => text().nullable()();
  TextColumn get note => text().withDefault(const Constant(''))();
  TextColumn get importHash => text().nullable()();
}

/// Schlüssel/Wert-Einstellungen. id = Schlüssel.
@DataClassName('AppSettingRow')
class AppSettings extends Table with SyncColumns {
  TextColumn get value => text()();
}
