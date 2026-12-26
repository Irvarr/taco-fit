// lib/app/app_shell.dart
//
// The three tabs. Back goes from any tab to the diary, then to today, and only
// then leaves the app.

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../core/diary_date.dart';
import '../database/box_recovery.dart';
import '../providers/meal_log_provider.dart';
import '../screens/diary_screen.dart';
import '../screens/goals_screen.dart';
import '../screens/history_screen.dart';
import '../screens/settings_screen.dart';

class AppShell extends StatefulWidget {
  /// Damaged files repaired while starting. The user is told once.
  final List<BoxRecovery> recoveries;

  const AppShell({super.key, this.recoveries = const <BoxRecovery>[]});

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> with WidgetsBindingObserver {
  static const int _diary = 0;
  static const int _goals = 2;

  int _tab = _diary;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (widget.recoveries.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _explainRecovery());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      context.read<MealLogProvider>().handleResume();
    }
  }

  void _explainRecovery() {
    if (!mounted) return;
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Some data was damaged'),
        content: const Text(
          'Part of the app’s storage could not be read. Everything readable '
          'was kept, and a copy of the original file was saved. Please check '
          'your recent days for anything missing.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('OK'),
          ),
        ],
      ),
    );
  }

  void _openDay(DiaryDate day) {
    context.read<MealLogProvider>().setActiveDay(day);
    setState(() => _tab = _diary);
  }

  void _select(int tab) {
    // Tapping Diary while already on it returns to today.
    if (tab == _diary && _tab == _diary) {
      context.read<MealLogProvider>().goToToday();
    }
    FocusScope.of(context).unfocus();
    setState(() => _tab = tab);
  }

  @override
  Widget build(BuildContext context) {
    final onToday = context.select<MealLogProvider, bool>(
      (log) => log.isViewingToday,
    );
    final settingsButton = IconButton(
      tooltip: 'Settings',
      icon: const Icon(Icons.settings_outlined),
      onPressed: () => Navigator.of(
        context,
      ).push(MaterialPageRoute<void>(builder: (_) => const SettingsScreen())),
    );

    return PopScope(
      canPop: _tab == _diary && onToday,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (_tab != _diary) {
          setState(() => _tab = _diary);
        } else {
          context.read<MealLogProvider>().goToToday();
        }
      },
      child: Scaffold(
        body: IndexedStack(
          index: _tab,
          children: [
            DiaryScreen(
              settingsButton: settingsButton,
              onOpenGoals: () => setState(() => _tab = _goals),
            ),
            // Only built while showing: it reads the whole diary.
            if (_tab == 1)
              HistoryScreen(settingsButton: settingsButton, onOpenDay: _openDay)
            else
              const SizedBox.shrink(),
            GoalsScreen(settingsButton: settingsButton),
          ],
        ),
        bottomNavigationBar: NavigationBar(
          selectedIndex: _tab,
          onDestinationSelected: _select,
          destinations: const [
            NavigationDestination(
              icon: Icon(Icons.menu_book_outlined),
              selectedIcon: Icon(Icons.menu_book_rounded),
              label: 'Diary',
            ),
            NavigationDestination(
              icon: Icon(Icons.bar_chart_rounded),
              label: 'History',
            ),
            NavigationDestination(
              icon: Icon(Icons.flag_outlined),
              selectedIcon: Icon(Icons.flag_rounded),
              label: 'Goals',
            ),
          ],
        ),
      ),
    );
  }
}
