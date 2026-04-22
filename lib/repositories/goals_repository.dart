// lib/repositories/goals_repository.dart
//
// GoalsRepository is the ONLY place that talks to HiveSetup.goalsBox.
// It stores a single UserGoals object under the constant key 'goals'.
//
// On first launch, getGoals() returns UserGoals.defaults() and immediately
// persists them so the box is never empty again.

import '../database/hive_setup.dart';
import '../models/user_goals.dart';

class GoalsRepository {
  static const String _key = 'goals';

  /// Read the stored goals.
  /// If no goals have been saved yet, writes and returns defaults.
  UserGoals getGoals() {
    final stored = HiveSetup.goalsBox.get(_key);

    if (stored != null) return stored;

    // First launch — seed defaults and persist immediately.
    final defaults = UserGoals.defaults();
    // Fire-and-forget write: provider will also call saveGoals on any edit,
    // but we want defaults persisted even if the user never visits Profile.
    HiveSetup.goalsBox.put(_key, defaults);
    return defaults;
  }

  /// Persist updated goals. Called from GoalsProvider after the user edits.
  Future<void> saveGoals(UserGoals goals) async {
    await HiveSetup.goalsBox.put(_key, goals);
  }

  /// Reset to defaults. Useful for a future "reset goals" button.
  Future<void> resetToDefaults() async {
    await HiveSetup.goalsBox.put(_key, UserGoals.defaults());
  }
}
