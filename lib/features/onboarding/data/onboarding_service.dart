import '../../../core/money/money.dart';
import '../../../core/time/year_month.dart';
import '../../../data/repositories/budget_repository.dart';
import '../../budget/domain/models.dart';
import '../../budget/domain/schedule.dart';

class OnboardingCost {
  const OnboardingCost({
    required this.name,
    required this.amount,
    required this.interval,
    required this.start,
    required this.payerIndex,
    required this.shared,
    required this.categoryName,
  });

  final String name;
  final Money amount;
  final IntervalType interval;
  final YearMonth start;
  final int payerIndex;

  /// true = gleichmäßig auf alle Personen, false = trägt der Zahler allein.
  final bool shared;
  final String categoryName;
}

class OnboardingInput {
  const OnboardingInput({
    required this.personNames,
    required this.selfIndex,
    required this.incomes,
    required this.incomeStart,
    required this.costs,
  });

  final List<String> personNames;
  final int selfIndex;

  /// Nettoeinkommen je Person (gleiche Reihenfolge), null = nicht angegeben.
  final List<Money?> incomes;
  final YearMonth incomeStart;
  final List<OnboardingCost> costs;
}

/// Legt die Ersteinrichtung in einer Transaktion an. Keine erfundenen Werte:
/// Es wird nur gespeichert, was eingegeben wurde.
class OnboardingService {
  OnboardingService(this.repo);
  final BudgetRepository repo;

  Future<void> complete(OnboardingInput input) async {
    await repo.db.transaction(() async {
      await repo.ensureDefaultCategories();
      final categories = (await repo.load()).categories;
      final ids = <String>[];
      for (var i = 0; i < input.personNames.length; i++) {
        ids.add(await repo.savePerson(name: input.personNames[i], sortOrder: i));
      }
      await repo.setSetting(SettingKeys.selfPersonId, ids[input.selfIndex]);
      await repo.setSetting(SettingKeys.restCentPersonId, ids[input.selfIndex]);
      for (var i = 0; i < ids.length; i++) {
        final income = i < input.incomes.length ? input.incomes[i] : null;
        if (income == null) continue;
        await repo.saveIncome(IncomeDraft(
          personId: ids[i],
          name: 'Nettoeinkommen',
          amount: income,
          from: input.incomeStart,
        ));
      }
      for (final cost in input.costs) {
        String? categoryId;
        for (final c in categories) {
          if (c.name == cost.categoryName) categoryId = c.id;
        }
        final payer = ids[cost.payerIndex.clamp(0, ids.length - 1)];
        await repo.savePosition(PositionDraft(
          name: cost.name,
          categoryId: categoryId,
          payerId: payer,
          intervalType: cost.interval,
          start: cost.start,
          baseAmount: cost.amount,
          split: cost.shared
              ? const SplitRule(type: SplitType.equal)
              : SplitRule(type: SplitType.single, shares: {payer: 0}),
        ));
      }
    });
  }
}
