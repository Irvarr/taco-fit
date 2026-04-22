// lib/main.dart
//
// Startup sequence:
//   1. Init Hive (registers adapters, opens boxes)
//   2. Load foods.json into FoodDataLoader cache
//   3. Mount the Provider tree with real providers
//   4. runApp()

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'app/app_shell.dart';
import 'database/hive_setup.dart';
import 'providers/goals_provider.dart';
import 'providers/meal_log_provider.dart';
import 'services/food_data_loader.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // ── Step 1: Initialize Hive ──────────────────────────────────────────────
  await HiveSetup.init();

  // ── Step 2: Load food database into memory ───────────────────────────────
  await FoodDataLoader.load();

  // ── Step 3: Run app ───────────────────────────────────────────────────────
  runApp(const MacroTacoApp());
}

class MacroTacoApp extends StatelessWidget {
  const MacroTacoApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        // GoalsProvider first — MealLogProvider doesn't depend on it,
        // but screens read both, so order here is just convention.
        ChangeNotifierProvider(create: (_) => GoalsProvider()),

        // MealLogProvider owns today's meals and macro totals.
        ChangeNotifierProvider(create: (_) => MealLogProvider()),
      ],
      child: MaterialApp(
        title: 'Taco Tuesday',
        debugShowCheckedModeBanner: false,
        theme: _buildTheme(),
        home: const AppShell(),
      ),
    );
  }

  ThemeData _buildTheme() {
    return ThemeData(
      useMaterial3: true,
      colorScheme: ColorScheme.fromSeed(
        seedColor: const Color(0xFFE8622A),
        brightness: Brightness.light,
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
        ),
        color: const Color(0xFFF9F9F9),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: const Color(0xFFF2F2F2),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide.none,
        ),
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      ),
    );
  }
}


