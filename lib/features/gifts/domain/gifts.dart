import '../../../core/money/money.dart';
import '../../../core/time/year_month.dart';

enum GiftStatus {
  planned('geplant'),
  bought('gekauft');

  const GiftStatus(this.label);
  final String label;

  static GiftStatus fromName(String name) =>
      GiftStatus.values.firstWhere((s) => s.name == name, orElse: () => GiftStatus.planned);
}

/// Anlass/Person mit Geschenk-Budget. Die Summe pro Monat fließt in die
/// Budgetposition „Geschenke“ ([positionId]).
class GiftOccasion {
  const GiftOccasion({
    required this.id,
    required this.positionId,
    required this.name,
    required this.date,
    required this.budget,
    this.idea = '',
    this.status = GiftStatus.planned,
  });

  final String id;
  final String? positionId;
  final String name;
  final DateTime date;
  final Money budget;
  final String idea;
  final GiftStatus status;

  YearMonth get month => YearMonth.fromDate(date);
}
