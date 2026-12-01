import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/providers.dart';
import '../features/budget/presentation/matrix_screen.dart';
import '../features/budget/presentation/positions_screen.dart';
import '../features/dashboard/presentation/dashboard_screen.dart';
import '../features/income/presentation/income_screen.dart';
import '../features/onboarding/presentation/onboarding_screen.dart';
import '../features/settings/presentation/settings_screen.dart';
import '../shared/widgets/common.dart';

class _Destination {
  const _Destination(this.label, this.icon, this.selectedIcon);
  final String label;
  final IconData icon;
  final IconData selectedIcon;
}

const _destinations = [
  _Destination('Übersicht', Icons.dashboard_outlined, Icons.dashboard),
  _Destination('Matrix', Icons.table_chart_outlined, Icons.table_chart),
  _Destination('Positionen', Icons.list_alt_outlined, Icons.list_alt),
  _Destination('Einkommen', Icons.payments_outlined, Icons.payments),
  _Destination('Einstellungen', Icons.settings_outlined, Icons.settings),
];

class AppShell extends ConsumerStatefulWidget {
  const AppShell({super.key});

  @override
  ConsumerState<AppShell> createState() => _AppShellState();
}

class _AppShellState extends ConsumerState<AppShell> {
  int _index = 0;

  Widget _page() => switch (_index) {
        0 => const DashboardScreen(),
        1 => const MatrixScreen(),
        2 => const PositionsScreen(),
        3 => const IncomeScreen(),
        _ => const SettingsScreen(),
      };

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(budgetDataProvider);
    return AsyncDataView(
      value: async,
      builder: (data) {
        if (data.persons.isEmpty) return const OnboardingScreen();
        final body = Column(
          children: [
            if (data.hasDemoData) const _DemoBanner(),
            Expanded(child: _page()),
          ],
        );
        final wide = MediaQuery.sizeOf(context).width >= 840;
        if (wide) {
          return Scaffold(
            body: Row(
              children: [
                NavigationRail(
                  selectedIndex: _index,
                  onDestinationSelected: (i) => setState(() => _index = i),
                  labelType: NavigationRailLabelType.all,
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
                Expanded(child: body),
              ],
            ),
          );
        }
        return Scaffold(
          body: body,
          bottomNavigationBar: NavigationBar(
            selectedIndex: _index,
            onDestinationSelected: (i) => setState(() => _index = i),
            destinations: [
              for (final d in _destinations)
                NavigationDestination(icon: Icon(d.icon), selectedIcon: Icon(d.selectedIcon), label: d.label),
            ],
          ),
        );
      },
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
