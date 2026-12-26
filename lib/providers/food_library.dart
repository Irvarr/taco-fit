// lib/providers/food_library.dart
//
// Every food the user can log, whatever it is stored in: the USDA catalogue
// (SQLite), their own foods (Hive) and their favourites. Screens talk to this
// and never need to know which one answered.

import 'package:flutter/foundation.dart';

import '../database/catalog_schema.dart';
import '../food/catalog_food.dart';
import '../food/food_id.dart';
import '../food/food_repository.dart';
import '../food/food_resolver.dart';
import '../food/food_source.dart';
import '../models/meal_entry.dart';
import '../repositories/custom_food_repository.dart';
import '../repositories/food_snapshot_repository.dart';
import '../repositories/settings_repository.dart';

class FoodLibrary extends ChangeNotifier {
  final FoodRepository catalog;
  final CustomFoodRepository _custom;
  final FoodSnapshotRepository _snapshots;
  final SettingsRepository _settings;
  late final FoodResolver _resolver;

  late List<CatalogFood> _customFoods;
  late List<String> _favoriteIds;

  FoodLibrary({
    required this.catalog,
    CustomFoodRepository? custom,
    FoodSnapshotRepository? snapshots,
    SettingsRepository? settings,
  }) : _custom = custom ?? CustomFoodRepository(),
       _snapshots = snapshots ?? FoodSnapshotRepository(),
       _settings = settings ?? SettingsRepository() {
    _resolver = FoodResolver(catalog: catalog, snapshots: _snapshots);
    _load();
  }

  void _load() {
    _customFoods = _custom.getAll();
    _favoriteIds = _settings.favoriteIds;
  }

  /// Re-reads stored foods after a restore.
  void reload() {
    _load();
    notifyListeners();
  }

  // ─── Search ───────────────────────────────────────────────────────────────

  /// The user's own matching foods first, then the catalogue.
  Future<List<CatalogFood>> search(String query) async {
    final normalized = CatalogSchema.normalizeSearchText(query);
    if (normalized.isEmpty) return const <CatalogFood>[];
    final words = normalized.split(' ');
    final mine = _customFoods.where((food) {
      final name = CatalogSchema.normalizeSearchText(
        '${food.name} ${food.brand ?? ''}',
      );
      return words.every((w) => (' $name').contains(' $w'));
    });
    return <CatalogFood>[...mine, ...await catalog.search(query)];
  }

  // ─── Custom foods ─────────────────────────────────────────────────────────

  List<CatalogFood> get customFoods => List.unmodifiable(_customFoods);

  static bool isCustom(CatalogFood food) => food.source == FoodSource.custom;

  /// Creates a custom food, or replaces it when [food] already has an id here.
  Future<void> saveCustomFood(CatalogFood food) async {
    assert(FoodId.sourceOf(food.id) == FoodSource.custom);
    await _custom.save(food);
    reload();
  }

  Future<void> deleteCustomFood(String id) async {
    await _custom.delete(id);
    if (_favoriteIds.contains(id)) {
      await _settings.setFavoriteIds(
        _favoriteIds.where((f) => f != id).toList(),
      );
    }
    reload();
  }

  // ─── Favourites ───────────────────────────────────────────────────────────

  bool isFavorite(String foodId) => _favoriteIds.contains(foodId);

  Future<void> toggleFavorite(CatalogFood food) async {
    if (isFavorite(food.id)) {
      _favoriteIds = _favoriteIds.where((id) => id != food.id).toList();
    } else {
      _favoriteIds = <String>[food.id, ..._favoriteIds];
      // So a favourite survives the food leaving a later catalogue.
      if (!isCustom(food)) await _snapshots.captureIfAbsent(food);
    }
    notifyListeners();
    await _settings.setFavoriteIds(_favoriteIds);
  }

  Future<List<CatalogFood>> favorites() async {
    final out = <CatalogFood>[];
    for (final id in _favoriteIds) {
      final food = await getById(id);
      if (food != null) out.add(food);
    }
    return out;
  }

  // ─── Lookup ───────────────────────────────────────────────────────────────

  Future<CatalogFood?> getById(String id) async {
    final custom = _custom.getById(id);
    if (custom != null) return custom;
    return (await _resolver.resolve(id)).foodOrNull;
  }

  /// The food behind a logged meal, rebuilt from the entry itself when the
  /// original is gone. Null only for a quick add.
  ///
  /// The entry's own unit is always offered, so editing "2 large" never
  /// silently turns into grams.
  Future<CatalogFood?> foodForEntry(MealEntry entry) async {
    if (entry.isQuickAdd) return null;
    final recorded = entry.toFood();
    final current = await getById(entry.foodId);
    if (current == null) return recorded;
    if (recorded == null) return current;
    final missing = recorded.servings.where(
      (s) => !current.servings.any((c) => c.description == s.description),
    );
    return missing.isEmpty
        ? current
        : current.copyWith(servings: [...missing, ...current.servings]);
  }
}
