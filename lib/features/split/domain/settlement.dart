import '../../../core/money/money.dart';

class Transfer {
  const Transfer({required this.fromPersonId, required this.toPersonId, required this.amount});
  final String fromPersonId;
  final String toPersonId;
  final Money amount;
}

/// Wandelt Salden (positiv = bekommt Geld, negativ = schuldet) in
/// Ausgleichszahlungen um. Deterministisch in Reihenfolge von [order].
List<Transfer> settle(Map<String, Money> balances, List<String> order) {
  final debtors = <MapEntry<String, int>>[];
  final creditors = <MapEntry<String, int>>[];
  for (final id in order) {
    final b = balances[id]?.cents ?? 0;
    if (b < 0) debtors.add(MapEntry(id, -b));
    if (b > 0) creditors.add(MapEntry(id, b));
  }
  final transfers = <Transfer>[];
  var d = 0;
  var c = 0;
  final debt = [for (final e in debtors) e.value];
  final credit = [for (final e in creditors) e.value];
  while (d < debtors.length && c < creditors.length) {
    final amount = debt[d] < credit[c] ? debt[d] : credit[c];
    if (amount > 0) {
      transfers.add(Transfer(
        fromPersonId: debtors[d].key,
        toPersonId: creditors[c].key,
        amount: Money(amount),
      ));
    }
    debt[d] -= amount;
    credit[c] -= amount;
    if (debt[d] == 0) d++;
    if (credit[c] == 0) c++;
  }
  return transfers;
}
