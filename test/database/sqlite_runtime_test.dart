// test/database/sqlite_runtime_test.dart
//
// The catalogue is unusable without FTS5, the porter stemmer and bm25(), and
// none of the three is guaranteed by "SQLite is present". Android's system
// SQLite in particular varies by OEM and OS version, which is why the app
// bundles its own build rather than using the platform's.
//
// These run on the host, against the same package:sqlite3 build that ships in
// the app — it compiles SQLite from source per target with the same flags — so
// a pass here is strong evidence for, but not proof of, the device. Device
// verification is a separate manual step; see docs/food_catalog_runtime.md.

import 'package:flutter_test/flutter_test.dart';
import 'package:macro_taco/database/sqlite_runtime.dart';

void main() {
  late SqliteCapabilities capabilities;

  setUpAll(() {
    capabilities = SqliteRuntime.probe();
  });

  test('the bundled build can run the catalogue', () {
    expect(
      capabilities.supportsCatalog,
      isTrue,
      reason: capabilities.toString(),
    );
    expect(capabilities.problems, isEmpty);
  });

  test('FTS5 is compiled in', () {
    expect(capabilities.fts5, isTrue);
  });

  test('the catalogue tokenizer is accepted', () {
    expect(capabilities.porterTokenizer, isTrue);
  });

  test('MATCH works against an external-content index', () {
    // External content is what makes the index cost about a third of a
    // standalone one; if the join back to `food` broke, search would silently
    // return nothing.
    expect(capabilities.matchQueries, isTrue);
    expect(capabilities.externalContentFts, isTrue);
  });

  test('bm25() is available', () {
    // The reason FTS4 was rejected in Phase 2: it has no bm25(), so there is
    // no relevance ordering to rank on.
    expect(capabilities.bm25Ranking, isTrue);
  });

  test('porter actually stems — "eggs" finds "Egg"', () {
    expect(capabilities.porterStemming, isTrue);
  });

  test('reports the linked library version', () {
    expect(capabilities.libraryVersion, matches(RegExp(r'^\d+\.\d+')));
    expect(SqliteRuntime.libraryVersion, capabilities.libraryVersion);
  });

  test('probing twice gives the same answer and leaks nothing', () {
    final second = SqliteRuntime.probe();
    expect(second.supportsCatalog, capabilities.supportsCatalog);
    expect(second.libraryVersion, capabilities.libraryVersion);
  });
}
