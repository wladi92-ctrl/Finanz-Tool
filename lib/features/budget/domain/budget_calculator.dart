import '../../../core/money/money.dart';
import '../../../core/time/year_month.dart';
import '../../split/domain/settlement.dart';
import '../../split/domain/split.dart';
import 'models.dart';

enum MonthStatus { ok, tight, negative }

/// Monatswerte einer Person.
class PersonMonth {
  const PersonMonth({
    required this.personId,
    required this.income,
    required this.share,
    required this.paid,
  });

  final String personId;
  final Money income;

  /// Eigener Anteil an den Kosten (wirtschaftlich).
  final Money share;

  /// Für die Abrechnung angesetzte Zahlungen (bei geglätteten Positionen
  /// anteilig je Monat).
  final Money paid;

  /// Freie Verfügung dieser Person = Einkommen − eigener Anteil.
  Money get free => income - share;

  /// Positiv: bekommt Ausgleich. Negativ: schuldet Ausgleich.
  Money get balance => paid - share;
}

class MonthSummary {
  const MonthSummary({
    required this.month,
    required this.income,
    required this.expenses,
    required this.status,
    required this.perPerson,
    required this.transfers,
  });

  final YearMonth month;
  final Money income;
  final Money expenses;
  final MonthStatus status;
  final Map<String, PersonMonth> perPerson;
  final List<Transfer> transfers;

  /// Freie Verfügung des Haushalts = Einkommen − Ausgaben.
  Money get free => income - expenses;
}

/// Gesamte Monatsrechnung. Reine Funktion der Daten, keine UI-Logik.
class BudgetCalculator {
  BudgetCalculator(this.data);

  final BudgetData data;

  /// Tatsächlicher Betrag der Position im Monat (Override > Grundregel).
  Money positionAmount(Position position, YearMonth month) {
    final override = position.overrides[month];
    if (override != null) return override;
    if (!position.schedule.isDue(month)) return Money.zero;
    return position.scheduledAmount(month);
  }

  bool isOverridden(Position position, YearMonth month) =>
      position.overrides.containsKey(month);

  /// Betrag, der im Monat für die Abrechnung zwischen Personen angesetzt wird.
  /// Bei geglätteten Quartals-/Jahreskosten der Monatsanteil der Periode.
  Money settlementAmount(Position position, YearMonth month) {
    final period = position.schedule.periodMonths;
    if (!position.smoothSplit || period == null) {
      return positionAmount(position, month);
    }
    var result = Money.zero;
    final cycle = position.schedule.cycleStartFor(month);
    if (cycle != null) {
      final total = positionAmount(position, cycle);
      result = total.splitEqually(period)[cycle.monthsUntil(month)];
    }
    if (!position.schedule.isDue(month)) {
      // Override in einem Nicht-Fälligkeitsmonat ist ein Zusatzbetrag.
      final extra = position.overrides[month];
      if (extra != null) result += extra;
    }
    return result;
  }

  Money incomeOf(String personId, YearMonth month) {
    var total = Money.zero;
    for (final stream in data.incomes) {
      if (stream.personId == personId) total += stream.amountIn(month);
    }
    for (final special in data.specialPayments) {
      if (special.personId == personId && special.month == month) total += special.amount;
    }
    return total;
  }

  Money householdIncome(YearMonth month) {
    var total = Money.zero;
    for (final stream in data.incomes) {
      total += stream.amountIn(month);
    }
    for (final special in data.specialPayments) {
      if (special.month == month) total += special.amount;
    }
    return total;
  }

  Money expenses(YearMonth month) =>
      Money.sum(data.positions.map((p) => positionAmount(p, month)));

  MonthStatus statusFor(Money free) {
    if (free.isNegative) return MonthStatus.negative;
    final threshold = data.settings.tightThreshold;
    if (threshold != null && free < threshold) return MonthStatus.tight;
    return MonthStatus.ok;
  }

  MonthSummary summarize(YearMonth month) {
    final ids = data.personIds;
    final restId = data.restCentPersonId;
    final shares = {for (final id in ids) id: Money.zero};
    final paid = {for (final id in ids) id: Money.zero};
    var expenses = Money.zero;

    for (final position in data.positions) {
      expenses += positionAmount(position, month);
      final amount = settlementAmount(position, month);
      if (amount.isZero || ids.isEmpty) continue;
      final split = computeShares(
        rule: position.split,
        amount: amount,
        personIds: ids,
        payerId: position.payerId,
        restPersonId: restId,
      );
      if (paid.containsKey(position.payerId)) {
        paid[position.payerId] = paid[position.payerId]! + amount;
      }
      for (final entry in split.entries) {
        if (shares.containsKey(entry.key)) {
          shares[entry.key] = shares[entry.key]! + entry.value;
        }
      }
    }

    final perPerson = {
      for (final id in ids)
        id: PersonMonth(
          personId: id,
          income: incomeOf(id, month),
          share: shares[id]!,
          paid: paid[id]!,
        ),
    };
    final income = householdIncome(month);
    return MonthSummary(
      month: month,
      income: income,
      expenses: expenses,
      status: statusFor(income - expenses),
      perPerson: perPerson,
      transfers: settle({for (final e in perPerson.entries) e.key: e.value.balance}, ids),
    );
  }

  List<MonthSummary> range(YearMonth from, int count) =>
      [for (var i = 0; i < count; i++) summarize(from.addMonths(i))];
}
