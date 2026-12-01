import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/providers.dart';
import '../features/actuals/presentation/actuals_screen.dart';
import '../features/budget/presentation/matrix_screen.dart';
import '../features/budget/presentation/positions_screen.dart';
import '../features/dashboard/presentation/dashboard_screen.dart';
import '../features/debts/presentation/debts_screen.dart';
import '../features/gifts/presentation/gifts_screen.dart';
import '../features/income/presentation/income_screen.dart';
import '../features/onboarding/presentation/onboarding_screen.dart';
import '../features/reports/presentation/reports_screen.dart';
import '../features/savings/presentation/savings_screen.dart';
import '../features/scenarios/presentation/scenarios_screen.dart';
import '../features/settings/presentation/settings_screen.dart';
import '../features/split/presentation/settlement_screen.dart';
import '../shared/widgets/common.dart';

class _Destination {
  const _Destination(this.label, this.icon, this.selectedIcon, this.builder);
  final String label;
  final IconData icon;
  final IconData selectedIcon;
  final Widget Function() builder;
}

final _destinations = [
  _Destination('Übersicht', Icons.dashboard_outlined, Icons.dashboard, () => const DashboardScreen()),
  _Destination('Matrix', Icons.table_chart_outlined, Icons.table_chart, () => const MatrixScreen()),
  _Destination('Soll/Ist', Icons.receipt_long_outlined, Icons.receipt_long, () => const ActualsScreen()),
  _Destination('Ausgleich', Icons.compare_arrows_outlined, Icons.compare_arrows, () => const SettlementScreen()),
  _Destination('Schulden', Icons.credit_card_outlined, Icons.credit_card, () => const DebtsScreen()),
  _Destination('Sparen', Icons.savings_outlined, Icons.savings, () => const SavingsScreen()),
  _Destination('Szenarien', Icons.alt_route_outlined, Icons.alt_route, () => const ScenariosScreen()),
  _Destination('Auswertungen', Icons.insights_outlined, Icons.insights, () => const ReportsScreen()),
  _Destination('Geschenke', Icons.card_giftcard_outlined, Icons.card_giftcard, () => const GiftsScreen()),
  _Destination('Positionen', Icons.list_alt_outlined, Icons.list_alt, () => const PositionsScreen()),
  _Destination('Einkommen', Icons.payments_outlined, Icons.payments, () => const IncomeScreen()),
  _Destination('Einstellungen', Icons.settings_outlined, Icons.settings, () => const SettingsScreen()),
];

/// Auf dem Handy: die ersten vier direkt, der Rest unter „Mehr“.
const _mobileDirect = 4;

class AppShell extends ConsumerStatefulWidget {
  const AppShell({super.key});

  @override
  ConsumerState<AppShell> createState() => _AppShellState();
}

class _AppShellState extends ConsumerState<AppShell> {
  int _index = 0;

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(budgetDataProvider);
    return AsyncDataView(
      value: async,
      builder: (data) {
        if (data.persons.isEmpty) return const OnboardingScreen();
        final wide = MediaQuery.sizeOf(context).width >= 840;
        Widget body(Widget page) => Column(
              children: [
                if (data.hasDemoData) const _DemoBanner(),
                Expanded(child: page),
              ],
            );
        if (wide) {
          return Scaffold(
            body: Row(
              children: [
                NavigationRail(
                  selectedIndex: _index,
                  onDestinationSelected: (i) => setState(() => _index = i),
                  labelType: NavigationRailLabelType.all,
                  scrollable: true,
                  destinations: [
                    for (final d in _destinations)
                      NavigationRailDestination(
                        icon: Icon(d.icon),
                        selectedIcon: Icon(d.selectedIcon),
                        label: Text(d.label),
                      ),
                  ],
                ),
                const VerticalDivider(width: 1),
                Expanded(child: body(_destinations[_index].builder())),
              ],
            ),
          );
        }
        final mobileIndex = _index < _mobileDirect ? _index : _mobileDirect;
        return Scaffold(
          body: body(_index < _mobileDirect ? _destinations[_index].builder() : const _MoreScreen()),
          bottomNavigationBar: NavigationBar(
            selectedIndex: mobileIndex,
            onDestinationSelected: (i) => setState(() => _index = i),
            destinations: [
              for (final d in _destinations.take(_mobileDirect))
                NavigationDestination(icon: Icon(d.icon), selectedIcon: Icon(d.selectedIcon), label: d.label),
              const NavigationDestination(icon: Icon(Icons.more_horiz), label: 'Mehr'),
            ],
          ),
        );
      },
    );
  }
}

class _MoreScreen extends StatelessWidget {
  const _MoreScreen();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Mehr')),
      body: ListView(
        children: [
          for (final d in _destinations.skip(_mobileDirect))
            ListTile(
              leading: Icon(d.icon),
              title: Text(d.label),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => d.builder())),
            ),
        ],
      ),
    );
  }
}

class _DemoBanner extends ConsumerWidget {
  const _DemoBanner();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.tertiaryContainer,
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
          child: Row(
            children: [
              Icon(Icons.science_outlined, color: scheme.onTertiaryContainer),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Demo-Daten aktiv – keine echten Werte.',
                  style: TextStyle(color: scheme.onTertiaryContainer),
                ),
              ),
              TextButton(
                onPressed: () async {
                  final ok = await confirm(
                    context,
                    'Demo-Daten löschen?',
                    'Alle als Demo markierten Datensätze werden endgültig entfernt. '
                        'Eigene Einträge, die sich auf Demo-Personen beziehen, verlieren dabei ihren Bezug.',
                  );
                  if (ok) await ref.read(budgetRepositoryProvider).deleteDemoData();
                },
                child: const Text('Löschen'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
