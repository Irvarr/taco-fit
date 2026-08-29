// lib/services/food_data_loader.dart
//
// Loads assets/foods.json once at startup and caches the result in memory.
// All search is done in-memory — no async needed after first load.
//
// Architecture note: This is a pure service with no state. It does NOT extend
// ChangeNotifier. Screens that need food data call FoodDataLoader.search()
// directly, or receive the loaded list via the Provider tree in a future phase.
//
// FAILURE BEHAVIOUR
// A missing or malformed asset is a degraded state, not a fatal one: the diary,
// history and goals all still work without it, so load() reports failure rather
// than throwing and taking the app down with it. The error is retained in
// [loadError] and surfaced by the logging screen — it is never swallowed.
// Accessors return empty results instead of throwing so a failed load cannot
// crash a widget build.

import 'dart:convert';

import 'package:flutter/services.dart';

import '../models/food.dart';

class FoodDataLoader {
  // In-memory cache — populated once, lives for the app lifetime.
  static List<Food>? _cache;
  static Object? _loadError;
  static StackTrace? _loadStackTrace;

  /// Whether the food database is available for searching.
  static bool get isLoaded => _cache != null;

  /// The error from the last failed [load], or null if loading succeeded.
  static Object? get loadError => _loadError;

  /// Stack trace accompanying [loadError]. Kept for debug diagnostics.
  static StackTrace? get loadStackTrace => _loadStackTrace;

  /// Load and parse foods.json. Returns cached result on subsequent calls.
  ///
  /// Returns true on success and false on failure; never throws, so startup
  /// can continue in a degraded state. Retryable: a later call re-attempts the
  /// load if the previous one failed.
  static Future<bool> load() async {
    if (_cache != null) return true;

    try {
      final jsonString = await rootBundle.loadString('assets/foods.json');
      final rawList = json.decode(jsonString) as List<dynamic>;
      final parsed = rawList
          .map((raw) => Food.fromJson(raw as Map<String, dynamic>))
          .toList();

      // Sort alphabetically so search results feel predictable.
      parsed.sort((a, b) => a.name.compareTo(b.name));

      _cache = parsed;
      _loadError = null;
      _loadStackTrace = null;
      return true;
    } catch (error, stackTrace) {
      _cache = null;
      _loadError = error;
      _loadStackTrace = stackTrace;
      return false;
    }
  }

  /// All cached foods, or an empty list if the database failed to load.
  ///
  /// Callers that need to distinguish "no foods" from "unavailable" check
  /// [isLoaded] or [loadError].
  static List<Food> all() => _cache ?? const <Food>[];

  /// Case-insensitive substring search across food names.
  /// Returns all foods if query is empty, and an empty list if unavailable.
  /// Synchronous — suitable for real-time search field filtering.
  static List<Food> search(String query) {
    final cache = _cache;
    if (cache == null) return const <Food>[];

    final trimmed = query.trim();
    if (trimmed.isEmpty) return cache;

    final lower = trimmed.toLowerCase();
    return cache
        .where((food) => food.name.toLowerCase().contains(lower))
        .toList();
  }

  /// Returns a single food by ID, or null if not found or unavailable.
  static Food? findById(String id) {
    final cache = _cache;
    if (cache == null) return null;
    for (final food in cache) {
      if (food.id == id) return food;
    }
    return null;
  }

  /// Clear the cache and any recorded error. Useful for testing.
  static void clearCache() {
    _cache = null;
    _loadError = null;
    _loadStackTrace = null;
  }
}
