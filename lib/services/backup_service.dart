// lib/services/backup_service.dart
//
// The user's data as one readable JSON file, out and back in.
//
// The diary lives only on this phone, so this is the user's way to keep it
// when the phone is lost or replaced, and to leave with it if they want to.
//
// RESTORING ONLY ADDS. The whole file is parsed and checked before anything is
// written, entries are merged by id, and nothing already on the device is ever
// deleted. A wrong or damaged file therefore costs nothing.

import 'dart:convert';

import '../core/diary_date.dart';
import '../database/hive_setup.dart';
import '../food/food_id.dart';
import '../food/food_source.dart';
import '../models/food_reference_snapshot.dart';
import '../models/meal_entry.dart';
import '../models/user_goals.dart';
import '../food/serving.dart';
import '../repositories/goals_repository.dart';
import '../repositories/settings_repository.dart';

/// A backup that cannot be used, with a reason fit to show the user.
class BackupException implements Exception {
  final String message;
  const BackupException(this.message);

  @override
  String toString() => message;
}

/// A parsed backup, checked and ready to restore.
class Backup {
  final DateTime? exportedAt;
  final List<MealEntry> meals;
  final List<FoodReferenceSnapshot> customFoods;
  final List<FoodReferenceSnapshot> savedFoods;
  final List<String> favoriteIds;
  final UserGoals? goals;

  const Backup({
    required this.exportedAt,
    required this.meals,
    required this.customFoods,
    required this.savedFoods,
    required this.favoriteIds,
    required this.goals,
  });

  int get days => meals.map((m) => m.diaryDate).toSet().length;
}

class BackupService {
  const BackupService();

  static const String _format = 'taco-tuesday-backup';
  static const int _version = 1;

  static String fileName([DateTime? now]) =>
      'taco-tuesday-${DiaryDate.today(now).iso}.json';

  // ─── Export ───────────────────────────────────────────────────────────────

  String export({DateTime? now}) {
    final goals = GoalsRepository().getGoals();
    return const JsonEncoder.withIndent(' ').convert(<String, Object?>{
      'format': _format,
      'version': _version,
      'exportedAt': (now ?? DateTime.now()).toUtc().toIso8601String(),
      'goals': <String, Object?>{
        'calories': goals.calories,
        'protein': goals.protein,
        'carbs': goals.carbs,
        'fats': goals.fats,
      },
      'favorites': SettingsRepository().favoriteIds,
      'customFoods': <Object?>[
        for (final f in HiveSetup.customFoodsBox.values) _foodToJson(f),
      ],
      'savedFoods': <Object?>[
        for (final f in HiveSetup.foodSnapshotsBox.values) _foodToJson(f),
      ],
      'meals': <Object?>[
        for (final m in HiveSetup.mealsBox.values) _mealToJson(m),
      ],
    });
  }

  static Map<String, Object?> _mealToJson(MealEntry m) => <String, Object?>{
    'id': m.id,
    'date': m.diaryDate.iso,
    'meal': m.category,
    'foodId': m.foodId,
    'name': m.foodName,
    'grams': m.grams,
    'servingQuantity': m.servingQuantity,
    'servingUnit': m.servingUnit,
    'calories': m.calories,
    'protein': m.protein,
    'carbs': m.carbs,
    'fat': m.fats,
    'nutrients': m.nutrients,
    'processingLevel': m.processingLevel,
    'loggedAt': m.loggedAt.toUtc().toIso8601String(),
    'updatedAt': m.updatedAt?.toUtc().toIso8601String(),
  };

  static Map<String, Object?> _foodToJson(
    FoodReferenceSnapshot f,
  ) => <String, Object?>{
    'id': f.foodId,
    'source': f.source,
    'name': f.name,
    'brand': f.brand,
    'baseUnit': f.baseUnit,
    'caloriesPer100': f.kcalPer100,
    'proteinPer100': f.proteinPer100,
    'carbsPer100': f.carbPer100,
    'fatPer100': f.fatPer100,
    'nutrientsPer100': f.extendedNutrients,
    'servings': <Object?>[for (final s in f.servings) s.toDomain().toJson()],
    'processingLevel': f.processingLevel,
    'catalogVersion': f.catalogVersion,
    'capturedAt': f.capturedAt.toUtc().toIso8601String(),
  };

  // ─── Import ───────────────────────────────────────────────────────────────

  /// Reads a backup without changing anything. Throws [BackupException].
  Backup parse(String contents) {
    final Object? json;
    try {
      json = jsonDecode(contents);
    } on FormatException {
      throw const BackupException('This file is not a Taco Tuesday backup.');
    }
    if (json is! Map<String, dynamic> || json['format'] != _format) {
      throw const BackupException('This file is not a Taco Tuesday backup.');
    }
    final version = json['version'];
    if (version is! int || version > _version) {
      throw const BackupException(
        'This backup was made by a newer version of the app. '
        'Update the app and try again.',
      );
    }
    try {
      return Backup(
        exportedAt: DateTime.tryParse('${json['exportedAt']}')?.toLocal(),
        meals: _list(json['meals'], _mealFromJson),
        customFoods: _list(
          json['customFoods'],
          _foodFromJson,
        ).where((f) => FoodId.sourceOf(f.foodId) == FoodSource.custom).toList(),
        savedFoods: _list(json['savedFoods'], _foodFromJson),
        favoriteIds: _list(json['favorites'], (v) => v as String),
        goals: _goalsFromJson(json['goals']),
      );
    } catch (_) {
      // One unreadable record fails the file: restoring most of a diary while
      // implying it was all of it would be worse.
      throw const BackupException(
        'This backup is damaged and cannot be read. Nothing was changed.',
      );
    }
  }

  /// Merges [backup] into the device. Returns how many meals were new.
  Future<int> restore(Backup backup) async {
    final meals = HiveSetup.mealsBox;
    final added = backup.meals.where((m) => !meals.containsKey(m.id)).length;
    // The later edit wins, so restoring an old file cannot undo a correction.
    await meals.putAll(<String, MealEntry>{
      for (final m in backup.meals)
        if (_isNewer(m, meals.get(m.id))) m.id: m,
    });
    await HiveSetup.customFoodsBox.putAll(<String, FoodReferenceSnapshot>{
      for (final f in backup.customFoods)
        if (!(HiveSetup.customFoodsBox
                .get(f.foodId)
                ?.capturedAt
                .isAfter(f.capturedAt) ??
            false))
          f.foodId: f,
    });
    await HiveSetup.foodSnapshotsBox.putAll(<String, FoodReferenceSnapshot>{
      for (final f in backup.savedFoods)
        if (!HiveSetup.foodSnapshotsBox.containsKey(f.foodId)) f.foodId: f,
    });
    final settings = SettingsRepository();
    await settings.setFavoriteIds(
      <String>{...settings.favoriteIds, ...backup.favoriteIds}.toList(),
    );
    final goals = backup.goals;
    if (goals != null) await GoalsRepository().saveGoals(goals);
    return added;
  }

  static bool _isNewer(MealEntry incoming, MealEntry? existing) {
    if (existing == null) return true;
    final mine = existing.updatedAt ?? existing.loggedAt;
    return (incoming.updatedAt ?? incoming.loggedAt).isAfter(mine);
  }

  static List<T> _list<T>(Object? value, T Function(Object?) read) => <T>[
    for (final item in value as List<dynamic>? ?? const []) read(item),
  ];

  static double _number(Object? value) {
    final number = (value as num).toDouble();
    if (!number.isFinite || number < 0) throw const FormatException();
    return number;
  }

  static double? _maybeNumber(Object? value) =>
      value == null ? null : _number(value);

  static Map<String, double>? _numbers(Object? value) => value == null
      ? null
      : <String, double>{
          for (final e in (value as Map<String, dynamic>).entries)
            e.key: _number(e.value),
        };

  static UserGoals? _goalsFromJson(Object? value) {
    if (value == null) return null;
    final json = value as Map<String, dynamic>;
    return UserGoals(
      calories: _number(json['calories']),
      protein: _number(json['protein']),
      carbs: _number(json['carbs']),
      fats: _number(json['fats']),
    ).synced();
  }

  static MealEntry _mealFromJson(Object? value) {
    final json = value as Map<String, dynamic>;
    final updatedAt = json['updatedAt'] as String?;
    return MealEntry(
      id: json['id'] as String,
      foodId: json['foodId'] as String,
      foodName: json['name'] as String,
      grams: _number(json['grams']),
      calories: _number(json['calories']),
      protein: _number(json['protein']),
      carbs: _number(json['carbs']),
      fats: _number(json['fat']),
      processingLevel:
          json['processingLevel'] as String? ?? MealEntry.processingUnknown,
      loggedAt: DateTime.parse(json['loggedAt'] as String).toLocal(),
      category: json['meal'] as String?,
      diaryDateIso: DiaryDate.parse(json['date'] as String).iso,
      updatedAt: updatedAt == null ? null : DateTime.parse(updatedAt).toLocal(),
      nutrients: _numbers(json['nutrients']),
      servingQuantity: _maybeNumber(json['servingQuantity']),
      servingUnit: json['servingUnit'] as String?,
    );
  }

  static FoodReferenceSnapshot _foodFromJson(Object? value) {
    final json = value as Map<String, dynamic>;
    return FoodReferenceSnapshot(
      foodId: json['id'] as String,
      source: json['source'] as String,
      name: json['name'] as String,
      brand: json['brand'] as String?,
      baseUnit: json['baseUnit'] as String? ?? 'g',
      kcalPer100: _maybeNumber(json['caloriesPer100']),
      proteinPer100: _maybeNumber(json['proteinPer100']),
      carbPer100: _maybeNumber(json['carbsPer100']),
      fatPer100: _maybeNumber(json['fatPer100']),
      extendedNutrients: _numbers(json['nutrientsPer100']),
      servings: <ServingSnapshot>[
        for (final s in json['servings'] as List<dynamic>? ?? const [])
          ServingSnapshot.fromDomain(
            Serving.fromJson(s as Map<String, dynamic>)!,
          ),
      ],
      processingLevel: json['processingLevel'] as String?,
      catalogVersion: json['catalogVersion'] as String?,
      capturedAt: DateTime.parse(json['capturedAt'] as String).toLocal(),
    );
  }
}
