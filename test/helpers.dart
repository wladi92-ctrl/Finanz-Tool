import 'package:finanztool/core/money/money.dart';
import 'package:finanztool/core/time/year_month.dart';
import 'package:finanztool/features/budget/domain/models.dart';
import 'package:finanztool/features/budget/domain/schedule.dart';

/// Synthetische Testdaten – keine echten Werte.
const personA = Person(id: 'a', name: 'A', sortOrder: 0);
const personB = Person(id: 'b', name: 'B', sortOrder: 1);

Position position({
  String id = 'p1',
  String name = 'Testposition',
  String payerId = 'a',
  IntervalType type = IntervalType.monthly,
  YearMonth start = const YearMonth(2027, 1),
  YearMonth? end,
  Set<int> customMonths = const {},
  int cents = 10000,
  SplitRule split = const SplitRule(type: SplitType.equal),
  Map<YearMonth, Money> overrides = const {},
  bool smooth = false,
}) =>
    Position(
      id: id,
      name: name,
      categoryId: null,
      payerId: payerId,
      schedule: Schedule(type: type, start: start, end: end, customMonths: customMonths),
      baseAmount: Money(cents),
      split: split,
      overrides: overrides,
      smoothSplit: smooth,
    );
