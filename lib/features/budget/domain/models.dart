import '../../../core/domain/amount_change.dart';
import '../../../core/money/money.dart';
import '../../../core/time/year_month.dart';
import '../../actuals/domain/actuals.dart';
import '../../debts/domain/debt.dart';
import '../../gifts/domain/gifts.dart';
import '../../income/domain/income.dart';
import '../../savings/domain/savings.dart';
import '../../scenarios/domain/scenario.dart';
import '../../split/domain/settlement_record.dart';
import 'schedule.dart';

class Person {
  const Person({required this.id, required this.name, this.sortOrder = 0});
  final String id;
  final String name;
  final int sortOrder;
}

class Category {
  const Category({required this.id, required this.name, this.sortOrder = 0});
  final String id;
  final String name;
  final int sortOrder;
}

/// Woher der Betrag einer Position kommt. Jede Position existiert genau einmal.
enum PositionSource {
  manual,

  /// Betrag aus dem Tilgungsplan der verknüpften Schuld.
  debt,

  /// Sparrate aus den Sparphasen des verknüpften Topfs.
  savings,

  /// Platzhalterbetrag, mindestens aber die Summe der Geschenk-Anlässe im Monat.
  gifts;

  static PositionSource fromName(String name) =>
      PositionSource.values.firstWhere((e) => e.name == name, orElse: () => PositionSource.manual);
}

enum SplitType {
  single('100 % eine Person'),
  equal('gleichmäßig'),
  percent('Prozent'),
  fixed('fester Betrag je Person');

  const SplitType(this.label);
  final String label;

  static SplitType fromName(String name) =>
      SplitType.values.firstWhere((e) => e.name == name, orElse: () => SplitType.single);
}

/// Wer trägt wie viel von einer Position (Nutznießer-Anteile).
///
/// [shares] je Typ:
/// - single: genau ein Eintrag, Schlüssel = Person (Wert egal)
/// - equal: Teilnehmer (leer = alle Personen), Wert egal
/// - percent: Basispunkte (10000 = 100 %), Summe muss 10000 sein
/// - fixed: Cent je Person; Differenz zum Betrag geht an die Rest-Cent-Person
class SplitRule {
  const SplitRule({required this.type, this.shares = const {}});
  final SplitType type;
  final Map<String, int> shares;
}

class Position {
  const Position({
    required this.id,
    required this.name,
    required this.categoryId,
    required this.payerId,
    required this.schedule,
    required this.baseAmount,
    required this.split,
    this.source = PositionSource.manual,
    this.amountChanges = const [],
    this.overrides = const {},
    this.smoothSplit = false,
    this.sortOrder = 0,
  });

  final String id;
  final String name;
  final String? categoryId;
  final String payerId;
  final PositionSource source;
  final Schedule schedule;
  final Money baseAmount;
  final List<AmountChange> amountChanges;

  /// Überschriebene Monatswerte. Ändern nur diesen Monat, nie die Grundregel.
  final Map<YearMonth, Money> overrides;
  final SplitRule split;

  /// Anteile quartalsweiser/jährlicher Kosten bei der Abrechnung zwischen
  /// den Personen gleichmäßig auf die Monate der Periode verteilen.
  final bool smoothSplit;
  final int sortOrder;

  /// Betrag laut Grundregel (ohne Override, ohne Fälligkeitsprüfung).
  Money scheduledAmount(YearMonth month) => resolveAmount(baseAmount, amountChanges, month);
}

class MonthNote {
  const MonthNote({
    required this.id,
    required this.month,
    required this.body,
    this.positionId,
    this.dueDate,
    this.reminder = false,
    this.done = false,
  });

  final String id;
  final String? positionId;
  final YearMonth month;
  final String body;
  final DateTime? dueDate;
  final bool reminder;
  final bool done;
}

class BudgetSettings {
  const BudgetSettings({
    this.selfPersonId,
    this.restCentPersonId,
    this.tightThreshold,
    this.horizonYears = 15,
    this.themeMode = 'system',
  });

  /// „Ich“-Perspektive.
  final String? selfPersonId;

  /// Bekommt Rest-Cent bei Aufteilungen.
  final String? restCentPersonId;

  /// Unterhalb dieser freien Verfügung gilt ein Monat als knapp.
  /// null = nicht gesetzt, dann wird nur „negativ“ markiert.
  final Money? tightThreshold;
  final int horizonYears;
  final String themeMode;
}

/// Kompletter Planungsstand, aus dem alle Ansichten rechnen.
class BudgetData {
  const BudgetData({
    this.persons = const [],
    this.categories = const [],
    this.positions = const [],
    this.incomes = const [],
    this.specialPayments = const [],
    this.notes = const [],
    this.debts = const [],
    this.pots = const [],
    this.settlements = const [],
    this.gifts = const [],
    this.actuals = const [],
    this.scenarios = const [],
    this.settings = const BudgetSettings(),
    this.hasDemoData = false,
  });

  final List<Person> persons;
  final List<Category> categories;
  final List<Position> positions;
  final List<IncomeStream> incomes;
  final List<SpecialPayment> specialPayments;
  final List<MonthNote> notes;
  final List<Debt> debts;
  final List<SavingsPot> pots;
  final List<SettlementRecord> settlements;
  final List<GiftOccasion> gifts;
  final List<ActualTransaction> actuals;
  final List<Scenario> scenarios;
  final BudgetSettings settings;
  final bool hasDemoData;

  Person? personById(String? id) {
    for (final p in persons) {
      if (p.id == id) return p;
    }
    return null;
  }

  Position? positionById(String? id) {
    for (final p in positions) {
      if (p.id == id) return p;
    }
    return null;
  }

  Debt? debtById(String? id) {
    for (final d in debts) {
      if (d.id == id) return d;
    }
    return null;
  }

  Debt? debtForPosition(String positionId) {
    for (final d in debts) {
      if (d.positionId == positionId) return d;
    }
    return null;
  }

  SavingsPot? potForPosition(String positionId) {
    for (final p in pots) {
      if (p.positionId == positionId) return p;
    }
    return null;
  }

  Position? get giftsPosition {
    for (final p in positions) {
      if (p.source == PositionSource.gifts) return p;
    }
    return null;
  }

  Category? categoryById(String? id) {
    for (final c in categories) {
      if (c.id == id) return c;
    }
    return null;
  }

  List<String> get personIds => [for (final p in persons) p.id];

  String? get restCentPersonId {
    final configured = settings.restCentPersonId;
    if (configured != null && personById(configured) != null) return configured;
    return persons.isEmpty ? null : persons.first.id;
  }

  String? get selfPersonId {
    final configured = settings.selfPersonId;
    if (configured != null && personById(configured) != null) return configured;
    return persons.isEmpty ? null : persons.first.id;
  }
}
