import '../money/money.dart';
import '../time/year_month.dart';

/// Neuer Betrag ab einem Monat (Gehaltsänderung, Preisänderung …).
class AmountChange {
  const AmountChange({required this.id, required this.from, required this.amount});

  final String id;
  final YearMonth from;
  final Money amount;
}

/// Liefert den gültigen Betrag für [month]: die jüngste Änderung, deren
/// Startmonat <= [month] ist, sonst [base].
Money resolveAmount(Money base, List<AmountChange> changes, YearMonth month) {
  var result = base;
  YearMonth? best;
  for (final change in changes) {
    if (change.from > month) continue;
    if (best == null || change.from >= best) {
      best = change.from;
      result = change.amount;
    }
  }
  return result;
}
