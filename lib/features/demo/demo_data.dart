import '../../core/domain/amount_change.dart';
import '../../core/ids/ids.dart';
import '../../core/money/money.dart';
import '../../core/time/year_month.dart';
import '../../data/repositories/budget_repository.dart';
import '../budget/domain/models.dart';
import '../budget/domain/schedule.dart';
import '../savings/domain/savings.dart';

/// Synthetischer Demo-Datensatz. Alle Datensätze sind als Demo markiert und
/// lassen sich über [BudgetRepository.deleteDemoData] rückstandslos löschen.
/// Enthält bewusst keine echten Werte.
class DemoData {
  DemoData(this.repo);

  final BudgetRepository repo;

  Future<void> load(DateTime today) async {
    if (await repo.hasAnyPersons()) {
      throw StateError('Demo-Daten lassen sich nur ohne vorhandene Daten laden.');
    }
    final now = YearMonth.fromDate(today);
    await repo.db.transaction(() async {
      await repo.ensureDefaultCategories(demo: true);
      final categories = await repo.load().then((d) => d.categories);
      String cat(String name) => categories.firstWhere((c) => c.name == name).id;

      final a = await _person('Demo-Person A', 0);
      final b = await _person('Demo-Person B', 1);
      await repo.setSetting(SettingKeys.selfPersonId, a, demo: true);
      await repo.setSetting(SettingKeys.restCentPersonId, a, demo: true);
      await repo.setSetting(SettingKeys.tightThresholdCents, '20000', demo: true);

      await repo.saveIncome(
        IncomeDraft(
          personId: a,
          name: 'Gehalt (Demo)',
          amount: Money.euros(2600),
          from: now.addMonths(-12),
          changes: [AmountChange(id: newId(), from: now.addMonths(4), amount: Money.euros(2750))],
        ),
        demo: true,
      );
      await repo.saveIncome(
        IncomeDraft(personId: b, name: 'Gehalt (Demo)', amount: Money.euros(2100), from: now.addMonths(-12)),
        demo: true,
      );
      final november = now.month <= 11 ? YearMonth(now.year, 11) : YearMonth(now.year + 1, 11);
      await repo.saveSpecialPayment(
        personId: a,
        month: november,
        amount: Money.euros(1800),
        label: '13. Gehalt (Demo)',
        demo: true,
      );

      Future<String> pos(
        String name,
        String category,
        int euros,
        String payer, {
        IntervalType interval = IntervalType.monthly,
        YearMonth? start,
        SplitRule? split,
        bool smooth = false,
      }) =>
          repo.savePosition(
            PositionDraft(
              name: name,
              categoryId: cat(category),
              payerId: payer,
              intervalType: interval,
              start: start ?? now.addMonths(-12),
              baseAmount: Money.euros(euros),
              split: split ?? const SplitRule(type: SplitType.equal),
              smoothSplit: smooth,
            ),
            demo: true,
          );

      await pos('Miete (Demo)', 'Wohnen', 980, a);
      await pos('Strom (Demo)', 'Energie', 85, a);
      await pos('Internet (Demo)', 'Kommunikation', 40, a);
      await pos('Lebensmittel (Demo)', 'Lebensmittel', 520, a);
      await pos('Versicherungen (Demo)', 'Versicherungen', 300, b,
          interval: IntervalType.quarterly, start: YearMonth(now.year, 1), smooth: true);
      await pos('Kfz-Steuer (Demo)', 'Mobilität', 180, a,
          interval: IntervalType.yearly, start: YearMonth(now.year, 3), split: SplitRule(type: SplitType.single, shares: {a: 0}));
      await pos('Streaming (Demo)', 'Abos', 18, b,
          split: SplitRule(type: SplitType.percent, shares: {a: 3333, b: 6667}));
      final handy = await pos('Handy (Demo)', 'Kommunikation', 25, b,
          split: SplitRule(type: SplitType.single, shares: {b: 0}));
      await repo.setOverride(handy, now.addMonths(2), Money.euros(89), demo: true);
      // Kredit mit Zins und Schlussrate, Schlussrate wird aus der Rücklage bezahlt.
      final autoKredit = await repo.saveDebt(
        DebtDraft(
          name: 'Autokredit (Demo)',
          categoryId: cat('Kredite'),
          payerId: a,
          split: SplitRule(type: SplitType.single, shares: {a: 0}),
          principal: Money.euros(18000),
          startMonth: now.addMonths(-10),
          rate: Money.euros(240),
          interestBp: 449,
          balloon: Money.euros(11350),
          balloonMonth: now.addMonths(26),
        ),
        demo: true,
      );
      await repo.saveDebt(
        DebtDraft(
          name: 'Ratenkauf Möbel (Demo)',
          categoryId: cat('Kredite'),
          payerId: b,
          split: const SplitRule(type: SplitType.equal),
          principal: Money.euros(1800),
          startMonth: now.addMonths(-3),
          rate: Money.euros(150),
        ),
        demo: true,
      );

      final ruecklage = await repo.savePot(
        PotDraft(
          name: 'Rücklage (Demo)',
          categoryId: cat('Sparen'),
          payerId: a,
          split: SplitRule(type: SplitType.single, shares: {a: 0}),
          startBalance: Money.euros(3500),
          startMonth: now,
          phases: [
            SavingsPhase(id: newId(), from: now, to: now.addMonths(11), rate: Money.euros(250)),
            SavingsPhase(id: newId(), from: now.addMonths(12), rate: Money.euros(350)),
          ],
        ),
        demo: true,
      );
      await repo.saveWithdrawal(
        potId: ruecklage,
        date: now.addMonths(26).firstDay,
        amount: Money.euros(11350),
        note: 'Schlussrate Autokredit',
        debtId: autoKredit,
        demo: true,
      );
      final haus = await repo.savePot(
        PotDraft(
          name: 'Haus (Demo)',
          categoryId: cat('Sparen'),
          payerId: a,
          split: SplitRule(type: SplitType.percent, shares: {a: 5000, b: 5000}),
          startBalance: Money.euros(12000),
          startMonth: now,
          returnBp: 250,
          phases: [SavingsPhase(id: newId(), from: now, rate: Money.euros(400))],
        ),
        demo: true,
      );
      await repo.saveGoal(
        potId: haus,
        target: Money.euros(60000),
        date: now.addMonths(96).firstDay,
        demo: true,
      );
      await repo.saveWithdrawal(
        potId: haus,
        date: now.addMonths(7).firstDay,
        amount: Money.euros(2500),
        note: 'Urlaub (Demo)',
        demo: true,
      );

      final geschenke = await repo.createGiftsPosition(
        placeholder: Money.euros(40),
        payerId: a,
        split: const SplitRule(type: SplitType.equal),
        categoryId: cat('Geschenke'),
        demo: true,
      );
      await repo.saveGift(
        positionId: geschenke,
        name: 'Geburtstag Demo-Freundin',
        date: now.addMonths(1).firstDay.add(const Duration(days: 11)),
        budget: Money.euros(60),
        idea: 'Buch',
        demo: true,
      );
      await repo.saveGift(
        positionId: geschenke,
        name: 'Weihnachten (Demo)',
        date: DateTime(now.month == 12 && today.day > 24 ? now.year + 1 : now.year, 12, 24),
        budget: Money.euros(250),
        demo: true,
      );
      for (var i = 0; i < 6; i++) {
        await repo.saveActual(
          date: DateTime(today.year, today.month, 1).add(Duration(days: i * 4)),
          amount: Money(4235 + i * 1117),
          categoryId: cat('Lebensmittel'),
          personId: i.isEven ? a : b,
          note: 'Einkauf (Demo)',
          demo: true,
        );
      }

      await repo.saveNote(
        positionId: handy,
        month: now.addMonths(2),
        body: 'Neues Gerät (Demo-Erinnerung)',
        dueDate: DateTime(today.year, today.month, today.day).add(const Duration(days: 10)),
        reminder: true,
        demo: true,
      );
    });
  }

  Future<String> _person(String name, int order) =>
      repo.savePerson(name: name, sortOrder: order, demo: true);
}
