// lib/food/food_search_config.dart
//
// Search parameters and query rewrites, in one place.
//
// The weights were tuned on the real USDA catalogue against the everyday
// queries in test/food/catalog_search_quality_test.dart. They are fields, not
// constants, so an experiment does not need to edit ranking code.

/// Weights and limits for catalogue search. See FoodRanker for what each does.
class FoodSearchConfig {
  /// Results per page. 25 fills a screen with room to scroll.
  final int resultLimit;

  /// How many matches are ranked before the page is cut.
  ///
  /// This is a ceiling, not a multiple of the page size. An earlier version
  /// ranked only the top 100 by bm25, so a plain food that bm25 placed lower
  /// could never surface. The broadest real query matches under 1,500 foods.
  final int candidateLimit;

  final double sourcePriorWeight;
  final double bm25Weight;
  final double wholeWordBoost;
  final double leadingMatchBoost;
  final double exactMatchBoost;
  final double plainFoodBoost;
  final double extraWordPenalty;
  final double derivativePenalty;
  final double restaurantPenalty;

  /// Collapse branded near-duplicates in results.
  final bool dedupeEnabled;

  /// Leading name words that, with the brand, identify a duplicate.
  final int dedupeNameWords;

  /// Treat the final query word as a prefix so results narrow while typing.
  final bool prefixLastToken;

  const FoodSearchConfig({
    this.resultLimit = 25,
    this.candidateLimit = 2000,
    this.sourcePriorWeight = 1.0,
    this.bm25Weight = 0.1,
    this.wholeWordBoost = 4.0,
    this.leadingMatchBoost = 3.0,
    this.exactMatchBoost = 2.0,
    this.plainFoodBoost = 1.0,
    this.extraWordPenalty = 0.3,
    this.derivativePenalty = 1.5,
    this.restaurantPenalty = 3.0,
    this.dedupeEnabled = true,
    this.dedupeNameWords = 3,
    this.prefixLastToken = true,
  });
}

/// Other ways to say the same food.
///
/// A small curated map, not a speller. Each phrase is searched as well as, not
/// instead of, what was typed: USDA itself writes both "ribeye" and "rib eye".
///
/// Lives in code rather than the database so a bad entry is fixed in a normal
/// release instead of requiring a catalogue rebuild.
class SearchAliases {
  const SearchAliases._();

  static const Map<String, String> aliases = <String, String>{
    'ribeye': 'rib eye',
    'porkchop': 'pork chop',
    'eggwhite': 'egg white',
    'eggwhites': 'egg white',
    'peanutbutter': 'peanut butter',
    'icecream': 'ice cream',
    'sourcream': 'sour cream',
    'oliveoil': 'olive oil',
    'wholewheat': 'whole wheat',
    'yoghurt': 'yogurt',
    'oj': 'orange juice',
    'fries': 'french fries',
    'black coffee': 'coffee brewed',
    'soda': 'soft drink',
    'coke': 'soft drink cola',
    'pop': 'soft drink',
    'mince': 'ground beef',
    'courgette': 'zucchini',
    'aubergine': 'eggplant',
    'garbanzo': 'chickpeas',
    'mac and cheese': 'macaroni cheese',
    'pbj': 'peanut butter jelly sandwich',
    'protein powder': 'whey protein powder',
    'steak': 'beef steak',
    'prawns': 'shrimp',
    'pizza': 'pizza cheese',
    'spaghetti': 'pasta cooked',
    'chocolate': 'chocolate candy',
  };

  /// Every phrasing to search for, the typed one first.
  ///
  /// Matches whole words anywhere in the query, so "ribeye steak" is covered
  /// by the "ribeye" entry.
  static List<String> variants(String normalizedQuery) {
    final out = <String>{normalizedQuery};
    aliases.forEach((from, to) {
      final pattern = RegExp('(^| )${RegExp.escape(from)}(?= |\$)');
      if (!pattern.hasMatch(normalizedQuery)) return;
      // "beef steak" must not become "beef beef steak".
      if ((' $normalizedQuery ').contains(' $to ')) return;
      out.add(normalizedQuery.replaceFirstMapped(pattern, (m) => '${m[1]}$to'));
    });
    return out.toList(growable: false);
  }
}
