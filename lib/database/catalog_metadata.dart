// lib/database/catalog_metadata.dart
//
// What a catalogue file says about itself, and whether this build can use it.
//
// Every catalogue carries its own identity in `catalog_meta`. That is what
// makes "is the installed catalogue current?" and "was this file built for a
// different app version?" answerable without opening the rest of the database.
//
// The compatibility rule is deliberately strict: the schema version must match
// exactly. The catalogue holds no user data and is replaced wholesale, so
// refusing an unfamiliar one costs a degraded search until the next update —
// whereas guessing at an unknown shape means querying columns that may not
// mean what the code thinks they mean.

import 'catalog_schema.dart';

/// The self-description of a catalogue file.
class CatalogMetadata {
  /// Shape of the DDL the file was built with. See [CatalogSchema.schemaVersion].
  final int schemaVersion;

  /// Identity of this particular build, e.g. '2026.08-1'. Used to decide
  /// whether an install is needed at all.
  final String catalogVersion;

  /// Which USDA FoodData Central release the contents came from.
  final String fdcRelease;

  /// When the file was built, or null when unparseable.
  final DateTime? builtAt;

  /// The FTS5 tokenizer the index was built with, when recorded.
  ///
  /// Optional because it is not in [CatalogSchema.requiredMetaKeys], but when
  /// present it must match: a catalogue indexed with a different tokenizer
  /// stems differently from the queries this build issues, which shows up as
  /// silently missing results rather than as an error.
  final String? ftsTokenizer;

  /// Number of foods, when recorded. Diagnostics only.
  final int? foodCount;

  const CatalogMetadata({
    required this.schemaVersion,
    required this.catalogVersion,
    required this.fdcRelease,
    this.builtAt,
    this.ftsTokenizer,
    this.foodCount,
  });

  /// Key used for [foodCount]. Optional, so it is not in the required set.
  static const String metaFoodCount = 'food_count';

  /// Builds metadata from raw `catalog_meta` rows.
  ///
  /// Returns null when a required key is missing or the schema version is not
  /// an integer — both mean the file is not a catalogue this code can reason
  /// about, and inventing defaults would hide that.
  static CatalogMetadata? fromMap(Map<String, String> rows) {
    for (final key in CatalogSchema.requiredMetaKeys) {
      final value = rows[key];
      if (value == null || value.isEmpty) return null;
    }

    final schemaVersion = int.tryParse(rows[CatalogSchema.metaSchemaVersion]!);
    if (schemaVersion == null) return null;

    return CatalogMetadata(
      schemaVersion: schemaVersion,
      catalogVersion: rows[CatalogSchema.metaCatalogVersion]!,
      fdcRelease: rows[CatalogSchema.metaFdcRelease]!,
      builtAt: DateTime.tryParse(rows[CatalogSchema.metaBuiltAt]!),
      ftsTokenizer: rows[CatalogSchema.metaFtsTokenizer],
      foodCount: int.tryParse(rows[metaFoodCount] ?? ''),
    );
  }

  /// Serialises back to `catalog_meta` rows. Used by fixtures and, from Phase
  /// 5, by the build pipeline.
  Map<String, String> toMap() => <String, String>{
        CatalogSchema.metaSchemaVersion: '$schemaVersion',
        CatalogSchema.metaCatalogVersion: catalogVersion,
        CatalogSchema.metaFdcRelease: fdcRelease,
        CatalogSchema.metaBuiltAt:
            (builtAt ?? DateTime.now().toUtc()).toIso8601String(),
        if (ftsTokenizer != null) CatalogSchema.metaFtsTokenizer: ftsTokenizer!,
        if (foodCount != null) metaFoodCount: '$foodCount',
      };

  /// Whether this build can query the file.
  CatalogCompatibility get compatibility {
    final problems = <String>[];

    if (schemaVersion != CatalogSchema.schemaVersion) {
      problems.add(
        'catalogue schema version $schemaVersion, this build expects '
        '${CatalogSchema.schemaVersion}',
      );
    }
    if (ftsTokenizer != null && ftsTokenizer != CatalogSchema.ftsTokenizer) {
      problems.add(
        'catalogue was indexed with tokenizer "$ftsTokenizer", this build '
        'queries with "${CatalogSchema.ftsTokenizer}"',
      );
    }
    if (catalogVersion.isEmpty) {
      problems.add('catalogue has no version identifier');
    }

    return CatalogCompatibility(List<String>.unmodifiable(problems));
  }

  @override
  String toString() => 'CatalogMetadata(v$catalogVersion, schema '
      '$schemaVersion, fdc $fdcRelease)';
}

/// Outcome of checking a catalogue against this build.
class CatalogCompatibility {
  /// Empty when compatible; otherwise why not, in user-reportable terms.
  final List<String> problems;

  const CatalogCompatibility(this.problems);

  /// A compatible catalogue.
  static const CatalogCompatibility ok =
      CatalogCompatibility(<String>[]);

  bool get isCompatible => problems.isEmpty;

  @override
  String toString() =>
      isCompatible ? 'compatible' : 'incompatible: ${problems.join('; ')}';
}
