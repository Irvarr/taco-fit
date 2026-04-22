// lib/services/food_data_loader.dart
//
// Loads assets/foods.json once at startup and caches the result in memory.
// All search is done in-memory — no async needed after first load.
//
// Architecture note: This is a pure service with no state. It does NOT extend
// ChangeNotifier. Screens that need food data call FoodDataLoader.search()
// directly, or receive the loaded list via the Provider tree in a future phase.
//
// To swap to an API in a later phase: replace load() implementation only.
// The search() signature stays the same — screens never need to change.

import 'dart:convert';
import 'package:flutter/services.dart';
import '../models/food.dart';

class FoodDataLoader {
  // In-memory cache — populated once, lives for the app lifetime.
  static List<Food>? _cache;

  /// Load and parse foods.json. Returns cached result on subsequent calls.
  /// Must be awaited before any calls to search().
  static Future<List<Food>> load() async {
    if (_cache != null) return _cache!;

    try {
      final jsonString = await rootBundle.loadString('assets/foods.json');
      final List<dynamic> rawList = json.decode(jsonString) as List<dynamic>;
      _cache = rawList
          .map((raw) => Food.fromJson(raw as Map<String, dynamic>))
          .toList();

      // Sort alphabetically so search results feel predictable.
      _cache!.sort((a, b) => a.name.compareTo(b.name));

      return _cache!;
    } catch (e) {
      // Surface a clear error instead of a silent empty list.
      throw Exception('FoodDataLoader: failed to load foods.json — $e');
    }
  }

  /// Returns all cached foods. Throws if load() has not been called yet.
  static List<Food> all() {
    if (_cache == null) {
      throw StateError('FoodDataLoader.load() must be called before all()');
    }
    return _cache!;
  }

  /// Case-insensitive substring search across food names.
  /// Returns all foods if query is empty.
  /// Synchronous — suitable for real-time search field filtering.
  static List<Food> search(String query) {
    if (_cache == null) return [];

    final trimmed = query.trim();
    if (trimmed.isEmpty) return _cache!;

    final lower = trimmed.toLowerCase();
    return _cache!
        .where((food) => food.name.toLowerCase().contains(lower))
        .toList();
  }

  /// Returns a single food by ID, or null if not found.
  /// Used by the re-log feature in the history screen.
  static Food? findById(String id) {
    if (_cache == null) return null;
    try {
      return _cache!.firstWhere((f) => f.id == id);
    } catch (_) {
      return null;
    }
  }

  /// Clear the cache. Useful for testing.
  static void clearCache() => _cache = null;
}
