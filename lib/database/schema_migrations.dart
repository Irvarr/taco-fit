// lib/database/schema_migrations.dart
//
// Minimal, version-aware schema migration runner.
//
// Deliberately not a framework: it is a stored integer version plus an ordered
// list of steps. The repository does not yet need anything larger, and a small
// mechanism that is obviously correct beats a general one that is not.
//
// GUARANTEES
//   * Idempotent. Every step is individually guarded, so re-running a
//     migration is a no-op even if the version marker never advanced.
//   * Never destructive. Migrations only add or fill in data. Nothing here
//     deletes a box, clears a box, or drops a record.
//   * Forward-only. A store written by a newer build than the running app is
//     left completely alone rather than being downgraded.
//
// See docs/persistence_policy.md for the full policy.

import '../core/diary_date.dart';
import '../models/meal_entry.dart';
import 'hive_setup.dart';

/// What a migration run did. Surfaced by AppBootstrap for diagnostics.
class MigrationReport {
  /// Schema version found on disk before the run. 0 means "never migrated".
  final int fromVersion;

  /// Schema version on disk after the run.
  final int toVersion;

  /// MealEntry rows that had a diary date filled in by the v1 step.
  final int mealEntriesBackfilled;

  /// True when the stored data came from a newer build and was left untouched.
  final bool skippedNewerSchema;

  const MigrationReport({
    required this.fromVersion,
    required this.toVersion,
    this.mealEntriesBackfilled = 0,
    this.skippedNewerSchema = false,
  });

  /// Whether the run actually changed anything on disk.
  bool get didMigrate => fromVersion != toVersion || mealEntriesBackfilled > 0;

  @override
  String toString() =>
      'MigrationReport(v$fromVersion -> v$toVersion, '
      'backfilled: $mealEntriesBackfilled, skipped: $skippedNewerSchema)';
}

class SchemaMigrations {
  const SchemaMigrations._();

  /// Schema version this build expects.
  ///
  /// Bump this whenever a step is added below.
  ///   v1 — MealEntry.diaryDateIso introduced and backfilled.
  static const int currentVersion = 1;

  /// Key in HiveSetup.appMetaBox holding the on-disk schema version.
  static const String versionKey = 'schema_version';

  /// Reads the schema version recorded on disk. 0 means never migrated,
  /// which is also what a pre-versioning install reports.
  static int storedVersion() {
    final raw = HiveSetup.appMetaBox.get(versionKey);
    return raw is int ? raw : 0;
  }

  /// Runs every migration step needed to bring the store to [currentVersion].
  ///
  /// Requires the boxes to already be open.
  static Future<MigrationReport> run() async {
    final from = storedVersion();

    // Data written by a newer build. Leave it entirely alone — guessing at a
    // downgrade is how data gets destroyed.
    if (from > currentVersion) {
      return MigrationReport(
        fromVersion: from,
        toVersion: from,
        skippedNewerSchema: true,
      );
    }

    var backfilled = 0;
    if (from < 1) {
      backfilled = await _v1BackfillDiaryDates();
    }

    if (from != currentVersion) {
      await HiveSetup.appMetaBox.put(versionKey, currentVersion);
    }

    return MigrationReport(
      fromVersion: from,
      toVersion: currentVersion,
      mealEntriesBackfilled: backfilled,
    );
  }

  /// v1 — give every legacy MealEntry an explicit diary date.
  ///
  /// Entries written before diaryDateIso existed decode with a null value and
  /// fall back to deriving their day from loggedAt. That fallback is correct
  /// but timezone-dependent, so this pins each entry to the day it has always
  /// been displayed under, freezing it against a future timezone change.
  ///
  /// Idempotent: rows that already carry a diary date are skipped, so running
  /// this twice backfills nothing the second time.
  static Future<int> _v1BackfillDiaryDates() async {
    final box = HiveSetup.mealsBox;
    final updates = <dynamic, MealEntry>{};

    for (final key in box.keys) {
      final entry = box.get(key);
      if (entry == null) continue;
      if (entry.diaryDateIso != null) continue;
      updates[key] = entry.copyWith(
        diaryDateIso: DiaryDate.fromDateTime(entry.loggedAt).iso,
      );
    }

    if (updates.isNotEmpty) {
      await box.putAll(updates);
    }
    return updates.length;
  }
}
