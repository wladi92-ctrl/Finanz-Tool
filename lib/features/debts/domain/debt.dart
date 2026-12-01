import '../../../core/money/money.dart';
import '../../../core/time/year_month.dart';

enum DebtEventType {
  extraPayment('Sondertilgung'),
  rateChange('Ratenänderung');

  const DebtEventType(this.label);
  final String label;

  static DebtEventType? fromName(String name) {
    for (final t in DebtEventType.values) {
      if (t.name == name) return t;
    }
    return null;
  }
}

class DebtEvent {
  const DebtEvent({required this.id, required this.month, required this.type, required this.amount});
  final String id;
  final YearMonth month;
  final DebtEventType type;
  final Money amount;
}

/// Schuld/Kredit. Name, Zahler, Aufteilung und Kategorie hängen an der
/// zugehörigen Budgetposition ([positionId]) – die Rate fließt so automatisch
/// ins Monatsbudget.
class Debt {
  const Debt({
    required this.id,
    required this.positionId,
    required this.principal,
    required this.startMonth,
    required this.rate,
    this.interestBp = 0,
    this.balloon,
    this.balloonMonth,
    this.events = const [],
  });

  final String id;
  final String positionId;

  /// Offener Betrag (bzw. Darlehensbetrag) vor der ersten Rate.
  final Money principal;

  /// Monat der ersten Rate.
  final YearMonth startMonth;
  final Money rate;

  /// Sollzins p. a. in Basispunkten (399 = 3,99 %), 0 = zinsfrei.
  final int interestBp;

  /// Vertraglich vereinbarte Schlussrate (Vergleichswert).
  final Money? balloon;

  /// Fälligkeit der Schlussrate. Dort wird die gesamte Restschuld fällig.
  final YearMonth? balloonMonth;
  final List<DebtEvent> events;

  /// Reguläre Rate im Monat (letzte Ratenänderung ab Monat zählt).
  Money rateAt(YearMonth month) {
    var result = rate;
    YearMonth? best;
    for (final e in events) {
      if (e.type != DebtEventType.rateChange || e.month > month) continue;
      if (best == null || e.month >= best) {
        best = e.month;
        result = e.amount;
      }
    }
    return result;
  }

  Money extraAt(YearMonth month) => Money.sum(
        events.where((e) => e.type == DebtEventType.extraPayment && e.month == month).map((e) => e.amount),
      );
}

class DebtMonth {
  const DebtMonth({
    required this.month,
    required this.opening,
    required this.interest,
    required this.regular,
    required this.extra,
    required this.balloon,
    required this.closing,
    required this.paused,
  });

  final YearMonth month;
  final Money opening;
  final Money interest;

  /// Reguläre Zahlung (gekürzt auf die Restschuld).
  final Money regular;
  final Money extra;

  /// Schlussrate (gesamte Restschuld bei Fälligkeit).
  final Money balloon;
  final Money closing;
  final bool paused;

  Money get total => regular + extra + balloon;

  /// Tilgungsanteil dieses Monats.
  Money get principalPaid => opening - closing;
}

class DebtPlan {
  const DebtPlan({required this.debt, required this.months, required this.paidOff});

  final Debt debt;
  final List<DebtMonth> months;

  /// false = mit den geplanten Raten nicht tilgbar (Rate deckt Zinsen nicht).
  final bool paidOff;

  /// Prognostiziertes Enddatum (letzte Zahlung), null = nicht absehbar.
  YearMonth? get endMonth => paidOff && months.isNotEmpty ? months.last.month : null;

  DebtMonth? monthAt(YearMonth month) {
    if (months.isEmpty) return null;
    final i = months.first.month.monthsUntil(month);
    if (i < 0 || i >= months.length) return null;
    return months[i];
  }

  Money paymentIn(YearMonth month) => monthAt(month)?.total ?? Money.zero;

  /// Restschuld nach dem Monat.
  Money balanceAfter(YearMonth month) {
    if (months.isEmpty || month < months.first.month) return debt.principal;
    final m = monthAt(month);
    if (m != null) return m.closing;
    return months.last.closing;
  }

  Money get totalInterest => Money.sum(months.map((m) => m.interest));
  Money get totalPaid => Money.sum(months.map((m) => m.total));

  /// Bezahlt bis einschließlich [month].
  Money paidUntil(YearMonth month) =>
      Money.sum(months.where((m) => m.month <= month).map((m) => m.total));

  /// Tatsächlich fällige Schlussrate laut Plan.
  Money? get balloonPayment {
    final due = debt.balloonMonth;
    if (due == null) return null;
    return monthAt(due)?.balloon;
  }
}

/// Tilgungsplan: Annuität mit monatlicher Verzinsung auf die Restschuld,
/// kaufmännisch auf Cent gerundet.
///
/// [overrides] sind die Monatswerte der Budgetposition: ein Override ersetzt
/// die reguläre Rate in diesem Monat (0 = Pause). Die letzte Zahlung wird
/// automatisch auf die Restschuld gekürzt – es wird nie mehr geplant als offen.
DebtPlan computeDebtPlan(Debt debt, Map<YearMonth, Money> overrides, {int maxMonths = 1200}) {
  final months = <DebtMonth>[];
  var balance = debt.principal.cents;
  var month = debt.startMonth;
  final balloonMonth = debt.balloonMonth;
  var count = 0;
  while (balance > 0 && count < maxMonths) {
    final opening = balance;
    final interest = debt.interestBp > 0 ? Money.roundDiv(balance * debt.interestBp, 120000) : 0;
    balance += interest;

    final override = overrides[month];
    final paused = override != null && override.isZero;
    final planned = override ?? debt.rateAt(month);
    final regular = _clamp(planned.cents, balance);
    balance -= regular;

    final extra = _clamp(debt.extraAt(month).cents, balance);
    balance -= extra;

    var balloon = 0;
    if (balloonMonth != null && month == balloonMonth) {
      balloon = balance;
      balance = 0;
    }

    months.add(DebtMonth(
      month: month,
      opening: Money(opening),
      interest: Money(interest),
      regular: Money(regular),
      extra: Money(extra),
      balloon: Money(balloon),
      closing: Money(balance),
      paused: paused,
    ));
    month = month.addMonths(1);
    count++;
  }
  return DebtPlan(debt: debt, months: months, paidOff: balance <= 0);
}

int _clamp(int value, int max) {
  if (value <= 0) return 0;
  return value > max ? max : value;
}
