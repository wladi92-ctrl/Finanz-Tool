import '../../../core/domain/amount_change.dart';
import '../../../core/money/money.dart';
import '../../../core/time/year_month.dart';

/// Regelmäßiges Einkommen einer Person (z. B. Nettogehalt).
class IncomeStream {
  const IncomeStream({
    required this.id,
    required this.personId,
    required this.name,
    required this.amount,
    required this.from,
    this.to,
    this.changes = const [],
  });

  final String id;
  final String personId;
  final String name;
  final Money amount;
  final YearMonth from;
  final YearMonth? to;

  /// Gehaltsänderungen ab einem Monat.
  final List<AmountChange> changes;

  bool isActive(YearMonth month) {
    if (month < from) return false;
    final last = to;
    return last == null || month <= last;
  }

  Money amountIn(YearMonth month) =>
      isActive(month) ? resolveAmount(amount, changes, month) : Money.zero;
}

/// Einmalige Zahlung, z. B. 13. Gehalt oder Bonus.
class SpecialPayment {
  const SpecialPayment({
    required this.id,
    required this.personId,
    required this.month,
    required this.amount,
    required this.label,
  });

  final String id;
  final String personId;
  final YearMonth month;
  final Money amount;
  final String label;
}
