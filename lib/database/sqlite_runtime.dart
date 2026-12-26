// lib/database/sqlite_runtime.dart
//
// What the SQLite the app actually ships with can do.
//
// The catalogue's search depends on three things that are NOT guaranteed to be
// present in an arbitrary SQLite build:
//
//   * FTS5              — Android's system SQLite does not reliably include it,
//                         and it varies by OEM and OS version.
//   * the porter stemmer — "eggs" must find "Egg, whole, raw".
//   * bm25()             — relevance ranking. FTS4 has no equivalent, which is
//                          why FTS4 was rejected in Phase 2.
//
// package:sqlite3 3.x bundles its own SQLite, built with SQLITE_ENABLE_FTS5 for
// every target, so this is expected to pass everywhere. It is checked anyway,
// at runtime, because a silent capability regression would show up as "search
// returns nothing" rather than as an error — and because the same probe is what
// validates a catalogue file before it is installed.
//
// The probe builds the real production DDL from CatalogSchema. Testing a
// simplified table would prove nothing about the schema the app ships.

import 'package:sqlite3/sqlite3.dart';

import 'catalog_schema.dart';

/// The result of probing the bundled SQLite build.
class SqliteCapabilities {
  /// e.g. '3.53.4'.
  final String libraryVersion;

  /// FTS5 is compiled in.
  final bool fts5;

  /// An FTS5 table can be created with the catalogue's tokenizer.
  final bool porterTokenizer;

  /// `MATCH` returns the rows it should.
  final bool matchQueries;

  /// `bm25()` returns a finite relevance score.
  final bool bm25Ranking;

  /// An external-content FTS5 index joins back to its content table.
  final bool externalContentFts;

  /// Porter actually stems: a plural query finds the singular record.
  final bool porterStemming;

  /// Human-readable descriptions of whatever failed. Empty when all is well.
  final List<String> problems;

  const SqliteCapabilities({
    required this.libraryVersion,
    required this.fts5,
    required this.porterTokenizer,
    required this.matchQueries,
    required this.bm25Ranking,
    required this.externalContentFts,
    required this.porterStemming,
    required this.problems,
  });

  /// Whether the catalogue can run on this build.
  ///
  /// Stemming is excluded deliberately: without it search is worse, not
  /// broken, so it is reported rather than treated as disqualifying.
  bool get supportsCatalog =>
      fts5 &&
      porterTokenizer &&
      matchQueries &&
      bm25Ranking &&
      externalContentFts;

  @override
  String toString() =>
      'SqliteCapabilities(sqlite $libraryVersion, '
      'catalogue ${supportsCatalog ? 'supported' : 'UNSUPPORTED'}'
      '${problems.isEmpty ? '' : ', problems: ${problems.join('; ')}'})';
}

/// Probes the bundled SQLite build.
class SqliteRuntime {
  const SqliteRuntime._();

  /// Version string of the linked SQLite library.
  static String get libraryVersion => sqlite3.version.libVersion;

  /// Runs every capability check against a throwaway in-memory database.
  ///
  /// Never throws: a build that cannot do something records a problem instead,
  /// because the caller's response is to degrade, not to crash.
  static SqliteCapabilities probe() {
    final problems = <String>[];
    var libraryVersion = 'unknown';
    var fts5 = false;
    var porterTokenizer = false;
    var matchQueries = false;
    var bm25Ranking = false;
    var externalContentFts = false;
    var porterStemming = false;

    Database? db;
    try {
      libraryVersion = sqlite3.version.libVersion;
      db = sqlite3.openInMemory();

      fts5 = _compileOptions(db).contains('ENABLE_FTS5');
      if (!fts5) problems.add('SQLite was built without FTS5');

      try {
        db.execute(
          'CREATE VIRTUAL TABLE probe_tokenizer USING '
          "fts5(x, tokenize='${CatalogSchema.ftsTokenizer}')",
        );
        db.execute('DROP TABLE probe_tokenizer');
        porterTokenizer = true;
      } catch (error) {
        problems.add(
          'tokenizer "${CatalogSchema.ftsTokenizer}" rejected: '
          '$error',
        );
      }

      // The real schema, the real index, the real query shape.
      for (final statement in CatalogSchema.createStatements) {
        db.execute(statement);
      }
      _insertProbeFoods(db);
      db.execute(CatalogSchema.populateFts);

      final matched = db.select(
        'SELECT f.id FROM food_fts JOIN food f ON f.key = food_fts.rowid '
        "WHERE food_fts MATCH 'chicken' ORDER BY f.key",
      );
      matchQueries = matched.length == 1 && matched.first['id'] == _chickenId;
      externalContentFts = matchQueries;
      if (!matchQueries) {
        problems.add(
          'external-content FTS5 MATCH returned '
          '${matched.length} rows, expected 1',
        );
      }

      final ranked = db.select(
        'SELECT bm25(food_fts) AS score FROM food_fts '
        "WHERE food_fts MATCH 'chicken'",
      );
      final score = ranked.isEmpty ? null : ranked.first['score'];
      bm25Ranking = score is double && score.isFinite;
      if (!bm25Ranking) problems.add('bm25() unavailable or non-numeric');

      final stemmed = db.select(
        'SELECT f.id FROM food_fts JOIN food f ON f.key = food_fts.rowid '
        "WHERE food_fts MATCH 'eggs'",
      );
      porterStemming = stemmed.length == 1 && stemmed.first['id'] == _eggId;
      if (!porterStemming) {
        problems.add('porter stemming inactive: "eggs" did not match "Egg"');
      }
    } catch (error) {
      problems.add('$error');
    } finally {
      db?.close();
    }

    return SqliteCapabilities(
      libraryVersion: libraryVersion,
      fts5: fts5,
      porterTokenizer: porterTokenizer,
      matchQueries: matchQueries,
      bm25Ranking: bm25Ranking,
      externalContentFts: externalContentFts,
      porterStemming: porterStemming,
      problems: List<String>.unmodifiable(problems),
    );
  }

  static const String _chickenId = 'usda:sr_legacy:171077';
  static const String _eggId = 'usda:sr_legacy:748967';

  static void _insertProbeFoods(Database db) {
    const insert =
        'INSERT INTO food '
        '(key, id, source, source_ref, name, search_name, base_unit, '
        'catalog_version) VALUES (?, ?, ?, ?, ?, ?, ?, ?)';
    db.execute(insert, [
      1,
      _chickenId,
      'usda_sr_legacy',
      '171077',
      'Chicken, breast, raw',
      CatalogSchema.normalizeSearchText('Chicken, breast, raw'),
      'g',
      'probe',
    ]);
    db.execute(insert, [
      2,
      _eggId,
      'usda_sr_legacy',
      '748967',
      'Egg, whole, raw, fresh',
      CatalogSchema.normalizeSearchText('Egg, whole, raw, fresh'),
      'g',
      'probe',
    ]);
  }

  static Set<String> _compileOptions(Database db) {
    try {
      return db
          .select('PRAGMA compile_options')
          .map((row) => '${row.values.first}')
          .toSet();
    } catch (_) {
      return const <String>{};
    }
  }
}
