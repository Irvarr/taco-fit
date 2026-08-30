// lib/food/food_source.dart
//
// Where a food record came from.
//
// Persisted as a stable string, never as an enum ordinal: reordering or
// inserting an enum value would silently reinterpret every stored record.
// Display labels live in the UI layer — this is data, not presentation.

/// Stable, persisted identifiers for food origins.
class FoodSource {
  const FoodSource._();

  /// USDA FoodData Central — Foundation Foods. Lab-analysed, highest quality.
  static const String usdaFoundation = 'usda_foundation';

  /// USDA FoodData Central — SR Legacy. Broad generic coverage, frozen 2018.
  static const String usdaSrLegacy = 'usda_sr_legacy';

  /// USDA FoodData Central — FNDDS survey foods. Prepared and mixed dishes.
  static const String usdaFndds = 'usda_fndds';

  /// USDA FoodData Central — Branded Foods. Manufacturer label data.
  static const String usdaBranded = 'usda_branded';

  /// A food the user created. Lives in Hive, not the shipped catalogue.
  static const String custom = 'custom';

  /// A food fetched from a future remote lookup and cached locally.
  static const String remoteCache = 'remote_cache';

  /// Every source this build understands.
  static const List<String> all = <String>[
    usdaFoundation,
    usdaSrLegacy,
    usdaFndds,
    usdaBranded,
    custom,
    remoteCache,
  ];

  /// Sources that come from the shipped, replaceable SQLite catalogue.
  static const List<String> catalogueSources = <String>[
    usdaFoundation,
    usdaSrLegacy,
    usdaFndds,
    usdaBranded,
  ];

  /// Whether [source] is one this build knows about.
  ///
  /// An unknown value is not an error — a catalogue built by a newer app
  /// version may carry a source this build has never heard of, and the right
  /// response is to keep displaying the food, not to discard it.
  static bool isKnown(String source) => all.contains(source);

  /// Whether records from [source] live in the replaceable SQLite catalogue.
  static bool isCatalogue(String source) => catalogueSources.contains(source);

  /// Search ranking prior. Lab-analysed generic foods outrank branded labels
  /// because they are what a query like "chicken breast" almost always means.
  ///
  /// These are starting values measured against a synthetic corpus; Phase 5
  /// re-tunes them against real data. See docs/food_architecture_review.md.
  static int rankingPriorFor(String source) {
    switch (source) {
      case usdaFoundation:
        return 100;
      case usdaSrLegacy:
        return 90;
      case usdaFndds:
        return 80;
      case custom:
        // The user made it deliberately, so it should be easy to find again.
        return 95;
      case usdaBranded:
        return 50;
      case remoteCache:
        return 40;
      default:
        return 10;
    }
  }
}
