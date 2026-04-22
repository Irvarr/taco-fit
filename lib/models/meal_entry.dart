// lib/models/meal_entry.dart
//
// MealEntry is a logged meal stored in Hive.
// It is a snapshot — macros are pre-calculated and stored at log time.
// This means past entries are never affected by future edits to foods.json.
//
// ⚠️  After editing this file, regenerate the adapter:
//     flutter pub run build_runner build --delete-conflicting-outputs

import 'package:flutter/material.dart';
import 'package:hive/hive.dart';

part 'meal_entry.g.dart';

// ─── MealCategory ─────────────────────────────────────────────────────────────

class MealCategory {
  static const String breakfast = 'breakfast';
  static const String lunch     = 'lunch';
  static const String dinner    = 'dinner';
  static const String snack     = 'snack';

  static const List<String> all = [breakfast, lunch, dinner, snack];

  static String labelFor(String? category) {
    switch (category) {
      case breakfast: return 'Breakfast';
      case lunch:     return 'Lunch';
      case dinner:    return 'Dinner';
      case snack:     return 'Snack';
      default:        return 'Meal';
    }
  }

  static IconData iconFor(String? category) {
    switch (category) {
      case breakfast: return Icons.wb_sunny_outlined;
      case lunch:     return Icons.wb_cloudy_outlined;
      case dinner:    return Icons.nightlight_round;
      case snack:     return Icons.cookie_outlined;
      default:        return Icons.restaurant_outlined;
    }
  }

  /// Returns the most appropriate category for the current time of day.
  static String defaultForNow() {
    final hour = DateTime.now().hour;
    if (hour < 10) return breakfast;
    if (hour < 14) return lunch;
    if (hour < 18) return snack;
    return dinner;
  }
}

@HiveType(typeId: 0)
class MealEntry extends HiveObject {
  /// Unique ID generated with the `uuid` package at log time.
  @HiveField(0)
  final String id;

  /// References Food.id from foods.json — useful for re-log and future API lookup.
  @HiveField(1)
  final String foodId;

  /// Snapshot of the food name at log time (food names could change in future DB updates).
  @HiveField(2)
  final String foodName;

  /// Grams the user entered.
  @HiveField(3)
  final double grams;

  // Pre-calculated macros for the logged gram weight.
  @HiveField(4)
  final double calories;

  @HiveField(5)
  final double protein;

  @HiveField(6)
  final double carbs;

  @HiveField(7)
  final double fats;

  /// Snapshot of processingLevel at log time for color-coding in history.
  @HiveField(8)
  final String processingLevel;

  /// When the meal was logged. Used to scope "today's" meals by date.
  @HiveField(9)
  final DateTime loggedAt;

  /// Meal category (breakfast / lunch / dinner / snack). Nullable for backward compat.
  @HiveField(10)
  final String? category;

  MealEntry({
    required this.id,
    required this.foodId,
    required this.foodName,
    required this.grams,
    required this.calories,
    required this.protein,
    required this.carbs,
    required this.fats,
    required this.processingLevel,
    required this.loggedAt,
    this.category,
  });

  /// Factory: build a MealEntry from a Food + gram input.
  /// This is the canonical way to create a log entry.
  factory MealEntry.fromFood({
    required String id,
    required food,  // Food — typed as dynamic to avoid circular import risk
    required double grams,
    String? category,
  }) {
    return MealEntry(
      id: id,
      foodId: food.id as String,
      foodName: food.name as String,
      grams: grams,
      calories: (food.caloriesPer100g as double) / 100 * grams,
      protein: (food.proteinPer100g as double) / 100 * grams,
      carbs: (food.carbsPer100g as double) / 100 * grams,
      fats: (food.fatsPer100g as double) / 100 * grams,
      processingLevel: food.processingLevel as String,
      loggedAt: DateTime.now(),
      category: category,
    );
  }

  @override
  String toString() => 'MealEntry($foodName, ${grams}g, ${calories.toStringAsFixed(0)} kcal)';
}
