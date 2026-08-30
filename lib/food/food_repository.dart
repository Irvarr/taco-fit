// lib/food/food_repository.dart
//
// The boundary between the app and wherever food data lives.
//
// Screens, widgets and providers use this. They never open SQLite, never see
// a row, and never see a query — same rule the Phase 1 repositories established
// for Hive. Phase 4B implements it over the bundled catalogue; a future remote
// source slots in behind the same interface without touching a caller.

import 'catalog_food.dart';
import 'food_search_config.dart';
import 'gtin.dart';

/// Read access to food data. Implementations return domain objects only.
abstract interface class FoodRepository {
  /// Foods matching [query], best first.
  ///
  /// [limit] defaults to the configured result limit. An empty or
  /// whitespace-only query returns an empty list rather than the whole
  /// catalogue.
  Future<List<CatalogFood>> search(String query, {int? limit});

  /// The food with this stable id, or null if this source does not have it.
  ///
  /// Returns null rather than resolving fallbacks — that is [FoodResolver]'s
  /// job, and keeping them separate means a caller cannot accidentally treat a
  /// snapshot as live catalogue data.
  Future<CatalogFood?> getById(String foodId);

  /// Several foods by id, in one round trip. Missing ids are simply absent.
  Future<List<CatalogFood>> getByIds(Iterable<String> foodIds);

  /// The current food for a barcode, or null.
  ///
  /// [gtin] is normalised before lookup, so any of UPC-A, EAN-13 or GTIN-14
  /// finds the same product. Import-time GTIN collapse guarantees at most one
  /// current record per barcode, so this is unambiguous.
  Future<CatalogFood?> getByBarcode(String gtin);

  /// Follows [CatalogFood.supersededBy] to the current record for the same
  /// commercial product, or returns the food itself when it is already current.
  ///
  /// Returns null if the id is unknown.
  Future<CatalogFood?> currentVersionOf(String foodId);

  /// Whether the underlying source is ready to serve queries.
  ///
  /// False when the catalogue failed to install — a degraded state, not a
  /// fatal one: the diary, history and goals all work without it.
  bool get isAvailable;
}

/// A repository that serves nothing.
///
/// Used where a [FoodRepository] is structurally required but no catalogue is
/// installed, so callers exercise the same code path in the degraded case
/// instead of branching on null.
class UnavailableFoodRepository implements FoodRepository {
  const UnavailableFoodRepository();

  @override
  bool get isAvailable => false;

  @override
  Future<List<CatalogFood>> search(String query, {int? limit}) async =>
      const <CatalogFood>[];

  @override
  Future<CatalogFood?> getById(String foodId) async => null;

  @override
  Future<List<CatalogFood>> getByIds(Iterable<String> foodIds) async =>
      const <CatalogFood>[];

  @override
  Future<CatalogFood?> getByBarcode(String gtin) async => null;

  @override
  Future<CatalogFood?> currentVersionOf(String foodId) async => null;
}

/// An in-memory repository over a fixed food list.
///
/// Exists so Phase 4A's resolution contract is testable, and so later phases
/// can exercise UI against known data without a database. It is not the
/// production search implementation — that is Phase 4B, over SQLite FTS5 —
/// and its matching is deliberately simple.
class InMemoryFoodRepository implements FoodRepository {
  final Map<String, CatalogFood> _byId;
  final FoodSearchConfig config;

  InMemoryFoodRepository(
    Iterable<CatalogFood> foods, {
    this.config = const FoodSearchConfig(),
  }) : _byId = <String, CatalogFood>{
          for (final food in foods) food.id: food,
        };

  @override
  bool get isAvailable => true;

  @override
  Future<List<CatalogFood>> search(String query, {int? limit}) async {
    final normalized = query.trim().toLowerCase();
    if (normalized.isEmpty) return const <CatalogFood>[];

    final matches = _byId.values.where((food) {
      if (!food.isSearchable) return false;
      final haystack = '${food.name} ${food.brand ?? ''}'.toLowerCase();
      return normalized
          .split(RegExp(r'\s+'))
          .every((token) => haystack.contains(token));
    }).toList();

    matches.sort((a, b) => b.dataQuality.compareTo(a.dataQuality));
    final cap = limit ?? config.resultLimit;
    return matches.length > cap ? matches.sublist(0, cap) : matches;
  }

  @override
  Future<CatalogFood?> getById(String foodId) async => _byId[foodId];

  @override
  Future<List<CatalogFood>> getByIds(Iterable<String> foodIds) async =>
      <CatalogFood>[
        for (final id in foodIds)
          if (_byId[id] != null) _byId[id]!,
      ];

  @override
  Future<CatalogFood?> getByBarcode(String gtin) async {
    final normalized = Gtin.normalize(gtin);
    if (normalized == null) return null;

    CatalogFood? fallback;
    for (final food in _byId.values) {
      if (food.barcode != normalized) continue;
      if (food.isSearchable) return food;
      fallback ??= food;
    }
    // Only withdrawn records carry this barcode: follow the chain rather than
    // reporting a scanned product as unknown. Matches SqliteFoodRepository.
    return fallback == null ? null : currentVersionOf(fallback.id);
  }

  @override
  Future<CatalogFood?> currentVersionOf(String foodId) async {
    var food = _byId[foodId];
    if (food == null) return null;

    // Follow the supersession chain, guarding against a cycle in bad data.
    final seen = <String>{foodId};
    while (food != null && food.supersededBy != null) {
      final nextId = food.supersededBy!;
      if (!seen.add(nextId)) return food;
      final next = _byId[nextId];
      if (next == null) return food;
      food = next;
    }
    return food;
  }
}
