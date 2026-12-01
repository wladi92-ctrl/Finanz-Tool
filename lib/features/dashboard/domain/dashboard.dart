import '../../../core/money/money.dart';
import '../../../core/time/year_month.dart';
import '../../budget/domain/budget_calculator.dart';
import '../../budget/domain/schedule.dart';

enum UpcomingKind { specialPayment, reminder, dueExpense }

class UpcomingItem {
  const UpcomingItem({
    required this.date,
    required this.title,
    required this.kind,
    this.amount,
  });

  final DateTime date;
  final String title;
  final UpcomingKind kind;
  final Money? amount;
}

class DashboardData {
  const DashboardData({
    required this.current,
    required this.next12,
    required this.upcoming,
    required this.selfPersonId,
  });

  final MonthSummary current;
  final List<MonthSummary> next12;
  final List<UpcomingItem> upcoming;
  final String? selfPersonId;

  PersonMonth? get self => selfPersonId == null ? null : current.perPerson[selfPersonId];
}

/// Dashboard für [today]: aktueller Monat, 12-Monats-Vorschau und
/// Termine der nächsten 30 Tage (Sonderzahlungen, Erinnerungen,
/// nicht-monatliche Fälligkeiten).
DashboardData buildDashboard(BudgetCalculator calc, DateTime today) {
  final data = calc.data;
  final day = DateTime(today.year, today.month, today.day);
  final horizon = day.add(const Duration(days: 30));
  final current = YearMonth.fromDate(day);

  bool inWindow(DateTime d) => !d.isBefore(day) && !d.isAfter(horizon);

  final upcoming = <UpcomingItem>[];
  for (final special in data.specialPayments) {
    final date = special.month.firstDay;
    final relevant = inWindow(date) || special.month == current;
    if (relevant) {
      final person = data.personById(special.personId)?.name ?? '?';
      upcoming.add(UpcomingItem(
        date: date,
        title: '${special.label} ($person)',
        kind: UpcomingKind.specialPayment,
        amount: special.amount,
      ));
    }
  }
  for (final note in data.notes) {
    final due = note.dueDate;
    if (!note.reminder || note.done || due == null) continue;
    if (due.isAfter(horizon)) continue;
    // Überfällige, offene Erinnerungen bleiben sichtbar.
    upcoming.add(UpcomingItem(date: due, title: note.body, kind: UpcomingKind.reminder));
  }
  final nextMonth = current.addMonths(1);
  for (final position in data.positions) {
    if (position.schedule.type == IntervalType.monthly) continue;
    for (final m in [current, nextMonth]) {
      if (!inWindow(m.firstDay) && m != current) continue;
      final amount = calc.positionAmount(position, m);
      if (amount.isZero) continue;
      upcoming.add(UpcomingItem(
        date: m.firstDay,
        title: position.name,
        kind: UpcomingKind.dueExpense,
        amount: amount,
      ));
    }
  }
  for (final debt in data.debts) {
    final due = debt.balloonMonth;
    if (due == null || !(due == current || inWindow(due.firstDay))) continue;
    final amount = calc.debtPlan(debt).balloonPayment;
    if (amount == null || amount.isZero) continue;
    upcoming.add(UpcomingItem(
      date: due.firstDay,
      title: 'Schlussrate ${data.positionById(debt.positionId)?.name ?? ''}',
      kind: UpcomingKind.dueExpense,
      amount: amount,
    ));
  }
  for (final pot in data.pots) {
    for (final w in pot.withdrawals) {
      final month = calc.withdrawalMonth(w);
      if (!(month == current || inWindow(month.firstDay))) continue;
      upcoming.add(UpcomingItem(
        date: w.debtId == null ? w.date : month.firstDay,
        title: 'Entnahme ${pot.name}${w.note.isEmpty ? '' : ': ${w.note}'}',
        kind: UpcomingKind.specialPayment,
        amount: calc.withdrawalAmount(w),
      ));
    }
  }
  upcoming.sort((a, b) => a.date.compareTo(b.date));

  return DashboardData(
    current: calc.summarize(current),
    next12: calc.range(current, 12),
    upcoming: upcoming,
    selfPersonId: data.selfPersonId,
  );
}
