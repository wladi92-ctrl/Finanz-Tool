import '../../../core/money/money.dart';
import '../../../core/time/year_month.dart';
import 'settlement.dart';

/// Als ausgeglichen markierte Ausgleichszahlung.
class SettlementRecord {
  const SettlementRecord({
    required this.id,
    required this.month,
    required this.fromPersonId,
    required this.toPersonId,
    required this.amount,
    required this.settledAt,
  });

  final String id;
  final YearMonth month;
  final String fromPersonId;
  final String toPersonId;
  final Money amount;
  final DateTime settledAt;
}

enum SettlementState {
  /// Nichts auszugleichen.
  none,

  /// Offen.
  open,

  /// Markiert und deckungsgleich mit der aktuellen Rechnung.
  settled,

  /// Markiert, aber die Rechnung hat sich danach geändert.
  changed,
}

class MonthSettlement {
  const MonthSettlement({required this.month, required this.transfers, required this.records});

  final YearMonth month;
  final List<Transfer> transfers;
  final List<SettlementRecord> records;

  SettlementState get state {
    if (records.isEmpty) return transfers.isEmpty ? SettlementState.none : SettlementState.open;
    return _matches() ? SettlementState.settled : SettlementState.changed;
  }

  bool _matches() {
    if (records.length != transfers.length) return false;
    for (final t in transfers) {
      final hit = records.any((r) =>
          r.fromPersonId == t.fromPersonId && r.toPersonId == t.toPersonId && r.amount == t.amount);
      if (!hit) return false;
    }
    return true;
  }
}
