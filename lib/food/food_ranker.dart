// lib/food/food_ranker.dart
//
// Decides what order search results come back in.
//
// FTS5 finds every food whose name contains the words. That is the easy half:
// "rice" matches 700 USDA records, and bm25 alone puts rice crackers and rice
// paper above rice. What people mean by a short query is nearly always the
// plain, everyday version of that food, so this scores names on how directly
// they ARE the thing asked for rather than merely mentioning it.
//
// The rules were tuned against the real catalogue. test/food/
// catalog_search_quality_test.dart holds the everyday queries they must get
// right; change a weight, run that, and see what moved.

import 'food_search_config.dart';

/// A search phrase broken into the forms the ranker compares.
class RankedQuery {
  /// Normalised words, in order.
  final List<String> tokens;

  /// The same words reduced to a singular-ish form.
  final List<String> stems;

  RankedQuery(this.tokens)
    : stems = tokens.map(FoodRanker.stem).toList(growable: false);
}

class FoodRanker {
  final FoodSearchConfig config;

  const FoodRanker(this.config);

  /// Words that make a food a different product from the one asked for.
  /// "White rice" should not lead with white rice *flour*. Ignored when the
  /// person typed the word themselves.
  static const Set<String> _derivativeWords = <String>{
    'baby',
    'babyfood',
    'bar',
    'beverage',
    'bit',
    'bowl',
    'breaded',
    'butter',
    'cake',
    'candied',
    'candy',
    'canned',
    'chip',
    'cider',
    'concentrate',
    'cooler',
    'cracker',
    'creamer',
    'dehydrated',
    'dessert',
    'dip',
    'dressing',
    'dried',
    'drink',
    'flavor',
    'flavored',
    'flour',
    'free',
    'fruit',
    'freeze',
    'fried',
    'frozen',
    'gravy',
    'imitation',
    'instant',
    'jelly',
    'juice',
    'leaf',
    'light',
    'meatless',
    'milk',
    'mix',
    'mixture',
    'no',
    'nonalcoholic',
    'noodle',
    'nugget',
    'oil',
    'paper',
    'patty',
    'pickled',
    'pie',
    'powder',
    'powdered',
    'pudding',
    'puffed',
    'roll',
    'salad',
    'sandwich',
    'sauce',
    'shell',
    'slider',
    'snack',
    'soup',
    'spread',
    'spritzer',
    'squash',
    'stick',
    'stuffed',
    'substitute',
    'syrup',
    'tartare',
    'teriyaki',
    'tender',
    'topping',
    'yolk',
    'yogurt',
  };

  /// Words that mark an ordinary, ready-to-eat form of a food.
  static const Set<String> _plainWords = <String>{
    'baked',
    'boiled',
    'brewed',
    'cooked',
    'fresh',
    'grilled',
    'roasted',
  };

  /// Words that mark the food as it is, with nothing done to it.
  static const Set<String> _basicWords = <String>{'plain', 'raw', 'regular'};

  /// USDA files many foods under a group first: "Fish, salmon, raw". The group
  /// is skipped when judging whether a name starts with what was asked for.
  static const Set<String> _groupWords = <String>{
    'beef',
    'beverage',
    'candy',
    'cereal',
    'cheese',
    'fish',
    'nut',
    'oil',
    'pork',
    'seed',
    'snack',
    'vegetable',
    'yogurt',
  };

  static const Set<String> _fillerWords = <String>{
    'a',
    'and',
    'as',
    'fat',
    'for',
    'from',
    'in',
    'made',
    'ns',
    'or',
    'the',
    'to',
    'with',
  };

  /// Scores one candidate. Higher is better; only the order means anything.
  ///
  /// [name] is as displayed, [searchName] normalised, [bm25] as SQLite reports
  /// it (more negative is better) and [quality] the source prior, 0 to 100.
  double score({
    required RankedQuery query,
    required String name,
    required String searchName,
    required double bm25,
    required double quality,
  }) {
    final words = searchName.split(' ');
    final stems = words.map(stem).toList(growable: false);
    final wanted = query.stems.toSet();

    var score = quality / 100 * config.sourcePriorWeight;
    // Kept small and capped: bm25 rewards short text and repeated words, which
    // the rules below judge better.
    score += (-bm25).clamp(0.0, 12.0) * config.bm25Weight;

    // Whole words beat prefixes: "egg" is an egg before it is an eggplant.
    var exact = 0;
    for (final s in wanted) {
      if (stems.contains(s)) exact++;
    }
    score += exact / wanted.length * config.wholeWordBoost;

    // The name opens with the query, in any order: "Rice, white, cooked" and
    // "White rice, cooked" are equally direct answers to "white rice".
    if (_opensWith(stems, wanted)) {
      score += config.leadingMatchBoost;
      if (stems.length == wanted.length) score += config.exactMatchBoost;
    } else if (_groupWords.contains(stems.first) &&
        _opensWith(stems.sublist(1), wanted)) {
      score += config.leadingMatchBoost * 0.8;
    } else if (wanted.contains(stems.first)) {
      score += config.leadingMatchBoost / 3;
    }

    var extras = 0;
    var derivatives = 0;
    var plain = false;
    var basic = false;
    for (final s in stems.toSet()) {
      if (wanted.contains(s) || _fillerWords.contains(s)) continue;
      extras++;
      if (_derivativeWords.contains(s)) derivatives++;
      if (_plainWords.contains(s)) plain = true;
      if (_basicWords.contains(s)) basic = true;
    }
    score -= extras.clamp(0, 10) * config.extraWordPenalty;
    score -= derivatives.clamp(0, 2) * config.derivativePenalty;
    if (basic && extras <= 2) {
      score += config.plainFoodBoost * 1.5;
    } else if (plain || basic) {
      score += config.plainFoodBoost;
    }

    if (_isRestaurantItem(name, query)) score -= config.restaurantPenalty;
    return score;
  }

  static bool _opensWith(List<String> stems, Set<String> wanted) {
    if (stems.length < wanted.length) return false;
    final head = stems.take(wanted.length).toSet();
    return head.length == wanted.length && head.containsAll(wanted);
  }

  /// SR Legacy writes chain names in capitals: "PIZZA HUT 14\" Cheese Pizza".
  /// Wanted when asked for by name, noise otherwise.
  static bool _isRestaurantItem(String name, RankedQuery query) {
    final capitals = RegExp(r'[A-Z]{4,}').allMatches(name).toList();
    if (capitals.isEmpty) return false;
    return !capitals.every(
      (m) => query.tokens.any((t) => m.group(0)!.toLowerCase().startsWith(t)),
    );
  }

  /// Folds simple English plurals so "eggs" and "Egg" compare equal.
  ///
  /// Only used to compare, never to search: FTS5 does its own stemming.
  static String stem(String word) {
    if (word == 'leaves') return 'leaf';
    if (word.length > 4 && word.endsWith('ies')) {
      return '${word.substring(0, word.length - 3)}y';
    }
    if (word.length > 4 &&
        RegExp(r'(ches|shes|xes|sses|toes)$').hasMatch(word)) {
      return word.substring(0, word.length - 2);
    }
    if (word.length > 3 && word.endsWith('s') && !word.endsWith('ss')) {
      return word.substring(0, word.length - 1);
    }
    return word;
  }
}
