// test/support/app_harness.dart
//
// The whole app on a real Hive store and the catalogue fixture, driven through
// its widgets. Storage uses real files, which only make progress in real time,
// so [settle] alternates between real time and animation time.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:macro_taco/app/app_shell.dart';
import 'package:macro_taco/database/box_recovery.dart';
import 'package:macro_taco/database/catalog_database.dart';
import 'package:macro_taco/food/food_repository.dart';
import 'package:macro_taco/food/sqlite_food_repository.dart';
import 'package:macro_taco/providers/food_library.dart';
import 'package:macro_taco/providers/goals_provider.dart';
import 'package:macro_taco/providers/meal_log_provider.dart';
import 'package:macro_taco/providers/settings_provider.dart';
import 'package:macro_taco/theme/app_theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import 'catalog_fixture.dart';
import 'hive_test_harness.dart';

class AppHarness {
  final WidgetTester tester;
  late final HiveTestStore _store;
  late final Directory _directory;
  CatalogDatabase? _catalog;
  late final MealLogProvider log;
  late final GoalsProvider goals;
  late final FoodLibrary library;

  AppHarness._(this.tester);

  static Future<AppHarness> start(
    WidgetTester tester, {
    bool withCatalog = true,
    Size size = const Size(390, 844),
    double textScale = 1,
    ThemeMode theme = ThemeMode.light,
    List<BoxRecovery> recoveries = const <BoxRecovery>[],
    DateTime Function()? now,
    Future<void> Function(AppHarness)? before,
  }) async {
    final app = AppHarness._(tester);
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.runAsync(() async {
      app._store = await HiveTestStore.open();
      app._directory = Directory.systemTemp.createTempSync('taco_app_');
      final FoodRepository repository;
      if (withCatalog) {
        final file = CatalogFixture.write('${app._directory.path}/catalog.db');
        app._catalog = CatalogDatabase.open(file.path);
        repository = SqliteFoodRepository(app._catalog!);
      } else {
        repository = const UnavailableFoodRepository();
      }
      app.log = MealLogProvider(now: now);
      app.goals = GoalsProvider();
      app.library = FoodLibrary(catalog: repository);
      await before?.call(app);
    });

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider(create: (_) => SettingsProvider()),
          ChangeNotifierProvider.value(value: app.goals),
          ChangeNotifierProvider.value(value: app.log),
          ChangeNotifierProvider.value(value: app.library),
        ],
        child: MaterialApp(
          theme: AppTheme.light(),
          darkTheme: AppTheme.dark(),
          themeMode: theme,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          ),
          home: AppShell(recoveries: recoveries),
        ),
      ),
    );
    await app.settle();
    return app;
  }

  /// Call at the end of every test, inside its body. Storage opened on the
  /// test's clock only closes while that clock is running.
  Future<void> stop() async {
    await tester.pumpWidget(const SizedBox());
    var closed = false;
    final closing = _store.dispose().whenComplete(() => closed = true);
    for (var i = 0; i < 100 && !closed; i++) {
      await _tick();
    }
    await closing;
    _catalog?.close();
    _directory.deleteSync(recursive: true);
  }

  Future<void> _tick() async {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 5)),
    );
    await tester.pump(const Duration(milliseconds: 100));
  }

  Future<void> settle() async {
    for (var i = 0; i < 8; i++) {
      await _tick();
    }
  }

  Future<void> tap(Finder finder) async {
    // Lists build only what is on screen, so look further down if needed.
    for (var i = 0; i < 12 && finder.evaluate().isEmpty; i++) {
      await tester.drag(
        find.byType(Scrollable).hitTestable().first,
        const Offset(0, -200),
      );
      await tester.pump();
    }
    await tester.ensureVisible(finder.first);
    await tester.pump();
    await tester.tap(finder.first);
    await settle();
  }

  Future<void> type(String label, String text) async {
    final field = find.ancestor(
      of: find.text(label),
      matching: find.byType(TextField),
    );
    await tester.ensureVisible(field.first);
    await tester.enterText(field.first, text);
    await settle();
  }

  Future<void> back() async {
    await tester.binding.handlePopRoute();
    await settle();
  }
}
