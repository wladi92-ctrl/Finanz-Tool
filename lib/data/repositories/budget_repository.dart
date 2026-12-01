import 'dart:convert';

import 'package:drift/drift.dart';

import '../../core/domain/amount_change.dart';
import '../../core/ids/ids.dart';
import '../../core/money/money.dart';
import '../../core/time/year_month.dart';
import '../../features/actuals/domain/actuals.dart';
import '../../features/actuals/domain/bank_import.dart';
import '../../features/budget/domain/models.dart';
import '../../features/budget/domain/schedule.dart';
import '../../features/debts/domain/debt.dart';
import '../../features/gifts/domain/gifts.dart';
import '../../features/income/domain/income.dart';
import '../../features/savings/domain/savings.dart';
import '../../features/scenarios/domain/scenario.dart';
import '../../features/split/domain/settlement_record.dart';
import '../db/database.dart';

/// Einstellungs-Schlüssel.
abstract final class SettingKeys {
  static const selfPersonId = 'selfPersonId';
  static const restCentPersonId = 'restCentPersonId';
  static const tightThresholdCents = 'tightThresholdCents';
  static const horizonYears = 'horizonYears';
  static const themeMode = 'themeMode';
}

/// Standard-Kategorien (in der App änderbar).
const List<String> defaultCategoryNames = [
  'Wohnen', 'Energie', 'Versicherungen', 'Mobilität', 'Kommunikation',
  'Lebensmittel', 'Haushalt', 'Gesundheit', 'Freizeit', 'Abos', 'Kredite',
  'Sparen', 'Geschenke', 'Sonstiges',
];

/// Eingabe für Anlegen/Ändern einer Position.
class PositionDraft {
  const PositionDraft({
    this.id,
    required this.name,
    required this.categoryId,
    required this.payerId,
    required this.intervalType,
    required this.start,
    this.end,
    this.customMonths = const {},
    required this.baseAmount,
    required this.split,
    this.smoothSplit = false,
    this.amountChanges = const [],
  });

  final String? id;
  final String name;
  final String? categoryId;
  final String payerId;
  final IntervalType intervalType;
  final YearMonth start;
  final YearMonth? end;
  final Set<int> customMonths;
  final Money baseAmount;
  final SplitRule split;
  final bool smoothSplit;
  final List<AmountChange> amountChanges;
}

class IncomeDraft {
  const IncomeDraft({
    this.id,
    required this.personId,
    required this.name,
    required this.amount,
    required this.from,
    this.to,
    this.changes = const [],
  });

  final String? id;
  final String personId;
  final String name;
  final Money amount;
  final YearMonth from;
  final YearMonth? to;
  final List<AmountChange> changes;
}

/// Schuld inkl. ihrer Budgetposition (Name, Zahler, Aufteilung, Kategorie).
class DebtDraft {
  const DebtDraft({
    this.id,
    this.positionId,
    required this.name,
    required this.categoryId,
    required this.payerId,
    required this.split,
    required this.principal,
    required this.startMonth,
    required this.rate,
    this.interestBp = 0,
    this.balloon,
    this.balloonMonth,
  });

  final String? id;
  final String? positionId;
  final String name;
  final String? categoryId;
  final String payerId;
  final SplitRule split;
  final Money principal;
  final YearMonth startMonth;
  final Money rate;
  final int interestBp;
  final Money? balloon;
  final YearMonth? balloonMonth;
}

/// Spartopf inkl. Sparraten-Position und Phasen.
class PotDraft {
  const PotDraft({
    this.id,
    this.positionId,
    required this.name,
    required this.categoryId,
    required this.payerId,
    required this.split,
    required this.startBalance,
    required this.startMonth,
    this.returnBp,
    this.phases = const [],
  });

  final String? id;
  final String? positionId;
  final String name;
  final String? categoryId;
  final String payerId;
  final SplitRule split;
  final Money startBalance;
  final YearMonth startMonth;
  final int? returnBp;
  final List<SavingsPhase> phases;
}

/// Zugriff auf die Planungsdaten. Schreibt nur, rechnet nicht.
class BudgetRepository {
  BudgetRepository(this.db, {this.clock = systemClock});

  final AppDatabase db;
  final Clock clock;

  int _now() => clock().millisecondsSinceEpoch;

  // ---------------------------------------------------------------- Lesen

  Stream<BudgetData> watch() async* {
    yield await load();
    await for (final _ in db.tableUpdates()) {
      yield await load();
    }
  }

  Future<BudgetData> load() async {
    final persons = await (db.select(db.persons)
          ..where((t) => t.deletedAt.isNull())
          ..orderBy([(t) => OrderingTerm.asc(t.sortOrder), (t) => OrderingTerm.asc(t.name)]))
        .get();
    final categories = await (db.select(db.categories)
          ..where((t) => t.deletedAt.isNull())
          ..orderBy([(t) => OrderingTerm.asc(t.sortOrder)]))
        .get();
    final positions = await (db.select(db.positions)..where((t) => t.deletedAt.isNull())).get();
    final shares = await (db.select(db.splitShares)..where((t) => t.deletedAt.isNull())).get();
    final changes = await (db.select(db.amountChanges)..where((t) => t.deletedAt.isNull())).get();
    final overrides = await (db.select(db.monthOverrides)..where((t) => t.deletedAt.isNull())).get();
    final notes = await (db.select(db.monthNotes)..where((t) => t.deletedAt.isNull())).get();
    final incomes = await (db.select(db.incomeStreams)..where((t) => t.deletedAt.isNull())).get();
    final incomeChanges = await (db.select(db.incomeChanges)..where((t) => t.deletedAt.isNull())).get();
    final specials = await (db.select(db.specialPayments)..where((t) => t.deletedAt.isNull())).get();
    final settingsRows = await (db.select(db.appSettings)..where((t) => t.deletedAt.isNull())).get();
    final debts = await (db.select(db.debts)..where((t) => t.deletedAt.isNull())).get();
    final debtEvents = await (db.select(db.debtEvents)..where((t) => t.deletedAt.isNull())).get();
    final pots = await (db.select(db.savingsPots)..where((t) => t.deletedAt.isNull())).get();
    final phases = await (db.select(db.savingsPhases)..where((t) => t.deletedAt.isNull())).get();
    final withdrawals = await (db.select(db.withdrawals)..where((t) => t.deletedAt.isNull())).get();
    final goals = await (db.select(db.savingsGoals)..where((t) => t.deletedAt.isNull())).get();
    final settlements = await (db.select(db.settlements)..where((t) => t.deletedAt.isNull())).get();
    final gifts = await (db.select(db.giftOccasions)..where((t) => t.deletedAt.isNull())).get();
    final actuals = await (db.select(db.actualTransactions)
          ..where((t) => t.deletedAt.isNull())
          ..orderBy([(t) => OrderingTerm.desc(t.dateMs)]))
        .get();
    final scenarios = await (db.select(db.scenarios)..where((t) => t.deletedAt.isNull())).get();
    final deltas = await (db.select(db.scenarioDeltas)..where((t) => t.deletedAt.isNull())).get();
    final demoCount = await _demoRowCount();

    final settings = {for (final s in settingsRows) s.id: s.value};
    final thresholdRaw = int.tryParse(settings[SettingKeys.tightThresholdCents] ?? '');

    return BudgetData(
      persons: [for (final p in persons) Person(id: p.id, name: p.name, sortOrder: p.sortOrder)],
      categories: [
        for (final c in categories) Category(id: c.id, name: c.name, sortOrder: c.sortOrder),
      ],
      positions: [
        for (final p in positions)
          Position(
            id: p.id,
            name: p.name,
            categoryId: p.categoryId,
            payerId: p.payerId,
            source: PositionSource.fromName(p.source),
            schedule: Schedule(
              type: IntervalType.fromName(p.intervalType),
              start: YearMonth.fromIndex(p.startMonth),
              end: p.endMonth == null ? null : YearMonth.fromIndex(p.endMonth!),
              customMonths: Schedule.monthsFromMask(p.customMonthsMask),
            ),
            baseAmount: Money(p.baseAmountCents),
            amountChanges: [
              for (final c in changes.where((c) => c.positionId == p.id))
                AmountChange(id: c.id, from: YearMonth.fromIndex(c.fromMonth), amount: Money(c.amountCents)),
            ],
            overrides: {
              for (final o in overrides.where((o) => o.positionId == p.id))
                YearMonth.fromIndex(o.month): Money(o.amountCents),
            },
            split: SplitRule(
              type: SplitType.fromName(p.splitType),
              shares: {
                for (final s in shares.where((s) => s.positionId == p.id)) s.personId: s.shareValue,
              },
            ),
            smoothSplit: p.smoothSplit,
            sortOrder: p.sortOrder,
          ),
      ],
      incomes: [
        for (final i in incomes)
          IncomeStream(
            id: i.id,
            personId: i.personId,
            name: i.name,
            amount: Money(i.amountCents),
            from: YearMonth.fromIndex(i.fromMonth),
            to: i.toMonth == null ? null : YearMonth.fromIndex(i.toMonth!),
            changes: [
              for (final c in incomeChanges.where((c) => c.streamId == i.id))
                AmountChange(id: c.id, from: YearMonth.fromIndex(c.fromMonth), amount: Money(c.amountCents)),
            ],
          ),
      ],
      specialPayments: [
        for (final s in specials)
          SpecialPayment(
            id: s.id,
            personId: s.personId,
            month: YearMonth.fromIndex(s.month),
            amount: Money(s.amountCents),
            label: s.label,
          ),
      ],
      notes: [
        for (final n in notes)
          MonthNote(
            id: n.id,
            positionId: n.positionId,
            month: YearMonth.fromIndex(n.month),
            body: n.body,
            dueDate: n.dueDateMs == null ? null : DateTime.fromMillisecondsSinceEpoch(n.dueDateMs!),
            reminder: n.reminder,
            done: n.done,
          ),
      ],
      debts: [
        for (final d in debts)
          Debt(
            id: d.id,
            positionId: d.positionId,
            principal: Money(d.principalCents),
            startMonth: YearMonth.fromIndex(d.startMonth),
            rate: Money(d.rateCents),
            interestBp: d.interestBp ?? 0,
            balloon: d.balloonCents == null ? null : Money(d.balloonCents!),
            balloonMonth: d.balloonMonth == null ? null : YearMonth.fromIndex(d.balloonMonth!),
            events: [
              for (final e in debtEvents.where((e) => e.debtId == d.id))
                if (DebtEventType.fromName(e.eventType) != null)
                  DebtEvent(
                    id: e.id,
                    month: YearMonth.fromIndex(e.month),
                    type: DebtEventType.fromName(e.eventType)!,
                    amount: Money(e.amountCents ?? 0),
                  ),
            ],
          ),
      ],
      pots: [
        for (final p in pots)
          if (p.positionId != null)
            SavingsPot(
              id: p.id,
              positionId: p.positionId!,
              name: p.name,
              startBalance: Money(p.startBalanceCents),
              startMonth: YearMonth.fromIndex(p.startMonth),
              returnBp: p.returnBp,
              phases: [
                for (final ph in phases.where((ph) => ph.potId == p.id))
                  SavingsPhase(
                    id: ph.id,
                    from: YearMonth.fromIndex(ph.fromMonth),
                    to: ph.toMonth == null ? null : YearMonth.fromIndex(ph.toMonth!),
                    rate: Money(ph.rateCents),
                  ),
              ],
              withdrawals: [
                for (final w in withdrawals.where((w) => w.potId == p.id))
                  Withdrawal(
                    id: w.id,
                    date: DateTime.fromMillisecondsSinceEpoch(w.dateMs),
                    amount: Money(w.amountCents),
                    note: w.note,
                    debtId: w.debtId,
                  ),
              ],
              goals: [
                for (final g in goals.where((g) => g.potId == p.id))
                  SavingsGoal(
                    id: g.id,
                    target: Money(g.targetCents),
                    date: DateTime.fromMillisecondsSinceEpoch(g.targetDateMs),
                  ),
              ],
            ),
      ],
      gifts: [
        for (final g in gifts)
          GiftOccasion(
            id: g.id,
            positionId: g.positionId,
            name: g.name,
            date: DateTime.fromMillisecondsSinceEpoch(g.dateMs),
            budget: Money(g.budgetCents),
            idea: g.idea,
            status: GiftStatus.fromName(g.status),
          ),
      ],
      actuals: [
        for (final t in actuals)
          ActualTransaction(
            id: t.id,
            date: DateTime.fromMillisecondsSinceEpoch(t.dateMs),
            amount: Money(t.amountCents),
            categoryId: t.categoryId,
            positionId: t.positionId,
            personId: t.personId,
            note: t.note,
            importHash: t.importHash,
          ),
      ],
      scenarios: [
        for (final sc in scenarios)
          Scenario(
            id: sc.id,
            name: sc.name,
            adjustments: [
              for (final d in deltas.where((d) => d.scenarioId == sc.id))
                if (_adjustmentFromRow(d) case final a?) a,
            ],
          ),
      ],
      settlements: [
        for (final r in settlements)
          SettlementRecord(
            id: r.id,
            month: YearMonth.fromIndex(r.month),
            fromPersonId: r.fromPersonId,
            toPersonId: r.toPersonId,
            amount: Money(r.amountCents),
            settledAt: DateTime.fromMillisecondsSinceEpoch(r.settledAtMs),
          ),
      ],
      settings: BudgetSettings(
        selfPersonId: settings[SettingKeys.selfPersonId],
        restCentPersonId: settings[SettingKeys.restCentPersonId],
        tightThreshold: thresholdRaw == null ? null : Money(thresholdRaw),
        horizonYears: int.tryParse(settings[SettingKeys.horizonYears] ?? '') ?? 15,
        themeMode: settings[SettingKeys.themeMode] ?? 'system',
      ),
      hasDemoData: demoCount > 0,
    );
  }

  static ScenarioAdjustment? _adjustmentFromRow(ScenarioDeltaRow row) {
    try {
      final v = row.valueJson == null
          ? const <String, Object?>{}
          : (jsonDecode(row.valueJson!) as Map).cast<String, Object?>();
      YearMonth? month(Object? raw) => raw is int ? YearMonth.fromIndex(raw) : null;
      switch (row.entityType) {
        case 'position':
          return PositionAdjustment(
            id: row.id,
            positionId: row.entityId,
            from: month(v['from'])!,
            to: month(v['to']),
            amount: Money(v['amount']! as int),
          );
        case 'income':
          return IncomeAdjustment(
            id: row.id,
            streamId: row.entityId,
            from: month(v['from'])!,
            to: month(v['to']),
            amount: Money(v['amount']! as int),
          );
        case 'specialToSavings':
          return SpecialToSavingsAdjustment(id: row.id, potId: row.entityId, personId: v['personId'] as String?);
      }
    } catch (_) {
      // Unlesbare Abweichung ignorieren statt die ganze App zu blockieren.
    }
    return null;
  }

  Future<int> _demoRowCount() async {
    final row = await db
        .customSelect('SELECT COUNT(*) AS c FROM persons WHERE is_demo = 1 AND deleted_at IS NULL')
        .getSingle();
    return row.read<int>('c');
  }

  // ---------------------------------------------------------- Hilfsmittel

  Future<void> _softDelete(TableInfo<Table, dynamic> table, String column, String value) async {
    final now = _now();
    await db.customUpdate(
      'UPDATE ${table.actualTableName} SET deleted_at = ?, updated_at = ? '
      'WHERE $column = ? AND deleted_at IS NULL',
      variables: [Variable.withInt(now), Variable.withInt(now), Variable.withString(value)],
      updates: {table},
      updateKind: UpdateKind.update,
    );
  }

  // ------------------------------------------------------------- Personen

  Future<String> savePerson({String? id, required String name, int? sortOrder, bool demo = false}) async {
    final now = _now();
    if (id == null) {
      final newIdValue = newId();
      final count = (await (db.select(db.persons)..where((t) => t.deletedAt.isNull())).get()).length;
      await db.into(db.persons).insert(PersonsCompanion.insert(
            id: newIdValue,
            createdAt: now,
            updatedAt: now,
            name: name.trim(),
            sortOrder: Value(sortOrder ?? count),
            isDemo: Value(demo),
          ));
      return newIdValue;
    }
    await (db.update(db.persons)..where((t) => t.id.equals(id))).write(PersonsCompanion(
      name: Value(name.trim()),
      updatedAt: Value(now),
      sortOrder: sortOrder == null ? const Value.absent() : Value(sortOrder),
    ));
    return id;
  }

  /// Löscht eine Person, wenn sie nirgends mehr verwendet wird.
  /// Liefert eine Fehlermeldung oder null.
  Future<String?> deletePerson(String id) async {
    final asPayer = await (db.select(db.positions)
          ..where((t) => t.deletedAt.isNull() & t.payerId.equals(id)))
        .get();
    final asShare = await (db.select(db.splitShares)
          ..where((t) => t.deletedAt.isNull() & t.personId.equals(id)))
        .get();
    final asIncome = await (db.select(db.incomeStreams)
          ..where((t) => t.deletedAt.isNull() & t.personId.equals(id)))
        .get();
    if (asPayer.isNotEmpty || asShare.isNotEmpty || asIncome.isNotEmpty) {
      return 'Person wird noch in Positionen, Aufteilungen oder Einkommen verwendet.';
    }
    await _softDelete(db.persons, 'id', id);
    return null;
  }

  // ----------------------------------------------------------- Kategorien

  Future<void> ensureDefaultCategories({bool demo = false}) async {
    final existing = await (db.select(db.categories)..where((t) => t.deletedAt.isNull())).get();
    if (existing.isNotEmpty) return;
    final now = _now();
    await db.batch((b) {
      for (var i = 0; i < defaultCategoryNames.length; i++) {
        b.insert(
          db.categories,
          CategoriesCompanion.insert(
            id: newId(),
            createdAt: now,
            updatedAt: now,
            name: defaultCategoryNames[i],
            sortOrder: Value(i),
            isDemo: Value(demo),
          ),
        );
      }
    });
  }

  Future<String> saveCategory({String? id, required String name, int? sortOrder}) async {
    final now = _now();
    if (id == null) {
      final newIdValue = newId();
      final count = (await (db.select(db.categories)..where((t) => t.deletedAt.isNull())).get()).length;
      await db.into(db.categories).insert(CategoriesCompanion.insert(
            id: newIdValue,
            createdAt: now,
            updatedAt: now,
            name: name.trim(),
            sortOrder: Value(sortOrder ?? count),
          ));
      return newIdValue;
    }
    await (db.update(db.categories)..where((t) => t.id.equals(id))).write(CategoriesCompanion(
      name: Value(name.trim()),
      updatedAt: Value(now),
      sortOrder: sortOrder == null ? const Value.absent() : Value(sortOrder),
    ));
    return id;
  }

  /// Positionen der Kategorie landen danach unter „Ohne Kategorie“.
  Future<void> deleteCategory(String id) async {
    await db.transaction(() async {
      await (db.update(db.positions)..where((t) => t.categoryId.equals(id))).write(
        PositionsCompanion(categoryId: const Value(null), updatedAt: Value(_now())),
      );
      await _softDelete(db.categories, 'id', id);
    });
  }

  // ------------------------------------------------------------ Positionen

  Future<String> savePosition(PositionDraft draft,
      {bool demo = false, PositionSource source = PositionSource.manual}) {
    return db.transaction(() async {
      final now = _now();
      final id = draft.id ?? newId();
      final companion = PositionsCompanion(
        name: Value(draft.name.trim()),
        categoryId: Value(draft.categoryId),
        payerId: Value(draft.payerId),
        intervalType: Value(draft.intervalType.name),
        startMonth: Value(draft.start.index),
        endMonth: Value(draft.end?.index),
        customMonthsMask: Value(Schedule.maskOf(draft.customMonths)),
        baseAmountCents: Value(draft.baseAmount.cents),
        splitType: Value(draft.split.type.name),
        smoothSplit: Value(draft.smoothSplit),
        source: Value(source.name),
        updatedAt: Value(now),
      );
      if (draft.id == null) {
        await db.into(db.positions).insert(companion.copyWith(
              id: Value(id),
              createdAt: Value(now),
              isDemo: Value(demo),
            ));
      } else {
        await (db.update(db.positions)..where((t) => t.id.equals(id))).write(companion);
      }

      // Anteile und Betragsänderungen vollständig ersetzen.
      await _softDelete(db.splitShares, 'position_id', id);
      for (final entry in draft.split.shares.entries) {
        await db.into(db.splitShares).insert(SplitSharesCompanion.insert(
              id: newId(),
              createdAt: now,
              updatedAt: now,
              positionId: id,
              personId: entry.key,
              shareValue: Value(entry.value),
              isDemo: Value(demo),
            ));
      }
      await _softDelete(db.amountChanges, 'position_id', id);
      for (final change in draft.amountChanges) {
        await db.into(db.amountChanges).insert(AmountChangesCompanion.insert(
              id: newId(),
              createdAt: now,
              updatedAt: now,
              positionId: id,
              fromMonth: change.from.index,
              amountCents: change.amount.cents,
              isDemo: Value(demo),
            ));
      }
      return id;
    });
  }

  Future<void> deletePosition(String id) async {
    await db.transaction(() async {
      await _softDelete(db.positions, 'id', id);
      await _softDelete(db.splitShares, 'position_id', id);
      await _softDelete(db.amountChanges, 'position_id', id);
      await _softDelete(db.monthOverrides, 'position_id', id);
      await _softDelete(db.monthNotes, 'position_id', id);
    });
  }

  // ------------------------------------------------------------- Overrides

  /// Überschreibt den Betrag in genau einem Monat.
  Future<void> setOverride(String positionId, YearMonth month, Money amount, {bool demo = false}) async {
    final now = _now();
    final existing = await (db.select(db.monthOverrides)
          ..where((t) =>
              t.deletedAt.isNull() & t.positionId.equals(positionId) & t.month.equals(month.index)))
        .get();
    if (existing.isEmpty) {
      await db.into(db.monthOverrides).insert(MonthOverridesCompanion.insert(
            id: newId(),
            createdAt: now,
            updatedAt: now,
            positionId: positionId,
            month: month.index,
            amountCents: amount.cents,
            isDemo: Value(demo),
          ));
    } else {
      await (db.update(db.monthOverrides)..where((t) => t.id.equals(existing.first.id))).write(
        MonthOverridesCompanion(amountCents: Value(amount.cents), updatedAt: Value(now)),
      );
    }
  }

  /// Setzt den Monat auf die Grundregel zurück.
  Future<void> clearOverride(String positionId, YearMonth month) async {
    final now = _now();
    await (db.update(db.monthOverrides)
          ..where((t) =>
              t.deletedAt.isNull() & t.positionId.equals(positionId) & t.month.equals(month.index)))
        .write(MonthOverridesCompanion(deletedAt: Value(now), updatedAt: Value(now)));
  }

  // ---------------------------------------------------------------- Notizen

  Future<String> saveNote({
    String? id,
    String? positionId,
    required YearMonth month,
    required String body,
    DateTime? dueDate,
    bool reminder = false,
    bool done = false,
    bool demo = false,
  }) async {
    final now = _now();
    final companion = MonthNotesCompanion(
      positionId: Value(positionId),
      month: Value(month.index),
      body: Value(body.trim()),
      dueDateMs: Value(dueDate?.millisecondsSinceEpoch),
      reminder: Value(reminder),
      done: Value(done),
      updatedAt: Value(now),
    );
    if (id == null) {
      final newIdValue = newId();
      await db.into(db.monthNotes).insert(companion.copyWith(
            id: Value(newIdValue),
            createdAt: Value(now),
            isDemo: Value(demo),
          ));
      return newIdValue;
    }
    await (db.update(db.monthNotes)..where((t) => t.id.equals(id))).write(companion);
    return id;
  }

  Future<void> setNoteDone(String id, bool done) async {
    await (db.update(db.monthNotes)..where((t) => t.id.equals(id))).write(
      MonthNotesCompanion(done: Value(done), updatedAt: Value(_now())),
    );
  }

  Future<void> deleteNote(String id) => _softDelete(db.monthNotes, 'id', id);

  // --------------------------------------------------------------- Einkommen

  Future<String> saveIncome(IncomeDraft draft, {bool demo = false}) {
    return db.transaction(() async {
      final now = _now();
      final id = draft.id ?? newId();
      final companion = IncomeStreamsCompanion(
        personId: Value(draft.personId),
        name: Value(draft.name.trim()),
        amountCents: Value(draft.amount.cents),
        fromMonth: Value(draft.from.index),
        toMonth: Value(draft.to?.index),
        updatedAt: Value(now),
      );
      if (draft.id == null) {
        await db.into(db.incomeStreams).insert(companion.copyWith(
              id: Value(id),
              createdAt: Value(now),
              isDemo: Value(demo),
            ));
      } else {
        await (db.update(db.incomeStreams)..where((t) => t.id.equals(id))).write(companion);
      }
      await _softDelete(db.incomeChanges, 'stream_id', id);
      for (final change in draft.changes) {
        await db.into(db.incomeChanges).insert(IncomeChangesCompanion.insert(
              id: newId(),
              createdAt: now,
              updatedAt: now,
              streamId: id,
              fromMonth: change.from.index,
              amountCents: change.amount.cents,
              isDemo: Value(demo),
            ));
      }
      return id;
    });
  }

  Future<void> deleteIncome(String id) async {
    await db.transaction(() async {
      await _softDelete(db.incomeStreams, 'id', id);
      await _softDelete(db.incomeChanges, 'stream_id', id);
    });
  }

  Future<String> saveSpecialPayment({
    String? id,
    required String personId,
    required YearMonth month,
    required Money amount,
    required String label,
    bool demo = false,
  }) async {
    final now = _now();
    final companion = SpecialPaymentsCompanion(
      personId: Value(personId),
      month: Value(month.index),
      amountCents: Value(amount.cents),
      label: Value(label.trim()),
      updatedAt: Value(now),
    );
    if (id == null) {
      final newIdValue = newId();
      await db.into(db.specialPayments).insert(companion.copyWith(
            id: Value(newIdValue),
            createdAt: Value(now),
            isDemo: Value(demo),
          ));
      return newIdValue;
    }
    await (db.update(db.specialPayments)..where((t) => t.id.equals(id))).write(companion);
    return id;
  }

  Future<void> deleteSpecialPayment(String id) => _softDelete(db.specialPayments, 'id', id);

  // ---------------------------------------------------------- Einstellungen

  Future<void> setSetting(String key, String? value, {bool demo = false}) async {
    final now = _now();
    if (value == null) {
      await _softDelete(db.appSettings, 'id', key);
      return;
    }
    final existing = await (db.select(db.appSettings)..where((t) => t.id.equals(key))).getSingleOrNull();
    if (existing == null) {
      await db.into(db.appSettings).insert(AppSettingsCompanion.insert(
            id: key,
            createdAt: now,
            updatedAt: now,
            value: value,
            isDemo: Value(demo),
          ));
    } else {
      await (db.update(db.appSettings)..where((t) => t.id.equals(key))).write(AppSettingsCompanion(
        value: Value(value),
        updatedAt: Value(now),
        deletedAt: const Value(null),
        isDemo: Value(demo && existing.isDemo),
      ));
    }
  }

  // --------------------------------------------------------------- Schulden

  Future<String> saveDebt(DebtDraft draft, {bool demo = false}) {
    return db.transaction(() async {
      final now = _now();
      final positionId = await savePosition(
        PositionDraft(
          id: draft.positionId,
          name: draft.name,
          categoryId: draft.categoryId,
          payerId: draft.payerId,
          intervalType: IntervalType.monthly,
          start: draft.startMonth,
          baseAmount: draft.rate,
          split: draft.split,
        ),
        demo: demo,
        source: PositionSource.debt,
      );
      final id = draft.id ?? newId();
      final companion = DebtsCompanion(
        positionId: Value(positionId),
        principalCents: Value(draft.principal.cents),
        startMonth: Value(draft.startMonth.index),
        rateCents: Value(draft.rate.cents),
        interestBp: Value(draft.interestBp == 0 ? null : draft.interestBp),
        balloonCents: Value(draft.balloon?.cents),
        balloonMonth: Value(draft.balloonMonth?.index),
        updatedAt: Value(now),
      );
      if (draft.id == null) {
        await db.into(db.debts).insert(companion.copyWith(
              id: Value(id),
              createdAt: Value(now),
              isDemo: Value(demo),
            ));
      } else {
        await (db.update(db.debts)..where((t) => t.id.equals(id))).write(companion);
      }
      return id;
    });
  }

  Future<void> deleteDebt(Debt debt) async {
    await db.transaction(() async {
      await _softDelete(db.debts, 'id', debt.id);
      await _softDelete(db.debtEvents, 'debt_id', debt.id);
      await deletePosition(debt.positionId);
      // Verknüpfte Entnahmen behalten ihren zuletzt gespeicherten Betrag.
      await (db.update(db.withdrawals)..where((t) => t.debtId.equals(debt.id))).write(
        WithdrawalsCompanion(debtId: const Value(null), updatedAt: Value(_now())),
      );
    });
  }

  Future<String> addDebtEvent(String debtId, DebtEventType type, YearMonth month, Money amount,
      {bool demo = false}) async {
    final now = _now();
    final id = newId();
    await db.into(db.debtEvents).insert(DebtEventsCompanion.insert(
          id: id,
          createdAt: now,
          updatedAt: now,
          debtId: debtId,
          month: month.index,
          eventType: type.name,
          amountCents: Value(amount.cents),
          isDemo: Value(demo),
        ));
    return id;
  }

  Future<void> deleteDebtEvent(String id) => _softDelete(db.debtEvents, 'id', id);

  // ----------------------------------------------------------------- Sparen

  Future<String> savePot(PotDraft draft, {bool demo = false}) {
    return db.transaction(() async {
      final now = _now();
      final positionId = await savePosition(
        PositionDraft(
          id: draft.positionId,
          name: draft.name,
          categoryId: draft.categoryId,
          payerId: draft.payerId,
          intervalType: IntervalType.monthly,
          start: draft.startMonth,
          baseAmount: Money.zero,
          split: draft.split,
        ),
        demo: demo,
        source: PositionSource.savings,
      );
      final id = draft.id ?? newId();
      final companion = SavingsPotsCompanion(
        positionId: Value(positionId),
        name: Value(draft.name.trim()),
        startBalanceCents: Value(draft.startBalance.cents),
        startMonth: Value(draft.startMonth.index),
        returnBp: Value(draft.returnBp),
        updatedAt: Value(now),
      );
      if (draft.id == null) {
        await db.into(db.savingsPots).insert(companion.copyWith(
              id: Value(id),
              createdAt: Value(now),
              isDemo: Value(demo),
            ));
      } else {
        await (db.update(db.savingsPots)..where((t) => t.id.equals(id))).write(companion);
      }
      await _softDelete(db.savingsPhases, 'pot_id', id);
      for (final phase in draft.phases) {
        await db.into(db.savingsPhases).insert(SavingsPhasesCompanion.insert(
              id: newId(),
              createdAt: now,
              updatedAt: now,
              potId: id,
              fromMonth: phase.from.index,
              toMonth: Value(phase.to?.index),
              rateCents: phase.rate.cents,
              isDemo: Value(demo),
            ));
      }
      return id;
    });
  }

  Future<void> deletePot(SavingsPot pot) async {
    await db.transaction(() async {
      await _softDelete(db.savingsPots, 'id', pot.id);
      await _softDelete(db.savingsPhases, 'pot_id', pot.id);
      await _softDelete(db.withdrawals, 'pot_id', pot.id);
      await _softDelete(db.savingsGoals, 'pot_id', pot.id);
      await deletePosition(pot.positionId);
    });
  }

  Future<String> saveWithdrawal({
    String? id,
    required String potId,
    required DateTime date,
    required Money amount,
    String note = '',
    String? debtId,
    bool demo = false,
  }) async {
    final now = _now();
    final companion = WithdrawalsCompanion(
      potId: Value(potId),
      dateMs: Value(date.millisecondsSinceEpoch),
      amountCents: Value(amount.cents),
      note: Value(note.trim()),
      debtId: Value(debtId),
      updatedAt: Value(now),
    );
    if (id == null) {
      final newIdValue = newId();
      await db.into(db.withdrawals).insert(companion.copyWith(
            id: Value(newIdValue),
            createdAt: Value(now),
            isDemo: Value(demo),
          ));
      return newIdValue;
    }
    await (db.update(db.withdrawals)..where((t) => t.id.equals(id))).write(companion);
    return id;
  }

  Future<void> deleteWithdrawal(String id) => _softDelete(db.withdrawals, 'id', id);

  Future<String> saveGoal({
    String? id,
    required String potId,
    required Money target,
    required DateTime date,
    bool demo = false,
  }) async {
    final now = _now();
    final companion = SavingsGoalsCompanion(
      potId: Value(potId),
      targetCents: Value(target.cents),
      targetDateMs: Value(date.millisecondsSinceEpoch),
      updatedAt: Value(now),
    );
    if (id == null) {
      final newIdValue = newId();
      await db.into(db.savingsGoals).insert(companion.copyWith(
            id: Value(newIdValue),
            createdAt: Value(now),
            isDemo: Value(demo),
          ));
      return newIdValue;
    }
    await (db.update(db.savingsGoals)..where((t) => t.id.equals(id))).write(companion);
    return id;
  }

  Future<void> deleteGoal(String id) => _softDelete(db.savingsGoals, 'id', id);

  // -------------------------------------------------------------- Ausgleich

  /// Markiert die Ausgleichszahlungen eines Monats als erledigt.
  /// Vorherige Markierungen des Monats werden ersetzt.
  Future<void> markSettled(YearMonth month, List<({String from, String to, Money amount})> transfers) async {
    await db.transaction(() async {
      await clearSettlement(month);
      final now = _now();
      for (final t in transfers) {
        await db.into(db.settlements).insert(SettlementsCompanion.insert(
              id: newId(),
              createdAt: now,
              updatedAt: now,
              month: month.index,
              fromPersonId: t.from,
              toPersonId: t.to,
              amountCents: t.amount.cents,
              settledAtMs: now,
            ));
      }
    });
  }

  Future<void> clearSettlement(YearMonth month) async {
    final now = _now();
    await (db.update(db.settlements)..where((t) => t.deletedAt.isNull() & t.month.equals(month.index)))
        .write(SettlementsCompanion(deletedAt: Value(now), updatedAt: Value(now)));
  }

  // --------------------------------------------------------------- Geschenke

  /// Legt die Budgetposition „Geschenke“ an (monatlicher Platzhalter).
  Future<String> createGiftsPosition({
    required Money placeholder,
    required String payerId,
    required SplitRule split,
    String? categoryId,
    bool demo = false,
  }) {
    return savePosition(
      PositionDraft(
        name: 'Geschenke',
        categoryId: categoryId,
        payerId: payerId,
        intervalType: IntervalType.monthly,
        start: YearMonth.fromDate(clock()),
        baseAmount: placeholder,
        split: split,
      ),
      demo: demo,
      source: PositionSource.gifts,
    );
  }

  Future<String> saveGift({
    String? id,
    required String? positionId,
    required String name,
    required DateTime date,
    required Money budget,
    String idea = '',
    GiftStatus status = GiftStatus.planned,
    bool demo = false,
  }) async {
    final now = _now();
    final companion = GiftOccasionsCompanion(
      positionId: Value(positionId),
      name: Value(name.trim()),
      dateMs: Value(date.millisecondsSinceEpoch),
      budgetCents: Value(budget.cents),
      idea: Value(idea.trim()),
      status: Value(status.name),
      updatedAt: Value(now),
    );
    if (id == null) {
      final newIdValue = newId();
      await db.into(db.giftOccasions).insert(companion.copyWith(
            id: Value(newIdValue),
            createdAt: Value(now),
            isDemo: Value(demo),
          ));
      return newIdValue;
    }
    await (db.update(db.giftOccasions)..where((t) => t.id.equals(id))).write(companion);
    return id;
  }

  Future<void> deleteGift(String id) => _softDelete(db.giftOccasions, 'id', id);

  // ----------------------------------------------------------------- Soll/Ist

  Future<String> saveActual({
    String? id,
    required DateTime date,
    required Money amount,
    String? categoryId,
    String? positionId,
    String? personId,
    String note = '',
    String? importHash,
    bool demo = false,
  }) async {
    final now = _now();
    final companion = ActualTransactionsCompanion(
      dateMs: Value(date.millisecondsSinceEpoch),
      amountCents: Value(amount.cents),
      categoryId: Value(categoryId),
      positionId: Value(positionId),
      personId: Value(personId),
      note: Value(note.trim()),
      importHash: Value(importHash),
      updatedAt: Value(now),
    );
    if (id == null) {
      final newIdValue = newId();
      await db.into(db.actualTransactions).insert(companion.copyWith(
            id: Value(newIdValue),
            createdAt: Value(now),
            isDemo: Value(demo),
          ));
      return newIdValue;
    }
    await (db.update(db.actualTransactions)..where((t) => t.id.equals(id))).write(companion);
    return id;
  }

  Future<void> setActualCategory(String id, String? categoryId) async {
    await (db.update(db.actualTransactions)..where((t) => t.id.equals(id))).write(
      ActualTransactionsCompanion(categoryId: Value(categoryId), updatedAt: Value(_now())),
    );
  }

  Future<void> deleteActual(String id) => _softDelete(db.actualTransactions, 'id', id);

  /// Importiert Kontoumsätze. Bereits vorhandene (gleicher Hash, auch gelöschte)
  /// werden übersprungen. Liefert (neu, Duplikate).
  Future<({int imported, int duplicates})> importActuals(
    List<ParsedTransaction> transactions, {
    String? personId,
    String? categoryId,
  }) {
    return db.transaction(() async {
      final existing = {
        for (final row in await db.select(db.actualTransactions).get())
          if (row.importHash != null) row.importHash!,
      };
      var imported = 0;
      var duplicates = 0;
      for (final t in transactions) {
        if (existing.contains(t.hash)) {
          duplicates++;
          continue;
        }
        existing.add(t.hash);
        await saveActual(
          date: t.date,
          amount: t.amount,
          categoryId: categoryId,
          personId: personId,
          note: t.text,
          importHash: t.hash,
        );
        imported++;
      }
      return (imported: imported, duplicates: duplicates);
    });
  }

  Future<List<CsvMapping>> loadCsvMappings() async {
    final rows = await (db.select(db.appSettings)
          ..where((t) => t.deletedAt.isNull() & t.id.like('csvMapping:%')))
        .get();
    return [
      for (final r in rows)
        if (CsvMapping.fromJson(r.value) case final m?) m,
    ];
  }

  Future<void> saveCsvMapping(CsvMapping mapping) =>
      setSetting('csvMapping:${mapping.name}', mapping.toJson());

  // ---------------------------------------------------------------- Szenarien

  Future<String> saveScenario({String? id, required String name}) async {
    final now = _now();
    if (id == null) {
      final newIdValue = newId();
      await db.into(db.scenarios).insert(ScenariosCompanion.insert(
            id: newIdValue,
            createdAt: now,
            updatedAt: now,
            name: name.trim(),
          ));
      return newIdValue;
    }
    await (db.update(db.scenarios)..where((t) => t.id.equals(id))).write(
      ScenariosCompanion(name: Value(name.trim()), updatedAt: Value(now)),
    );
    return id;
  }

  Future<void> deleteScenario(String id) async {
    await db.transaction(() async {
      await _softDelete(db.scenarios, 'id', id);
      await _softDelete(db.scenarioDeltas, 'scenario_id', id);
    });
  }

  Future<String> addAdjustment(String scenarioId, ScenarioAdjustment adjustment) async {
    final now = _now();
    final (op, type, entity, value) = switch (adjustment) {
      PositionAdjustment(:final positionId, :final from, :final to, :final amount) => (
          'modify',
          'position',
          positionId,
          {'from': from.index, 'to': to?.index, 'amount': amount.cents},
        ),
      IncomeAdjustment(:final streamId, :final from, :final to, :final amount) => (
          'modify',
          'income',
          streamId,
          {'from': from.index, 'to': to?.index, 'amount': amount.cents},
        ),
      SpecialToSavingsAdjustment(:final potId, :final personId) => (
          'add',
          'specialToSavings',
          potId,
          <String, Object?>{'personId': personId},
        ),
    };
    final id = newId();
    await db.into(db.scenarioDeltas).insert(ScenarioDeltasCompanion.insert(
          id: id,
          createdAt: now,
          updatedAt: now,
          scenarioId: scenarioId,
          op: op,
          entityType: type,
          entityId: entity,
          field: const Value('amount'),
          valueJson: Value(jsonEncode(value)),
        ));
    return id;
  }

  Future<void> deleteAdjustment(String id) => _softDelete(db.scenarioDeltas, 'id', id);

  // ------------------------------------------------------------ Demo-Daten

  /// Entfernt alle als Demo markierten Datensätze rückstandslos (kein Soft-Delete).
  Future<void> deleteDemoData() async {
    await db.transaction(() async {
      for (final table in db.allTables) {
        await db.customUpdate(
          'DELETE FROM ${table.actualTableName} WHERE is_demo = 1',
          updates: {table},
          updateKind: UpdateKind.delete,
        );
      }
    });
  }

  Future<bool> hasAnyPersons() async {
    final rows = await (db.select(db.persons)..where((t) => t.deletedAt.isNull())).get();
    return rows.isNotEmpty;
  }
}
