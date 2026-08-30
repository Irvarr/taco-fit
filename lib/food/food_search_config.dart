// lib/food/food_search_config.dart
//
// Runtime search parameters, in one place because none of them are settled.
//
// Every default here was tuned against a synthetic FDC-shaped corpus, because
// the real bulk data could not be downloaded when the architecture was
// researched. Phase 3 required these stay configurable until real data exists;
// they are values, not constants, so Phase 5 can re-tune without touching
// query code. See docs/food_architecture_review.md §4.

/// Weights and limits for catalogue search.
class FoodSearchConfig {
  /// Results per page. 25 fills a screen with room to scroll; deeper paging is
  /// available but rarely useful.
  final int resultLimit;

  /// How hard the source prior pushes lab-analysed foods above branded labels.
  ///
  /// Added to bm25, whose spread across a result set was measured at roughly
  /// 1.4, so a weight of this order reorders results without swamping
  /// relevance. Sweeping it from 0 to 16 moved targets found from 12/19 to
  /// 14/19 — real but modest.
  final double sourcePriorWeight;

  /// Bonus when the whole normalised name equals the query.
  final double exactMatchBoost;

  /// Bonus when the name starts with the query.
  final double prefixMatchBoost;

  /// Collapse branded near-duplicates in results.
  ///
  /// A safety net only: import-time collapse does the real work. Measured
  /// removing up to 22 duplicates from a single 25-result page before
  /// import-time dedup existed.
  final bool dedupeEnabled;

  /// Leading name words that, with the brand, identify a duplicate.
  ///
  /// Lower is more aggressive and risks merging genuinely different products;
  /// higher lets more near-identical rows through.
  final int dedupeNameWords;

  /// Treat the final query token as a prefix so results narrow as the user
  /// types.
  final bool prefixLastToken;

  /// How many bm25-ranked rows to pull per requested result before re-ranking.
  ///
  /// The source prior and the boosts can reorder deeply — a generic food can
  /// enter the FTS ordering below the requested limit and still belong on the
  /// first page — and dedup removes rows after the fact. Fetching only
  /// [resultLimit] rows would make both invisible. 4x was enough in the Phase
  /// 2 sweeps and is bounded so a wide query cannot pull an unbounded set.
  final int candidateMultiplier;

  const FoodSearchConfig({
    this.resultLimit = 25,
    this.sourcePriorWeight = 4.0,
    this.exactMatchBoost = 6.0,
    this.prefixMatchBoost = 2.5,
    this.dedupeEnabled = true,
    this.dedupeNameWords = 3,
    this.prefixLastToken = true,
    this.candidateMultiplier = 4,
  });

  /// Rows to ask SQLite for when [limit] results are wanted.
  int candidateLimit(int limit) {
    final wanted = limit * (candidateMultiplier < 1 ? 1 : candidateMultiplier);
    return wanted > 500 ? 500 : wanted;
  }

  FoodSearchConfig copyWith({
    int? resultLimit,
    double? sourcePriorWeight,
    double? exactMatchBoost,
    double? prefixMatchBoost,
    bool? dedupeEnabled,
    int? dedupeNameWords,
    bool? prefixLastToken,
    int? candidateMultiplier,
  }) {
    return FoodSearchConfig(
      resultLimit: resultLimit ?? this.resultLimit,
      sourcePriorWeight: sourcePriorWeight ?? this.sourcePriorWeight,
      exactMatchBoost: exactMatchBoost ?? this.exactMatchBoost,
      prefixMatchBoost: prefixMatchBoost ?? this.prefixMatchBoost,
      dedupeEnabled: dedupeEnabled ?? this.dedupeEnabled,
      dedupeNameWords: dedupeNameWords ?? this.dedupeNameWords,
      prefixLastToken: prefixLastToken ?? this.prefixLastToken,
      candidateMultiplier: candidateMultiplier ?? this.candidateMultiplier,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'resultLimit': resultLimit,
        'sourcePriorWeight': sourcePriorWeight,
        'exactMatchBoost': exactMatchBoost,
        'prefixMatchBoost': prefixMatchBoost,
        'dedupeEnabled': dedupeEnabled,
        'dedupeNameWords': dedupeNameWords,
        'prefixLastToken': prefixLastToken,
        'candidateMultiplier': candidateMultiplier,
      };
}

/// Query rewrites for compound words the source spells as two tokens.
///
/// Deliberately a small curated map, not a speller and not general NLP.
/// "ribeye" never matches "Beef, rib eye steak, ..." without this — measured
/// as the difference between no match and rank 1.
///
/// Lives in code rather than the database so a bad entry is fixed in a normal
/// release instead of requiring a catalogue rebuild.
class SearchAliases {
  const SearchAliases._();

  static const Map<String, String> aliases = <String, String>{
    'ribeye': 'rib eye',
    'porkchop': 'pork chop',
    'cheeseburger': 'cheese burger',
    'eggwhite': 'egg white',
    'eggwhites': 'egg white',
    'peanutbutter': 'peanut butter',
    'icecream': 'ice cream',
    'sourcream': 'sour cream',
    'oliveoil': 'olive oil',
    'wholewheat': 'whole wheat',
  };

  /// Expands a normalised query if it matches an alias, else returns it
  /// unchanged.
  ///
  /// Matching ignores spacing, so both "ribeye" and "rib eye" resolve to the
  /// same expansion.
  static String expand(String normalizedQuery) {
    final collapsed = normalizedQuery.replaceAll(' ', '');
    return aliases[collapsed] ?? normalizedQuery;
  }

  /// Whether an expansion exists for this query.
  static bool hasAlias(String normalizedQuery) =>
      aliases.containsKey(normalizedQuery.replaceAll(' ', ''));
}
