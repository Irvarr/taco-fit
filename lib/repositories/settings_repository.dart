// lib/repositories/settings_repository.dart
//
// Small preferences, kept in the app_meta box beside the schema version.

import '../database/hive_setup.dart';

class SettingsRepository {
  static const String _themeKey = 'theme_mode';
  static const String _favoritesKey = 'favorite_food_ids';
  static const String _goalsReviewedKey = 'goals_reviewed';

  /// 'system', 'light' or 'dark'.
  String get themeMode {
    final stored = HiveSetup.appMetaBox.get(_themeKey);
    return stored is String ? stored : 'system';
  }

  Future<void> setThemeMode(String mode) =>
      HiveSetup.appMetaBox.put(_themeKey, mode);

  /// Favourite food ids, most recently added first.
  List<String> get favoriteIds {
    final stored = HiveSetup.appMetaBox.get(_favoritesKey);
    return stored is List ? stored.whereType<String>().toList() : <String>[];
  }

  Future<void> setFavoriteIds(List<String> ids) =>
      HiveSetup.appMetaBox.put(_favoritesKey, ids);

  /// Whether the user has seen their goals, so the app stops suggesting it.
  bool get goalsReviewed => HiveSetup.appMetaBox.get(_goalsReviewedKey) == true;

  Future<void> setGoalsReviewed() =>
      HiveSetup.appMetaBox.put(_goalsReviewedKey, true);
}
