// lib/models/user_goals.dart
//
// UserGoals stores daily macro targets. Gram targets are the app's persisted
// source of truth; percentage fields are kept in sync for backward-compatible
// Hive storage and fast display.
//
// ⚠️  After editing this file, regenerate the adapter:
//     dart run build_runner build --delete-conflicting-outputs

import 'package:hive/hive.dart';

import '../database/hive_type_ids.dart';

part 'user_goals.g.dart';

@HiveType(typeId: HiveTypeIds.userGoals)
class UserGoals extends HiveObject {
  // ─── Goal mode ────────────────────────────────────────────────────────────
  static const String modeGrams = 'grams';
  static const String modePercent = 'percent';

  @HiveField(0)
  double calories;

  // Gram targets.
  @HiveField(1)
  double protein;

  @HiveField(2)
  double carbs;

  @HiveField(3)
  double fats;

  @HiveField(4)
  String goalMode;

  // Percentage targets. These are synced from grams/calories on save.
  @HiveField(5)
  double proteinPct;

  @HiveField(6)
  double carbsPct;

  @HiveField(7)
  double fatsPct;

  UserGoals({
    required this.calories,
    required this.protein,
    required this.carbs,
    required this.fats,
    this.goalMode = modeGrams,
    this.proteinPct = 30.0,
    this.carbsPct = 40.0,
    this.fatsPct = 30.0,
  });

  factory UserGoals.defaults() => UserGoals(
        calories: 2000,
        protein: 150,
        carbs: 200,
        fats: 2000 * 0.30 / 9,
        goalMode: modePercent,
        proteinPct: 30.0,
        carbsPct: 40.0,
        fatsPct: 30.0,
      );

  // ─── Effective gram targets ────────────────────────────────────────────────
  // Protein/carbs = 4 kcal/g, fat = 9 kcal/g.

  double get effectiveProtein => protein;

  double get effectiveCarbs => carbs;

  double get effectiveFats => fats;

  // ─── Percentage display ────────────────────────────────────────────────────

  double get displayProteinPct =>
      calories > 0 ? (protein * 4 / calories * 100).clamp(0.0, 100.0) : 0.0;

  double get displayCarbsPct =>
      calories > 0 ? (carbs * 4 / calories * 100).clamp(0.0, 100.0) : 0.0;

  double get displayFatsPct =>
      calories > 0 ? (fats * 9 / calories * 100).clamp(0.0, 100.0) : 0.0;

  double get percentTotal =>
      displayProteinPct + displayCarbsPct + displayFatsPct;

  UserGoals synced() => copyWith(
        goalMode: modePercent,
        proteinPct: displayProteinPct,
        carbsPct: displayCarbsPct,
        fatsPct: displayFatsPct,
      );

  UserGoals normalized() {
    final rawPctTotal = proteinPct + carbsPct + fatsPct;
    if (goalMode == modePercent && (rawPctTotal - 100).abs() < 0.05) {
      return UserGoals(
        calories: calories,
        protein: calories * proteinPct / 100 / 4,
        carbs: calories * carbsPct / 100 / 4,
        fats: calories * fatsPct / 100 / 9,
        goalMode: modePercent,
        proteinPct: proteinPct,
        carbsPct: carbsPct,
        fatsPct: fatsPct,
      );
    }
    return synced();
  }

  UserGoals copyWith({
    double? calories,
    double? protein,
    double? carbs,
    double? fats,
    String? goalMode,
    double? proteinPct,
    double? carbsPct,
    double? fatsPct,
  }) =>
      UserGoals(
        calories: calories ?? this.calories,
        protein: protein ?? this.protein,
        carbs: carbs ?? this.carbs,
        fats: fats ?? this.fats,
        goalMode: goalMode ?? this.goalMode,
        proteinPct: proteinPct ?? this.proteinPct,
        carbsPct: carbsPct ?? this.carbsPct,
        fatsPct: fatsPct ?? this.fatsPct,
      );

  @override
  String toString() => 'UserGoals(${calories.toStringAsFixed(0)} kcal | '
      'P:${effectiveProtein.toStringAsFixed(0)}g '
      'C:${effectiveCarbs.toStringAsFixed(0)}g '
      'F:${effectiveFats.toStringAsFixed(0)}g | mode:$goalMode)';
}
