// test/app/app_bootstrap_catalog_test.dart
//
// Startup runs five stages, and the split between them is the point: a broken
// local database must stop the app, and a broken food catalogue must not.
//
// So these tests drive the real AppBootstrap.run() — Hive, migrations, profile
// and all — and check that whatever the catalogue does, the app still starts
// and the user's data is still there.

import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:macro_taco/app/app_bootstrap.dart';
import 'package:macro_taco/core/diary_date.dart';
import 'package:macro_taco/database/hive_setup.dart';
import 'package:macro_taco/food/food_repository.dart';
import 'package:macro_taco/models/meal_entry.dart';
import 'package:macro_taco/services/catalog_installer.dart';
import 'package:macro_taco/services/food_data_loader.dart';

import '../support/catalog_fixture.dart';

/// path_provider has no implementation in a unit test, so Hive.initFlutter()
/// gets its directory from here. Everything else in the run is real.
void _mockPathProvider(Directory directory) {
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'),
        (call) async => directory.path,
      );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory root;
  late Directory catalogDirectory;

  setUp(() {
    root = Directory.systemTemp.createTempSync('taco_bootstrap_');
    catalogDirectory = Directory('${root.path}${Platform.pathSeparator}cat');
    _mockPathProvider(root);
    FoodDataLoader.clearCache();
  });

  tearDown(() async {
    await Hive.close();
    if (root.existsSync()) root.deleteSync(recursive: true);
  });

  Future<BootstrapResult> boot({
    CatalogSource source = const BytesCatalogSource(null),
    void Function(BootstrapStage)? onStage,
  }) {
    return AppBootstrap.run(
      catalogSource: source,
      catalogDirectory: catalogDirectory,
      onStage: onStage,
    );
  }

  group('with a catalogue', () {
    test('starts, installs it and exposes a working repository', () async {
      final result = await boot(
        source: BytesCatalogSource(CatalogFixture.bytes()),
      );

      expect(result.isFatal, isFalse);
      expect(result.catalogAvailable, isTrue);
      expect(
        result.catalogStatus!.metadata!.catalogVersion,
        CatalogFixture.version,
      );

      final results = await result.foodRepository.search('broccoli');
      expect(results.single.id, CatalogFixture.broccoliRaw);

      result.catalogStatus!.close();
    });

    test('reports every stage, in order, catalogue last', () async {
      final stages = <BootstrapStage>[];
      final result = await boot(
        source: BytesCatalogSource(CatalogFixture.bytes()),
        onStage: stages.add,
      );

      expect(stages, <BootstrapStage>[
        BootstrapStage.hive,
        BootstrapStage.migrations,
        BootstrapStage.profile,
        BootstrapStage.foodData,
        BootstrapStage.catalog,
      ]);
      result.catalogStatus!.close();
    });
  });

  group('without one', () {
    test('a missing catalogue is degraded, never fatal', () async {
      final result = await boot();

      expect(result.isFatal, isFalse);
      expect(result.failedStage, isNull);
      expect(result.catalogAvailable, isFalse);
      expect(result.localProfileId, isNotNull);
    });

    test('a rejected catalogue is degraded, never fatal', () async {
      final result = await boot(
        source: BytesCatalogSource(CatalogFixture.bytes(populateFts: false)),
      );

      expect(result.isFatal, isFalse);
      expect(result.catalogAvailable, isFalse);
      expect(result.catalogStatus!.problems, isNotEmpty);
    });

    test(
      'the repository is still callable, and answers with nothing',
      () async {
        final result = await boot();

        expect(result.foodRepository, isA<UnavailableFoodRepository>());
        expect(result.foodRepository.isAvailable, isFalse);
        expect(await result.foodRepository.search('chicken'), isEmpty);
      },
    );

    test('the diary is untouched by a catalogue failure', () async {
      // The whole reason the catalogue stage is non-fatal: user data lives in
      // a different store and must survive anything that happens to the
      // disposable one.
      var result = await boot();
      expect(result.isFatal, isFalse);

      final entry = MealEntry(
        id: 'entry-1',
        foodId: 'usda:sr_legacy:171077',
        foodName: 'Chicken, breast, raw',
        category: MealCategory.lunch,
        grams: 150,
        calories: 180,
        protein: 33.75,
        carbs: 0,
        fats: 3.93,
        processingLevel: 'unprocessed',
        loggedAt: DateTime(2026, 8, 30, 12),
        diaryDateIso: const DiaryDate(2026, 8, 30).iso,
      );
      await HiveSetup.mealsBox.put(entry.id, entry);

      await Hive.close();
      FoodDataLoader.clearCache();
      result = await boot(
        source: BytesCatalogSource(CatalogFixture.bytes(populateFts: false)),
      );

      expect(result.isFatal, isFalse);
      expect(
        HiveSetup.mealsBox.get('entry-1')!.foodName,
        'Chicken, breast, raw',
      );
    });
  });

  group('restarting', () {
    test('does not reinstall a catalogue that is already current', () async {
      var result = await boot(
        source: BytesCatalogSource(CatalogFixture.bytes()),
      );
      expect(result.catalogStatus!.outcome, CatalogInstallOutcome.installed);
      result.catalogStatus!.close();

      await Hive.close();
      FoodDataLoader.clearCache();
      result = await boot(
        source: BytesCatalogSource(
          CatalogFixture.bytes(),
          declaredVersion: CatalogFixture.version,
        ),
      );

      expect(
        result.catalogStatus!.outcome,
        CatalogInstallOutcome.alreadyCurrent,
      );
      expect(result.catalogAvailable, isTrue);
      result.catalogStatus!.close();
    });
  });
}
