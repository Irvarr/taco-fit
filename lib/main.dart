// lib/main.dart
//
// Startup sequence:
//   1. Ensure the Flutter binding
//   2. Run AppBootstrap (Hive → migrations → local profile → food data)
//   3. Mount the provider tree only once bootstrap has succeeded
//
// Bootstrap runs inside the widget tree rather than before runApp() so a
// failure can render a real screen with a retry button instead of crashing
// before the first frame.
//
// Tree shape matters here: MultiProvider sits ABOVE MaterialApp so that routes
// pushed onto the app's Navigator (the Log Food screen) inherit the providers.

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'app/app_bootstrap.dart';
import 'app/app_shell.dart';
import 'app/startup_failure_screen.dart';
import 'providers/goals_provider.dart';
import 'providers/meal_log_provider.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const MacroTacoApp());
}

class MacroTacoApp extends StatefulWidget {
  const MacroTacoApp({super.key});

  @override
  State<MacroTacoApp> createState() => _MacroTacoAppState();
}

class _MacroTacoAppState extends State<MacroTacoApp> {
  late Future<BootstrapResult> _bootstrap;

  @override
  void initState() {
    super.initState();
    _bootstrap = AppBootstrap.run();
  }

  /// Re-runs startup from the failure screen. Every stage is idempotent, so a
  /// retry after a transient failure recovers without touching stored data.
  void _retry() {
    setState(() => _bootstrap = AppBootstrap.run());
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<BootstrapResult>(
      future: _bootstrap,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const _AppScaffold(home: _StartupSplash());
        }

        // AppBootstrap catches its own stage errors, so this only fires if
        // something escaped it entirely. Treat it the same way regardless.
        if (snapshot.hasError) {
          return _AppScaffold(
            home: StartupFailureScreen(
              result: BootstrapResult(
                isFatal: true,
                error: snapshot.error,
                stackTrace: snapshot.stackTrace,
              ),
              onRetry: _retry,
            ),
          );
        }

        final result = snapshot.data!;
        if (result.isFatal) {
          return _AppScaffold(
            home: StartupFailureScreen(result: result, onRetry: _retry),
          );
        }

        return MultiProvider(
          providers: [
            // GoalsProvider first — MealLogProvider doesn't depend on it,
            // but screens read both, so order here is just convention.
            ChangeNotifierProvider(create: (_) => GoalsProvider()),

            // MealLogProvider owns the active day's meals and macro totals.
            ChangeNotifierProvider(create: (_) => MealLogProvider()),
          ],
          child: const _AppScaffold(home: AppShell()),
        );
      },
    );
  }
}

/// The MaterialApp wrapper, shared by the splash, failure and running states so
/// theme and title stay identical across all three.
class _AppScaffold extends StatelessWidget {
  final Widget home;

  const _AppScaffold({required this.home});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Taco Tuesday',
      debugShowCheckedModeBanner: false,
      theme: _buildTheme(),
      home: home,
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
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        color: const Color(0xFFF9F9F9),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: const Color(0xFFF2F2F2),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide.none,
        ),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 14,
        ),
      ),
    );
  }
}

/// Brief holding screen while the local database opens. Startup is fast enough
/// that this is usually a single frame.
class _StartupSplash extends StatelessWidget {
  const _StartupSplash();

  @override
  Widget build(BuildContext context) {
    return const Scaffold(
      backgroundColor: Color(0xFFF2F2F7),
      body: Center(
        child: CircularProgressIndicator(color: Color(0xFFE8622A)),
      ),
    );
  }
}
