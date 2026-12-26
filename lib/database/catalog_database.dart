// lib/database/catalog_database.dart
//
// Opening and vetting a catalogue file.
//
// READ-ONLY, ALWAYS. The handle is opened with OpenMode.readOnly so a bug in a
// future phase cannot write to the catalogue: it is a build artefact replaced
// wholesale on update, and anything written into it would be silently lost.
// Everything the user owns lives in Hive. See docs/persistence_policy.md.
//
// Validation runs before the file is trusted, and is the same code whether the
// file is one being installed or one already installed. It answers a narrow
// question — "can this build query this file and get correct answers?" — and
// deliberately catches the failure that automated checks usually miss: an FTS
// index that exists but was never populated. That one produces no error, just
// a search that finds nothing.

import 'package:sqlite3/sqlite3.dart';

import 'catalog_metadata.dart';
import 'catalog_schema.dart';

/// Why a catalogue file cannot be used.
class CatalogUnusableException implements Exception {
  final String path;
  final List<String> problems;

  const CatalogUnusableException(this.path, this.problems);

  @override
  String toString() =>
      'CatalogUnusableException($path): ${problems.join('; ')}';
}

/// Outcome of vetting a catalogue file.
class CatalogValidation {
  /// Empty when the file is usable.
  final List<String> problems;

  /// The file's self-description, when it was readable.
  final CatalogMetadata? metadata;

  const CatalogValidation(this.problems, this.metadata);

  bool get isValid => problems.isEmpty;

  @override
  String toString() =>
      isValid ? 'valid ($metadata)' : 'invalid: ${problems.join('; ')}';
}

/// An open, read-only catalogue.
class CatalogDatabase {
  final Database database;
  final CatalogMetadata metadata;
  final String path;

  CatalogDatabase._(this.database, this.metadata, this.path);

  /// Opens and validates [path].
  ///
  /// Throws [CatalogUnusableException] when the file is missing, unreadable or
  /// incompatible. The caller's response is to run degraded, never to delete
  /// anything.
  static CatalogDatabase open(String path) {
    Database db;
    try {
      db = sqlite3.open(path, mode: OpenMode.readOnly);
    } catch (error) {
      throw CatalogUnusableException(path, <String>['cannot open: $error']);
    }

    final validation = validateOpen(db);
    if (!validation.isValid || validation.metadata == null) {
      db.close();
      throw CatalogUnusableException(path, validation.problems);
    }
    return CatalogDatabase._(db, validation.metadata!, path);
  }

  /// Opens [path] read-only purely to vet it, closing it again afterwards.
  ///
  /// Never throws: an unopenable file is a validation failure like any other,
  /// because this runs on the install path where the response is the same.
  static CatalogValidation validateFile(String path) {
    Database? db;
    try {
      db = sqlite3.open(path, mode: OpenMode.readOnly);
      return validateOpen(db);
    } catch (error) {
      return CatalogValidation(<String>['cannot open: $error'], null);
    } finally {
      db?.close();
    }
  }

  /// Vets an already-open catalogue.
  static CatalogValidation validateOpen(Database db) {
    final problems = <String>[];
    CatalogMetadata? metadata;

    try {
      final present = db
          .select(
            "SELECT name FROM sqlite_master WHERE type IN "
            "('table','view')",
          )
          .map((row) => '${row['name']}')
          .toSet();
      final missing = CatalogSchema.tables
          .where((t) => !present.contains(t))
          .toList();
      if (missing.isNotEmpty) {
        problems.add('missing tables: ${missing.join(', ')}');
        // Nothing below can be trusted without them.
        return CatalogValidation(List<String>.unmodifiable(problems), null);
      }

      metadata = CatalogMetadata.fromMap(readMeta(db));
      if (metadata == null) {
        problems.add(
          'catalog_meta is missing required keys '
          '(${CatalogSchema.requiredMetaKeys.join(', ')})',
        );
        return CatalogValidation(List<String>.unmodifiable(problems), null);
      }
      problems.addAll(metadata.compatibility.problems);

      problems.addAll(_checkSearchIndex(db));
    } catch (error) {
      problems.add('$error');
    }

    return CatalogValidation(List<String>.unmodifiable(problems), metadata);
  }

  /// Reads `catalog_meta` into a plain map.
  static Map<String, String> readMeta(Database db) {
    final rows = db.select('SELECT key, value FROM ${CatalogSchema.tableMeta}');
    return <String, String>{
      for (final row in rows) '${row['key']}': '${row['value']}',
    };
  }

  /// Confirms the FTS index exists, is populated, and agrees with `food`.
  ///
  /// A catalogue whose index was never populated opens cleanly, answers every
  /// structural check, and returns nothing for every search. Taking a real row
  /// and searching for its own first word is the cheapest way to catch that.
  static List<String> _checkSearchIndex(Database db) {
    final sample = db.select(
      'SELECT key, search_name FROM food '
      "WHERE search_name <> '' AND archived = 0 LIMIT 1",
    );
    if (sample.isEmpty) return <String>['catalogue contains no foods'];

    final key = sample.first['key'];
    final firstToken = '${sample.first['search_name']}'.split(' ').first;
    if (firstToken.isEmpty) return const <String>[];

    try {
      final hits = db.select(
        'SELECT food_fts.rowid AS rowid FROM food_fts '
        'WHERE food_fts MATCH ? AND food_fts.rowid = ?',
        ['"$firstToken"', key],
      );
      if (hits.isEmpty) {
        return <String>[
          'the search index does not contain food $key '
              '("$firstToken") — it was probably never populated',
        ];
      }
      // bm25() is what ranking depends on; prove it resolves here, not on the
      // user's first search.
      db.select(
        'SELECT bm25(food_fts) AS score FROM food_fts WHERE food_fts MATCH ? '
        'LIMIT 1',
        ['"$firstToken"'],
      );
    } catch (error) {
      return <String>['search index unusable: $error'];
    }
    return const <String>[];
  }

  void close() => database.close();
}
