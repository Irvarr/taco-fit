// lib/main.dart
//
// Startup sequence:
//   1. Ensure the Flutter binding
//   2. Run AppBootstrap (Hive → migrations → local profile → food data
//      → food catalogue)
//   3. Mount the provider tree only once bootstrap has succeeded
//
// Bootstrap runs inside the widget tree rather than before runApp() so a
// failure can render a real screen with a retry button instead of crashing
// before the first frame.
//
// Tree shape matters here: MultiProvider sits ABOVE MaterialApp so that routes
// pushed onto the app's Navigator (the Log Food screen) inherit the providers.

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import 'app/app_bootstrap.dart';
import 'app/app_shell.dart';
import 'app/startup_failure_screen.dart';
import 'food/food_repository.dart';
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

  /// Which stage is running, so the splash can say so. A ValueNotifier rather
  /// than setState because stages fire while the FutureBuilder is already
  /// waiting, and rebuilding the whole app for a caption would restart it.
  final ValueNotifier<BootstrapStage?> _stage = ValueNotifier<BootstrapStage?>(
    null,
  );

  @override
  void initState() {
    super.initState();
    _bootstrap = _start();
  }

  @override
  void dispose() {
    _stage.dispose();
    super.dispose();
  }

  Future<BootstrapResult> _start() =>
      AppBootstrap.run(onStage: (stage) => _stage.value = stage);

  /// Re-runs startup from the failure screen. Every stage is idempotent, so a
  /// retry after a transient failure recovers without touching stored data.
  void _retry() {
    setState(() => _bootstrap = _start());
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<BootstrapResult>(
      future: _bootstrap,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return _AppScaffold(home: _StartupSplash(stage: _stage));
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

            // Catalogue food access. Always present and always usable: with no
            // catalogue installed this is an UnavailableFoodRepository that
            // answers every query with nothing, so screens never branch on
            // null. Phase 5 moves search onto it.
            Provider<FoodRepository>.value(value: result.foodRepository),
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

/// Brief holding screen while the local database opens.
///
/// Usually a single frame, so it stays silent — a caption that flashes for
/// 16ms is worse than none. Installing a catalogue is the one stage that can
/// take long enough to need explaining, so that is the only one named.
class _StartupSplash extends StatelessWidget {
  final ValueListenable<BootstrapStage?> stage;

  const _StartupSplash({required this.stage});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF2F2F7),
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const CircularProgressIndicator(color: Color(0xFFE8622A)),
            ValueListenableBuilder<BootstrapStage?>(
              valueListenable: stage,
              builder: (context, value, _) {
                if (value != BootstrapStage.catalog) {
                  return const SizedBox(height: 24);
                }
                return const Padding(
                  padding: EdgeInsets.only(top: 24),
                  child: Text(
                    'Preparing food database…',
                    style: TextStyle(fontSize: 14, color: Color(0xFF6B6B6B)),
                  ),
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}
