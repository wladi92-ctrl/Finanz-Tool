import 'package:material_ui/material_ui.dart';
import 'package:flutter_localizations/flutter_localizations.dart' show GlobalWidgetsLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/providers.dart';
import '../features/security/presentation/app_lock.dart';
import 'shell.dart';

class FinanzApp extends ConsumerWidget {
  const FinanzApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final themeSetting = switch (ref.watch(budgetDataProvider)) {
      AsyncData(:final value) => value.settings.themeMode,
      _ => 'system',
    };
    final themeMode = switch (themeSetting) {
      'light' => ThemeMode.light,
      'dark' => ThemeMode.dark,
      _ => ThemeMode.system,
    };
    const seed = Color(0xFF2E6B5E);
    return MaterialApp(
      title: 'Finanztool',
      debugShowCheckedModeBanner: false,
      locale: const Locale('de', 'DE'),
      supportedLocales: const [Locale('de', 'DE')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
      ],
      themeMode: themeMode,
      theme: ThemeData(colorSchemeSeed: seed, brightness: Brightness.light),
      darkTheme: ThemeData(colorSchemeSeed: seed, brightness: Brightness.dark),
      home: const AppLockGate(child: AppShell()),
    );
  }
}
