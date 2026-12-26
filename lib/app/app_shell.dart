// lib/app/app_shell.dart
//
// Tab structure:
//   0 — Today      (HomeScreen)
//   1 — Nutrition  (NutritionScreen)
//   2 — History    (HistoryScreen)
//   3 — Goals      (ProfileScreen)

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../providers/meal_log_provider.dart';
import '../screens/history_screen.dart';
import '../screens/home_screen.dart';
import '../screens/log_meal_screen.dart';
import '../screens/nutrition_screen.dart';
import '../screens/profile_screen.dart';

class AppShell extends StatefulWidget {
  const AppShell({super.key});

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  int _selectedIndex = 0;

  static const List<Widget> _screens = [
    HomeScreen(),
    NutritionScreen(),
    HistoryScreen(),
    ProfileScreen(),
  ];

  void _onTabSelected(int index) {
    if (index == 0 && _selectedIndex != 0) {
      context.read<MealLogProvider>().resetToToday();
    }
    setState(() => _selectedIndex = index);
  }

  void _openLogFood() {
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const LogMealScreen()),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: IndexedStack(
        index: _selectedIndex,
        children: _screens,
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _openLogFood,
        backgroundColor: const Color(0xFFE8622A),
        foregroundColor: Colors.white,
        elevation: 4,
        tooltip: 'Log Food',
        icon: const Icon(Icons.add_rounded, size: 22),
        label: const Text(
          'Log Food',
          style: TextStyle(fontWeight: FontWeight.w700),
        ),
      ),
      floatingActionButtonLocation: FloatingActionButtonLocation.centerDocked,
      bottomNavigationBar: _AppBottomNav(
        selectedIndex: _selectedIndex,
        onTabSelected: _onTabSelected,
      ),
    );
  }
}

class _AppBottomNav extends StatelessWidget {
  final int selectedIndex;
  final ValueChanged<int> onTabSelected;

  const _AppBottomNav({
    required this.selectedIndex,
    required this.onTabSelected,
  });

  @override
  Widget build(BuildContext context) {
    return BottomAppBar(
      color: Colors.white,
      elevation: 8,
      shape: const CircularNotchedRectangle(),
      notchMargin: 8,
      child: SizedBox(
        height: 72,
        child: Row(
          children: [
            _NavItem(
              index: 0,
              selectedIndex: selectedIndex,
              icon: Icons.home_outlined,
              selectedIcon: Icons.home_rounded,
              label: 'Today',
              onTap: onTabSelected,
            ),
            _NavItem(
              index: 1,
              selectedIndex: selectedIndex,
              icon: Icons.pie_chart_outline_rounded,
              selectedIcon: Icons.pie_chart_rounded,
              label: 'Nutrition',
              onTap: onTabSelected,
            ),
            const SizedBox(width: 124),
            _NavItem(
              index: 2,
              selectedIndex: selectedIndex,
              icon: Icons.history_outlined,
              selectedIcon: Icons.history_rounded,
              label: 'History',
              onTap: onTabSelected,
            ),
            _NavItem(
              index: 3,
              selectedIndex: selectedIndex,
              icon: Icons.track_changes_outlined,
              selectedIcon: Icons.track_changes_rounded,
              label: 'Goals',
              onTap: onTabSelected,
            ),
          ],
        ),
      ),
    );
  }
}

class _NavItem extends StatelessWidget {
  final int index;
  final int selectedIndex;
  final IconData icon;
  final IconData selectedIcon;
  final String label;
  final ValueChanged<int> onTap;

  const _NavItem({
    required this.index,
    required this.selectedIndex,
    required this.icon,
    required this.selectedIcon,
    required this.label,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final selected = index == selectedIndex;
    final color = selected ? const Color(0xFFE8622A) : const Color(0xFF8A8A8E);

    return Expanded(
      child: InkWell(
        onTap: () => onTap(index),
        borderRadius: BorderRadius.circular(16),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(selected ? selectedIcon : icon, color: color, size: 24),
              const SizedBox(height: 3),
              Text(
                label,
                style: TextStyle(
                  color: color,
                  fontSize: 11,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
