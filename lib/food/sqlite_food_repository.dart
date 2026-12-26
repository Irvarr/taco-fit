// lib/food/sqlite_food_repository.dart
//
// FoodRepository over the bundled SQLite catalogue.
//
// WHAT NEVER LEAVES THIS FILE: rows, integer keys, serving ids, SQL. Callers
// get CatalogFood and nothing else, which is what lets the catalogue's internal
// identifiers stay unstable across rebuilds without any consequence upstream.
// See lib/food/serving.dart for why serving.id in particular is dangerous.
//
// HYDRATION IS BATCHED. A page of results needs three queries in total — the
// FTS query, one servings query, one extended-nutrients query — never one per
// food. At 25 results the N+1 shape would be 51 queries for the same data.
//
// RANKING happens in Dart rather than in the SQL expression the Phase 2
// prototype used. The arithmetic is identical; doing it here means Phase 5 can
// re-tune FoodSearchConfig against real USDA data without editing query
// strings, which Phase 3 required while the weights remain provisional.

import 'package:flutter/foundation.dart';
import 'package:sqlite3/sqlite3.dart';

import '../database/catalog_database.dart';
import '../database/catalog_metadata.dart';
import '../database/catalog_schema.dart';
import 'catalog_food.dart';
import 'food_repository.dart';
import 'food_search_config.dart';
import 'gtin.dart';
import 'nutrient_amounts.dart';
import 'serving.dart';

/// Reads foods from an installed catalogue file.
class SqliteFoodRepository implements FoodRepository {
  final CatalogDatabase _catalog;

  /// Ranking weights and limits. Provisional until Phase 5 re-tunes them.
  final FoodSearchConfig config;

  SqliteFoodRepository(this._catalog, {this.config = const FoodSearchConfig()});

  /// Which catalogue build is being served, for diagnostics and update checks.
  CatalogMetadata get metadata => _catalog.metadata;

  Database get _database => _catalog.database;

  int _queryCount = 0;

  /// How many SQL statements this repository has run since it was created.
  ///
  /// Exists to keep hydration honest: a page of results must cost three
  /// queries, not one per food. Tests assert on it, and it is the first thing
  /// to look at if search ever gets slow.
  @visibleForTesting
  int get queryCount => _queryCount;

  /// Every read goes through here so nothing escapes the count.
  ResultSet _select(
    String sql, [
    List<Object?> parameters = const <Object?>[],
  ]) {
    _queryCount++;
    return _database.select(sql, parameters);
  }

  @override
  bool get isAvailable => true;

  // ─── Search ─────────────────────────────────────────────────────────────

  @override
  Future<List<CatalogFood>> search(String query, {int? limit}) async {
    final normalized = SearchAliases.expand(
      CatalogSchema.normalizeSearchText(query),
    );
    final tokens = normalized.split(' ').where((t) => t.isNotEmpty).toList();
    if (tokens.isEmpty) return const <CatalogFood>[];

    final wanted = limit ?? config.resultLimit;
    if (wanted <= 0) return const <CatalogFood>[];

    final ResultSet rows;
    try {
      rows = _select(_searchSql, <Object?>[
        _matchExpression(tokens),
        config.candidateLimit(wanted),
      ]);
    } on SqliteException {
      // A query FTS5 cannot parse is a bad query, not a broken catalogue.
      // Tokens are quoted below, so this should be unreachable; returning
      // nothing beats propagating a parse error into a search field.
      return const <CatalogFood>[];
    }

    final scored = <_ScoredRow>[];
    for (final row in rows) {
      scored.add(_ScoredRow(row, _score(row, normalized)));
    }
    scored.sort((a, b) => b.score.compareTo(a.score));

    final selected = _dedupe(scored, wanted);
    return _hydrate(selected.map((s) => s.row).toList());
  }

  static const String _searchSql = '''
SELECT f.key, f.id, f.source, f.source_ref, f.name, f.search_name, f.brand,
       f.category, f.barcode, f.base_unit, f.kcal_100, f.protein_100,
       f.carb_100, f.fat_100, f.processing_level, f.data_quality,
       f.archived, f.superseded_by, f.catalog_version,
       bm25(food_fts) AS bm25_score
FROM food_fts
JOIN food f ON f.key = food_fts.rowid
WHERE food_fts MATCH ?
  AND f.archived = 0
  AND f.superseded_by IS NULL
ORDER BY bm25_score
LIMIT ?''';

  /// Builds the FTS5 MATCH expression: every token required, the last one a
  /// prefix so results narrow as the user types.
  ///
  /// Tokens are quoted, which is what keeps FTS5 operators someone types into
  /// a search field ("AND", "NEAR", "*", '"') from being interpreted as query
  /// syntax.
  String _matchExpression(List<String> tokens) {
    final parts = <String>[];
    for (var i = 0; i < tokens.length; i++) {
      final quoted = '"${tokens[i].replaceAll('"', '""')}"';
      final isLast = i == tokens.length - 1;
      parts.add(isLast && config.prefixLastToken ? '$quoted*' : quoted);
    }
    return parts.join(' AND ');
  }

  /// bm25 is negative in SQLite, more negative being a better match, so it is
  /// negated before the priors and boosts are added.
  double _score(Row row, String normalizedQuery) {
    final bm25 = _toDouble(row['bm25_score']) ?? 0.0;
    final searchName = '${row['search_name']}';
    final quality = _toDouble(row['data_quality']) ?? 0.0;

    var score = -bm25 + (quality / 100.0) * config.sourcePriorWeight;
    if (searchName == normalizedQuery) {
      score += config.exactMatchBoost;
    } else if (searchName.startsWith(normalizedQuery)) {
      score += config.prefixMatchBoost;
    }
    return score;
  }

  /// Collapses branded near-duplicates, keeping the best-scoring one.
  ///
  /// Branded only, and a safety net only: import-time GTIN collapse does the
  /// real work. Generic foods are never collapsed — "Chicken, breast, raw" and
  /// "Chicken, breast, cooked" share their leading words and are different
  /// foods.
  List<_ScoredRow> _dedupe(List<_ScoredRow> scored, int limit) {
    final out = <_ScoredRow>[];
    final seen = <String>{};
    for (final candidate in scored) {
      if (out.length >= limit) break;
      if (config.dedupeEnabled &&
          '${candidate.row['source']}' == 'usda_branded') {
        final words = '${candidate.row['search_name']}'.split(' ');
        final head = words.take(config.dedupeNameWords).join(' ');
        final key = '${candidate.row['brand'] ?? ''}|$head';
        if (!seen.add(key)) continue;
      }
      out.add(candidate);
    }
    return out;
  }

  // ─── Lookup ─────────────────────────────────────────────────────────────

  @override
  Future<CatalogFood?> getById(String foodId) async {
    final row = _rowById(foodId);
    if (row == null) return null;
    final hydrated = await _hydrate(<Row>[row]);
    return hydrated.isEmpty ? null : hydrated.first;
  }

  @override
  Future<List<CatalogFood>> getByIds(Iterable<String> foodIds) async {
    final ids = foodIds.toSet().toList();
    if (ids.isEmpty) return const <CatalogFood>[];

    final rows = _select(
      '$_selectFood WHERE f.id IN (${_placeholders(ids.length)})',
      ids,
    );
    final byId = <String, CatalogFood>{
      for (final food in await _hydrate(rows.toList())) food.id: food,
    };

    // Requested order, missing ids simply absent — matching the interface.
    return <CatalogFood>[
      for (final id in foodIds)
        if (byId[id] != null) byId[id]!,
    ];
  }

  @override
  Future<CatalogFood?> getByBarcode(String gtin) async {
    final normalized = Gtin.normalize(gtin);
    if (normalized == null) return null;

    final rows = _select(
      '$_selectFood WHERE f.barcode = ? ORDER BY f.key',
      <Object?>[normalized],
    );
    if (rows.isEmpty) return null;

    // Import-time collapse should leave exactly one current record per GTIN.
    // If an older build did not, prefer the current one, and follow the
    // supersession chain rather than handing back a withdrawn record.
    for (final row in rows) {
      if (row['archived'] == 0 && row['superseded_by'] == null) {
        final hydrated = await _hydrate(<Row>[row]);
        return hydrated.isEmpty ? null : hydrated.first;
      }
    }
    return currentVersionOf('${rows.first['id']}');
  }

  @override
  Future<CatalogFood?> currentVersionOf(String foodId) async {
    var row = _rowById(foodId);
    if (row == null) return null;

    final seen = <String>{foodId};
    while (true) {
      final next = row!['superseded_by'];
      // Stop at the current record, at an empty pointer, or at a cycle in bad
      // data.
      if (next is! String || next.isEmpty || !seen.add(next)) break;

      final replacement = _rowById(next);
      // The chain points at a record this build does not carry. What we have
      // is still real data, so serve it rather than reporting the food gone.
      if (replacement == null) break;
      row = replacement;
    }

    final hydrated = await _hydrate(<Row>[row]);
    return hydrated.isEmpty ? null : hydrated.first;
  }

  Row? _rowById(String foodId) {
    final rows = _select('$_selectFood WHERE f.id = ? LIMIT 1', <Object?>[
      foodId,
    ]);
    return rows.isEmpty ? null : rows.first;
  }

  static const String _selectFood = '''
SELECT f.key, f.id, f.source, f.source_ref, f.name, f.search_name, f.brand,
       f.category, f.barcode, f.base_unit, f.kcal_100, f.protein_100,
       f.carb_100, f.fat_100, f.processing_level, f.data_quality,
       f.archived, f.superseded_by, f.catalog_version
FROM food f''';

  // ─── Hydration ──────────────────────────────────────────────────────────

  /// Turns food rows into domain objects, fetching servings and extended
  /// nutrients for the whole batch in one query each.
  Future<List<CatalogFood>> _hydrate(List<Row> rows) async {
    if (rows.isEmpty) return const <CatalogFood>[];

    final keys = <int>[for (final row in rows) row['key'] as int];
    final servings = _servingsFor(keys);
    final nutrients = _extendedNutrientsFor(keys);

    return <CatalogFood>[
      for (final row in rows)
        _toFood(
          row,
          servings[row['key']] ?? const <Serving>[],
          nutrients[row['key']] ?? NutrientAmounts.empty,
        ),
    ];
  }

  Map<int, List<Serving>> _servingsFor(List<int> foodKeys) {
    // `id` is used for ordering only and never escapes this method — it is not
    // stable across catalogue rebuilds.
    final rows = _select(
      'SELECT food_key, description, amount, grams, is_default, source '
      'FROM serving WHERE food_key IN (${_placeholders(foodKeys.length)}) '
      'ORDER BY food_key, is_default DESC, id',
      foodKeys,
    );

    final byKey = <int, List<Serving>>{};
    for (final row in rows) {
      final key = row['food_key'] as int;
      byKey
          .putIfAbsent(key, () => <Serving>[])
          .add(
            Serving(
              amount: _toDouble(row['amount']) ?? 1.0,
              description: '${row['description']}',
              grams: _toDouble(row['grams']),
              isDefault: row['is_default'] == 1,
              source: '${row['source']}',
            ),
          );
    }
    return byKey;
  }

  Map<int, NutrientAmounts> _extendedNutrientsFor(List<int> foodKeys) {
    final rows = _select(
      'SELECT fn.food_key, n.id AS nutrient_id, fn.amount '
      'FROM food_nutrient fn JOIN nutrient n ON n.key = fn.nutrient_key '
      'WHERE fn.food_key IN (${_placeholders(foodKeys.length)})',
      foodKeys,
    );

    final raw = <int, Map<String, double>>{};
    for (final row in rows) {
      final amount = _toDouble(row['amount']);
      if (amount == null) continue;
      raw
          .putIfAbsent(row['food_key'] as int, () => <String, double>{})
          .putIfAbsent('${row['nutrient_id']}', () => amount);
    }
    return <int, NutrientAmounts>{
      for (final entry in raw.entries)
        entry.key: NutrientAmounts.from(entry.value),
    };
  }

  CatalogFood _toFood(
    Row row,
    List<Serving> servings,
    NutrientAmounts extended,
  ) {
    return CatalogFood(
      id: '${row['id']}',
      source: '${row['source']}',
      sourceRef: '${row['source_ref']}',
      name: '${row['name']}',
      brand: _toStringOrNull(row['brand']),
      category: _toStringOrNull(row['category']),
      barcode: _toStringOrNull(row['barcode']),
      baseUnit: _toStringOrNull(row['base_unit']) ?? 'g',
      kcalPer100: _toDouble(row['kcal_100']),
      proteinPer100: _toDouble(row['protein_100']),
      carbPer100: _toDouble(row['carb_100']),
      fatPer100: _toDouble(row['fat_100']),
      extendedNutrients: extended,
      servings: servings,
      processingLevel: _toStringOrNull(row['processing_level']),
      supersededBy: _toStringOrNull(row['superseded_by']),
      archived: row['archived'] == 1,
      catalogVersion: _toStringOrNull(row['catalog_version']),
      dataQuality: (_toDouble(row['data_quality']) ?? 0).round(),
    );
  }

  // ─── Helpers ────────────────────────────────────────────────────────────

  static String _placeholders(int count) =>
      List<String>.filled(count, '?').join(', ');

  static double? _toDouble(Object? value) {
    if (value is num) {
      final result = value.toDouble();
      return result.isFinite ? result : null;
    }
    return null;
  }

  static String? _toStringOrNull(Object? value) {
    if (value is String && value.isNotEmpty) return value;
    return null;
  }
}

class _ScoredRow {
  final Row row;
  final double score;

  const _ScoredRow(this.row, this.score);
}
