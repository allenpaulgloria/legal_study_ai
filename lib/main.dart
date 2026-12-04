/// Application entry point and adaptive navigation shell for Legal Study AI PH.
///
/// Responsibility: Bootstraps the Flutter engine binding, attaches the root
/// Riverpod [ProviderScope] for dependency injection, and renders a responsive
/// Material 3 navigation frame (`NavigationBar` on phones, `NavigationRail` on
/// wide screens) without coupling any persistence or API logic into the shell.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'providers/app_providers.dart';
import 'screens/home_search_screen.dart';
import 'screens/settings_screen.dart';
import 'screens/socratic_quiz_screen.dart';
import 'theme/app_theme.dart';

/// Initializes Flutter platform bindings and mounts the root [ProviderScope].
///
/// Calling [WidgetsFlutterBinding.ensureInitialized] ensures platform channels
/// (`sqflite` and `shared_preferences`) are ready before any async providers
/// hydrate local state.
void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const ProviderScope(child: LegalStudyAiApp()));
}

/// Top-level [MaterialApp] wrapper reacting to persisted user theme preferences.
///
/// Subscribes to [settingsProvider] so light, dark, and system theme switches
/// propagate cleanly across all routes via Riverpod state management.
class LegalStudyAiApp extends ConsumerWidget {
  const LegalStudyAiApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settingsAsync = ref.watch(settingsProvider);
    final themeMode = settingsAsync.value?.themeMode ?? ThemeMode.system;

    return MaterialApp(
      title: 'Legal Study AI PH',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(),
      darkTheme: AppTheme.dark(),
      themeMode: themeMode,
      home: const AppShell(),
    );
  }
}

/// Adaptive top-level navigation container hosting the three primary study tabs.
///
/// Uses an [IndexedStack] to preserve each screen's widget state and scroll
/// position across tab switches (Screen Lifecycle preservation) while switching
/// dynamically between [NavigationBar] and [NavigationRail] at `760dp`.
class AppShell extends ConsumerWidget {
  const AppShell({super.key});

  static const List<Widget> _tabs = [
    HomeSearchScreen(),
    SocraticQuizScreen(),
    SettingsScreen(),
  ];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final currentIndex = ref.watch(navIndexProvider);
    final isWide = MediaQuery.sizeOf(context).width >= 760;

    if (isWide) {
      return Scaffold(
        body: Row(
          children: [
            NavigationRail(
              selectedIndex: currentIndex,
              onDestinationSelected: (i) =>
                  ref.read(navIndexProvider.notifier).setIndex(i),
              labelType: NavigationRailLabelType.all,
              destinations: const [
                NavigationRailDestination(
                  icon: Icon(Icons.balance_outlined),
                  selectedIcon: Icon(Icons.balance),
                  label: Text('Jurisprudence'),
                ),
                NavigationRailDestination(
                  icon: Icon(Icons.school_outlined),
                  selectedIcon: Icon(Icons.school),
                  label: Text('Socratic'),
                ),
                NavigationRailDestination(
                  icon: Icon(Icons.tune_outlined),
                  selectedIcon: Icon(Icons.tune),
                  label: Text('Settings'),
                ),
              ],
            ),
            const VerticalDivider(width: 1),
            Expanded(
              child: IndexedStack(index: currentIndex, children: _tabs),
            ),
          ],
        ),
      );
    }

    return Scaffold(
      body: IndexedStack(index: currentIndex, children: _tabs),
      bottomNavigationBar: NavigationBar(
        selectedIndex: currentIndex,
        onDestinationSelected: (i) =>
            ref.read(navIndexProvider.notifier).setIndex(i),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.balance_outlined),
            selectedIcon: Icon(Icons.balance),
            label: 'Jurisprudence',
          ),
          NavigationDestination(
            icon: Icon(Icons.school_outlined),
            selectedIcon: Icon(Icons.school),
            label: 'Socratic',
          ),
          NavigationDestination(
            icon: Icon(Icons.tune_outlined),
            selectedIcon: Icon(Icons.tune),
            label: 'Settings',
          ),
        ],
      ),
    );
  }
}
