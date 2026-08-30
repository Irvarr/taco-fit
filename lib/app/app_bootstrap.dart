// lib/app/app_bootstrap.dart
//
// Ordered, fail-safe application startup.
//
// Startup is split into explicit stages so a failure can name what broke and
// the UI can decide whether the app is dead or merely degraded:
//
//   1. hive        open the local database          — fatal on failure
//   2. migrations  bring the schema up to date      — fatal on failure
//   3. profile     ensure a local profile ID exists — fatal on failure
//   4. foodData    load the bundled food asset      — DEGRADED on failure
//   5. catalog     install and open the catalogue   — DEGRADED on failure
//
// Stages 1-3 are fatal because continuing would mean operating on a store that
// is unreadable or half-migrated, which risks writing corrupt data on top of
// recoverable data. Stages 4 and 5 are not: the diary, history and goals all
// work without any food database, so the app opens and only logging new food is
// impaired.
//
// Stage 5 is expected to report "no catalogue" until Phase 5 ships the built
// asset. That is a supported state, not a defect: it is the same path a device
// takes when an install fails, so it is exercised on every run rather than only
// in tests.
//
// DATA SAFETY: no failure path here deletes, clears or resets a box. A failed
// start leaves the user's data exactly as it was found, so a later build (or a
// deliberate, user-approved recovery flow) can still read it.

import 'dart:io';

import '../database/schema_migrations.dart';
import '../database/hive_setup.dart';
import '../food/food_repository.dart';
import '../food/food_search_config.dart';
import '../repositories/local_profile_repository.dart';
import '../services/catalog_installer.dart';
import '../services/catalog_service.dart';
import '../services/food_data_loader.dart';

/// Which startup stage was running when something failed.
enum BootstrapStage {
  hive('local database'),
  migrations('database migration'),
  profile('local profile'),
  foodData('food database'),
  catalog('food catalogue');

  const BootstrapStage(this.label);

  /// Human-readable stage name for the failure screen.
  final String label;
}

/// Outcome of a startup attempt.
class BootstrapResult {
  /// True when the app cannot run and the failure screen must be shown.
  final bool isFatal;

  /// The stage that failed, or null when startup fully succeeded.
  final BootstrapStage? failedStage;

  /// The captured error, retained for display and debugging.
  final Object? error;

  /// The captured stack trace, shown only in debug builds.
  final StackTrace? stackTrace;

  /// Stable local profile ID, available once startup gets past that stage.
  final String? localProfileId;

  /// What the migration runner did, for diagnostics.
  final MigrationReport? migrationReport;

  /// False when the food database failed to load (degraded, non-fatal).
  final bool foodDataAvailable;

  /// The catalogue's state. Never null after a non-fatal start, and always
  /// carries a usable [FoodRepository] even when no catalogue is installed.
  final CatalogStatus? catalogStatus;

  const BootstrapResult({
    required this.isFatal,
    this.failedStage,
    this.error,
    this.stackTrace,
    this.localProfileId,
    this.migrationReport,
    this.foodDataAvailable = false,
    this.catalogStatus,
  });

  /// Startup succeeded. [foodDataAvailable] may still be false (degraded).
  const BootstrapResult.success({
    required String this.localProfileId,
    required this.migrationReport,
    required this.foodDataAvailable,
    required this.catalogStatus,
  })  : isFatal = false,
        failedStage = null,
        error = null,
        stackTrace = null;

  /// Startup failed in a way the app cannot continue past.
  const BootstrapResult.fatal({
    required BootstrapStage this.failedStage,
    required this.error,
    this.stackTrace,
  })  : isFatal = true,
        localProfileId = null,
        migrationReport = null,
        foodDataAvailable = false,
        catalogStatus = null;

  /// True when the app is usable but the food database is missing.
  ///
  /// Deliberately not tied to the catalogue: until Phase 5 ships the built
  /// asset every start would otherwise report as degraded, which would make
  /// the flag useless for the state it exists to signal.
  bool get isDegraded => !isFatal && !foodDataAvailable;

  /// Whether catalogue search is backed by a real catalogue.
  bool get catalogAvailable => catalogStatus?.isAvailable ?? false;

  /// Food access for the app. Always usable; serves nothing when no catalogue
  /// is installed, so callers never branch on null.
  FoodRepository get foodRepository =>
      catalogStatus?.repository ?? const UnavailableFoodRepository();
}

class AppBootstrap {
  const AppBootstrap._();

  /// Runs every startup stage in order.
  ///
  /// Safe to call more than once, which is what the failure screen's retry
  /// button does: opening an already-open Hive box and re-registering an
  /// adapter are both no-ops, migrations are idempotent, and a catalogue that
  /// is already installed is not reinstalled.
  ///
  /// [onStage] fires as each stage starts, so the splash can say what is
  /// happening — installing a catalogue is the one stage slow enough to need
  /// it. [catalogSource] and [catalogDirectory] are injectable so tests drive
  /// the real path without the asset bundle or path_provider.
  static Future<BootstrapResult> run({
    void Function(BootstrapStage stage)? onStage,
    CatalogSource catalogSource = const BundledCatalogSource(),
    Directory? catalogDirectory,
    FoodSearchConfig searchConfig = const FoodSearchConfig(),
  }) async {
    onStage?.call(BootstrapStage.hive);
    try {
      await HiveSetup.init();
    } catch (error, stackTrace) {
      return BootstrapResult.fatal(
        failedStage: BootstrapStage.hive,
        error: error,
        stackTrace: stackTrace,
      );
    }

    onStage?.call(BootstrapStage.migrations);
    final MigrationReport migrationReport;
    try {
      migrationReport = await SchemaMigrations.run();
    } catch (error, stackTrace) {
      return BootstrapResult.fatal(
        failedStage: BootstrapStage.migrations,
        error: error,
        stackTrace: stackTrace,
      );
    }

    onStage?.call(BootstrapStage.profile);
    final String localProfileId;
    try {
      localProfileId = await LocalProfileRepository().ensureProfileId();
    } catch (error, stackTrace) {
      return BootstrapResult.fatal(
        failedStage: BootstrapStage.profile,
        error: error,
        stackTrace: stackTrace,
      );
    }

    // Non-fatal: load() reports failure instead of throwing, and the error
    // stays available on FoodDataLoader for the logging screen to surface.
    onStage?.call(BootstrapStage.foodData);
    final foodDataAvailable = await FoodDataLoader.load();

    // Non-fatal by construction: CatalogService.prepare() resolves every
    // failure to an unavailable repository rather than throwing, so no
    // catalogue problem can take the diary down with it.
    onStage?.call(BootstrapStage.catalog);
    final catalogStatus = await CatalogService.prepare(
      source: catalogSource,
      directory: catalogDirectory,
      config: searchConfig,
    );

    return BootstrapResult.success(
      localProfileId: localProfileId,
      migrationReport: migrationReport,
      foodDataAvailable: foodDataAvailable,
      catalogStatus: catalogStatus,
    );
  }
}
