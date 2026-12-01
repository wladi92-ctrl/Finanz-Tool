import '../../../core/money/money.dart';
import '../../../core/time/year_month.dart';
import '../../../data/repositories/budget_repository.dart';
import '../../budget/domain/models.dart';
import '../../budget/domain/schedule.dart';
import '../../savings/domain/savings.dart';
import '../../../core/ids/ids.dart';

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

class OnboardingDebt {
  const OnboardingDebt({
    required this.name,
    required this.open,
    required this.rate,
    required this.firstRate,
    required this.payerIndex,
    this.interestBp = 0,
    this.balloon,
    this.balloonMonth,
  });

  final String name;
  final Money open;
  final Money rate;
  final YearMonth firstRate;
  final int payerIndex;
  final int interestBp;
  final Money? balloon;
  final YearMonth? balloonMonth;
}

class OnboardingPot {
  const OnboardingPot({
    required this.name,
    required this.balance,
    required this.rate,
    required this.payerIndex,
    required this.shared,
  });

  final String name;
  final Money balance;
  final Money rate;
  final int payerIndex;
  final bool shared;
}

class OnboardingInput {
  const OnboardingInput({
    required this.personNames,
    required this.selfIndex,
    required this.incomes,
    required this.incomeStart,
    required this.costs,
    this.debts = const [],
    this.pots = const [],
  });

  final List<String> personNames;
  final int selfIndex;

  /// Nettoeinkommen je Person (gleiche Reihenfolge), null = nicht angegeben.
  final List<Money?> incomes;
  final YearMonth incomeStart;
  final List<OnboardingCost> costs;
  final List<OnboardingDebt> debts;
  final List<OnboardingPot> pots;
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
      String? categoryNamed(String name) {
        for (final c in categories) {
          if (c.name == name) return c.id;
        }
        return null;
      }

      for (final debt in input.debts) {
        final payer = ids[debt.payerIndex.clamp(0, ids.length - 1)];
        await repo.saveDebt(DebtDraft(
          name: debt.name,
          categoryId: categoryNamed('Kredite'),
          payerId: payer,
          split: SplitRule(type: SplitType.single, shares: {payer: 0}),
          principal: debt.open,
          startMonth: debt.firstRate,
          rate: debt.rate,
          interestBp: debt.interestBp,
          balloon: debt.balloon,
          balloonMonth: debt.balloonMonth,
        ));
      }
      for (final pot in input.pots) {
        final payer = ids[pot.payerIndex.clamp(0, ids.length - 1)];
        await repo.savePot(PotDraft(
          name: pot.name,
          categoryId: categoryNamed('Sparen'),
          payerId: payer,
          split: pot.shared
              ? const SplitRule(type: SplitType.equal)
              : SplitRule(type: SplitType.single, shares: {payer: 0}),
          startBalance: pot.balance,
          startMonth: input.incomeStart,
          phases: [
            if (!pot.rate.isZero) SavingsPhase(id: newId(), from: input.incomeStart, rate: pot.rate),
          ],
        ));
      }

      for (final cost in input.costs) {
        final categoryId = categoryNamed(cost.categoryName);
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
