// lib/database/catalog_schema.dart
//
// The read-only food catalogue's SQLite schema.
//
// This is the contract, not the runtime: Phase 4B opens a database with it and
// Phase 5's build pipeline writes one. Keeping the DDL here means the app, the
// importer and the tests all agree by construction.
//
// THE CATALOGUE IS DISPOSABLE. It holds no user data, is replaced wholesale on
// app update, and is never written to at runtime. Everything the user owns —
// the diary, goals, and the food reference snapshots that make references
// survive replacement — lives in Hive. See docs/persistence_policy.md.
//
// KEYS: two of them, on purpose.
//   * `food.id`   the stable public identity (`usda:sr_legacy:171077`), what
//                 references point at, deterministic across rebuilds.
//   * `food.key`  an INTEGER surrogate used only inside this database.
//
// The surrogate exists because measurement showed TEXT foreign keys cost 59%
// of the nutrient table and 31% of the whole catalogue: storing
// 'usda:branded:1234567' plus a nutrient name on millions of rows is the
// single largest avoidable cost. It never leaves the repository layer and
// never needs to be stable across builds, because the catalogue is rebuilt
// whole. See docs/food_architecture_review.md §12.

/// DDL and version metadata for the food catalogue database.
class CatalogSchema {
  const CatalogSchema._();

  /// Shape of the tables below. Bump when the DDL changes.
  ///
  /// Entirely separate from the Hive user-data schema version in
  /// [SchemaMigrations] — they evolve independently and must never be
  /// conflated.
  static const int schemaVersion = 1;

  // ─── Table and key names ────────────────────────────────────────────────
  // Exposed so repositories and tests reference the schema instead of
  // repeating string literals.

  static const String tableMeta = 'catalog_meta';
  static const String tableNutrient = 'nutrient';
  static const String tableFood = 'food';
  static const String tableServing = 'serving';
  static const String tableFoodNutrient = 'food_nutrient';
  static const String tableFoodFts = 'food_fts';

  static const List<String> tables = <String>[
    tableMeta,
    tableNutrient,
    tableFood,
    tableServing,
    tableFoodNutrient,
    tableFoodFts,
  ];

  /// Keys in [tableMeta].
  static const String metaSchemaVersion = 'catalog_schema_version';
  static const String metaCatalogVersion = 'catalog_version';
  static const String metaFdcRelease = 'fdc_release';
  static const String metaBuiltAt = 'built_at';
  static const String metaFtsTokenizer = 'fts_tokenizer';

  static const List<String> requiredMetaKeys = <String>[
    metaSchemaVersion,
    metaCatalogVersion,
    metaFdcRelease,
    metaBuiltAt,
  ];

  /// FTS5 tokenizer. Porter stems English plurals, so "eggs" finds "Egg,
  /// whole, raw" — measured in Phase 2 as the difference between rank 5 and no
  /// match at all. Index and query stem symmetrically, so brand names being
  /// stemmed ("fairlife" -> "fairlif") is invisible.
  static const String ftsTokenizer = 'porter unicode61 remove_diacritics 2';

  // ─── Column names ───────────────────────────────────────────────────────

  static const List<String> foodColumns = <String>[
    'key', // INTEGER surrogate, catalogue-internal only
    'id', // stable public identity
    'source',
    'source_ref',
    'name',
    'search_name',
    'brand',
    'category',
    'barcode',
    'base_unit',
    'kcal_100',
    'protein_100',
    'carb_100',
    'fat_100',
    'processing_level',
    'data_quality',
    'archived',
    'superseded_by',
    'catalog_version',
  ];

  static const List<String> servingColumns = <String>[
    'id',
    'food_key',
    'description',
    'amount',
    'grams',
    'is_default',
    'source',
  ];

  static const List<String> foodNutrientColumns = <String>[
    'food_key',
    'nutrient_key',
    'amount',
  ];

  static const List<String> nutrientColumns = <String>[
    'key',
    'id',
    'display_name',
    'unit',
    'category',
    'display_order',
    'default_shown',
    'fdc_nutrient_ids',
  ];

  // ─── DDL ────────────────────────────────────────────────────────────────

  static const String createMeta = '''
CREATE TABLE catalog_meta (
  key   TEXT PRIMARY KEY,
  value TEXT NOT NULL
)''';

  /// Nutrient definitions, mirroring lib/food/nutrient_registry.dart.
  ///
  /// Written into the database so a catalogue is self-describing: a build made
  /// by a newer app version can be inspected without that version's code.
  static const String createNutrient = '''
CREATE TABLE nutrient (
  key              INTEGER PRIMARY KEY,
  id               TEXT NOT NULL UNIQUE,
  display_name     TEXT NOT NULL,
  unit             TEXT NOT NULL,
  category         TEXT NOT NULL,
  display_order    INTEGER NOT NULL,
  default_shown    INTEGER NOT NULL,
  fdc_nutrient_ids TEXT
)''';

  /// Foods, with the four core nutrients as columns.
  ///
  /// Core nutrients are columns because search results and the diary read them
  /// constantly and must not pay for a join. Fiber is deliberately not among
  /// them: it is frequently absent from branded label data and is not shown per
  /// search row, so it lives in food_nutrient with the rest.
  static const String createFood = '''
CREATE TABLE food (
  key              INTEGER PRIMARY KEY,
  id               TEXT NOT NULL UNIQUE,
  source           TEXT NOT NULL,
  source_ref       TEXT NOT NULL,
  name             TEXT NOT NULL,
  search_name      TEXT NOT NULL,
  brand            TEXT,
  category         TEXT,
  barcode          TEXT,
  base_unit        TEXT NOT NULL DEFAULT 'g',
  kcal_100         REAL,
  protein_100      REAL,
  carb_100         REAL,
  fat_100          REAL,
  processing_level TEXT,
  data_quality     INTEGER NOT NULL DEFAULT 0,
  archived         INTEGER NOT NULL DEFAULT 0,
  superseded_by    TEXT,
  catalog_version  TEXT NOT NULL
)''';

  /// Servings.
  ///
  /// `grams` is nullable and that is the point: "1 container" with no known
  /// weight is a real serving, and inventing a conversion produces confident
  /// wrong calories.
  ///
  /// WARNING: `serving.id` is assigned by insertion order and is NOT stable
  /// across catalogue rebuilds — withdrawing one food upstream shifts every id
  /// after it. It is a join key inside this database only. Durable user data
  /// stores servings by value; see lib/food/serving.dart.
  static const String createServing = '''
CREATE TABLE serving (
  -- WARNING: `id` is assigned by insertion order and is NOT stable across
  -- catalogue rebuilds. It is a join key inside this database only. Durable
  -- user data must reference servings by value (description, amount, grams).
  id          INTEGER PRIMARY KEY,
  food_key    INTEGER NOT NULL REFERENCES food(key),
  description TEXT NOT NULL,
  amount      REAL NOT NULL,
  grams       REAL,
  is_default  INTEGER NOT NULL DEFAULT 0,
  source      TEXT NOT NULL
)''';

  /// Extended nutrients, one row per known value.
  ///
  /// No row means the source never reported the nutrient. A row with amount
  /// 0.0 means it was measured as none. Those are different facts and the
  /// importer must never collapse them.
  ///
  /// WITHOUT ROWID because this is a pure composite-key lookup table; it drops
  /// a redundant rowid index from the largest table in the database.
  static const String createFoodNutrient = '''
CREATE TABLE food_nutrient (
  food_key     INTEGER NOT NULL REFERENCES food(key),
  nutrient_key INTEGER NOT NULL REFERENCES nutrient(key),
  amount       REAL NOT NULL,
  PRIMARY KEY (food_key, nutrient_key)
) WITHOUT ROWID''';

  /// External-content FTS5 index over the pre-normalised search text.
  ///
  /// External content because it costs about a third of a standalone index for
  /// the same latency. Only `search_name` is indexed — nutrition values are
  /// not text and have no business in a text index.
  static const String createFoodFts =
      '''
CREATE VIRTUAL TABLE food_fts USING fts5(
  search_name,
  content='food',
  content_rowid='key',
  tokenize='$ftsTokenizer'
)''';

  static const List<String> createIndexes = <String>[
    'CREATE INDEX idx_serving_food ON serving(food_key)',
    // Partial: only branded foods carry a barcode, so a full index would be
    // mostly empty.
    'CREATE INDEX idx_food_barcode ON food(barcode) WHERE barcode IS NOT NULL',
    'CREATE INDEX idx_food_source_ref ON food(source, source_ref)',
    'CREATE INDEX idx_food_superseded ON food(superseded_by) '
        'WHERE superseded_by IS NOT NULL',
  ];

  /// Every statement needed to build an empty catalogue, in order.
  static const List<String> createStatements = <String>[
    createMeta,
    createNutrient,
    createFood,
    createServing,
    createFoodNutrient,
    createFoodFts,
    ...createIndexes,
  ];

  /// Populates the FTS index from the food table after a bulk load.
  static const String populateFts =
      'INSERT INTO food_fts(rowid, search_name) '
      'SELECT key, search_name FROM food';

  /// Normalises text for the `search_name` column.
  ///
  /// Applied at build time so the device never pays for it, and so index-side
  /// and query-side folding cannot drift apart — they call this one function.
  static String normalizeSearchText(String value) {
    final buffer = StringBuffer();
    for (final rune in value.toLowerCase().runes) {
      final char = String.fromCharCode(rune);
      buffer.write(
        _foldDiacritic(char) ?? (_isAlphanumeric(rune) ? char : ' '),
      );
    }
    return buffer
        .toString()
        .split(RegExp(r'\s+'))
        .where((s) => s.isNotEmpty)
        .join(' ');
  }

  static bool _isAlphanumeric(int rune) =>
      (rune >= 0x30 && rune <= 0x39) || (rune >= 0x61 && rune <= 0x7A);

  /// Latin-1 accent folding, matching FTS5's `remove_diacritics 2`.
  static String? _foldDiacritic(String char) {
    const map = <String, String>{
      'á': 'a',
      'à': 'a',
      'â': 'a',
      'ä': 'a',
      'ã': 'a',
      'å': 'a',
      'é': 'e',
      'è': 'e',
      'ê': 'e',
      'ë': 'e',
      'í': 'i',
      'ì': 'i',
      'î': 'i',
      'ï': 'i',
      'ó': 'o',
      'ò': 'o',
      'ô': 'o',
      'ö': 'o',
      'õ': 'o',
      'ú': 'u',
      'ù': 'u',
      'û': 'u',
      'ü': 'u',
      'ñ': 'n',
      'ç': 'c',
    };
    return map[char];
  }
}
