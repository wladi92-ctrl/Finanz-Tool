import '../../../core/money/money.dart';
import '../../budget/domain/models.dart';

/// Prüft eine Aufteilungsregel. Liefert eine Fehlermeldung oder null.
String? validateSplit(SplitRule rule, List<String> personIds) {
  final unknown = rule.shares.keys.where((id) => !personIds.contains(id));
  if (unknown.isNotEmpty) return 'Aufteilung enthält unbekannte Personen.';
  switch (rule.type) {
    case SplitType.single:
      if (rule.shares.length != 1) return 'Bitte genau eine Person wählen.';
    case SplitType.equal:
      return null;
    case SplitType.percent:
      if (rule.shares.isEmpty) return 'Bitte Prozentsätze angeben.';
      if (rule.shares.values.any((v) => v < 0)) return 'Prozentsätze dürfen nicht negativ sein.';
      final total = rule.shares.values.fold<int>(0, (a, b) => a + b);
      if (total != 10000) {
        return 'Prozentsätze müssen zusammen 100 % ergeben '
            '(aktuell ${(total / 100).toStringAsFixed(2).replaceAll('.', ',')} %).';
      }
    case SplitType.fixed:
      if (rule.shares.isEmpty) return 'Bitte Beträge angeben.';
  }
  return null;
}

/// Berechnet die Anteile je Person. Die Summe ist immer exakt [amount].
///
/// Rest-Cent (und bei festen Beträgen die Differenz zum Gesamtbetrag) gehen
/// deterministisch an [restPersonId], falls diese beteiligt ist, sonst an die
/// erste beteiligte Person in Reihenfolge von [personIds].
Map<String, Money> computeShares({
  required SplitRule rule,
  required Money amount,
  required List<String> personIds,
  required String payerId,
  String? restPersonId,
}) {
  final rest = restPersonId;

  List<String> ordered(Iterable<String> ids) {
    final set = ids.toSet();
    return [for (final id in personIds) if (set.contains(id)) id];
  }

  String restTarget(List<String> participants) =>
      (rest != null && participants.contains(rest)) ? rest : participants.first;

  Map<String, Money> withRemainder(List<String> participants, Map<String, Money> result) {
    final diff = amount - Money.sum(result.values);
    final target = restTarget(participants);
    result[target] = result[target]! + diff;
    return result;
  }

  switch (rule.type) {
    case SplitType.single:
      {
        final target = ordered(rule.shares.keys);
        return {target.isEmpty ? payerId : target.first: amount};
      }
    case SplitType.equal:
      {
        var participants = ordered(rule.shares.keys);
        if (participants.isEmpty) participants = List.of(personIds);
        if (participants.isEmpty) return {payerId: amount};
        final parts = amount.splitEqually(
          participants.length,
          remainderIndex: participants.indexOf(restTarget(participants)),
        );
        return {
          for (var i = 0; i < participants.length; i++) participants[i]: parts[i],
        };
      }
    case SplitType.percent:
      {
        final participants = ordered(rule.shares.keys);
        if (participants.isEmpty) return {payerId: amount};
        return withRemainder(participants, {
          for (final id in participants) id: amount.percent(rule.shares[id]!),
        });
      }
    case SplitType.fixed:
      {
        final participants = ordered(rule.shares.keys);
        if (participants.isEmpty) return {payerId: amount};
        return withRemainder(participants, {
          for (final id in participants) id: Money(rule.shares[id]!),
        });
      }
  }
}
