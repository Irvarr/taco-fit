// lib/food/portion.dart
//
// How much of a food: "2 large", "1.5 cup, chopped", "150 g".
//
// USDA describes a serving as an amount plus a description ("3 oz", "0.5
// cup"). People edit the number, so this splits the two: a unit that weighs a
// fixed number of grams, and how many of them. Grams stay the canonical
// quantity everything is calculated from.

import 'catalog_food.dart';

class PortionUnit {
  /// "g", "cup, chopped", "large".
  final String label;

  /// Weight of one unit.
  final double gramsEach;

  const PortionUnit(this.label, this.gramsEach);

  static const PortionUnit gram = PortionUnit('g', 1);
  static const PortionUnit ounce = PortionUnit('oz', 28.349523125);

  bool get isGram => label == gram.label;

  /// Units offered for [food]: its own servings first, then g and oz, which
  /// work for everything.
  static List<PortionUnit> forFood(CatalogFood food) {
    final out = <PortionUnit>[];
    for (final serving in food.convertibleServings) {
      if (serving.amount <= 0) continue;
      final unit = PortionUnit(
        serving.description,
        serving.grams! / serving.amount,
      );
      final duplicate = out.any((u) => u.label == unit.label);
      if (!duplicate && unit.label != 'g' && unit.label != 'oz') out.add(unit);
    }
    return <PortionUnit>[...out, gram, ounce];
  }

  @override
  bool operator ==(Object other) =>
      other is PortionUnit &&
      other.label == label &&
      other.gramsEach == gramsEach;

  @override
  int get hashCode => Object.hash(label, gramsEach);
}

class Portion {
  final double quantity;
  final PortionUnit unit;

  const Portion(this.quantity, this.unit);

  const Portion.grams(this.quantity) : unit = PortionUnit.gram;

  double get grams => quantity * unit.gramsEach;

  /// The amount to start from: the food's usual serving, or 100 g.
  static Portion defaultFor(CatalogFood food) {
    final serving = food.defaultServing;
    if (serving == null || !serving.isConvertible || serving.amount <= 0) {
      return const Portion.grams(100);
    }
    final unit = PortionUnit.forFood(food).firstWhere(
      (u) => u.label == serving.description,
      orElse: () => PortionUnit.gram,
    );
    return unit.isGram
        ? Portion.grams(serving.grams!)
        : Portion(serving.amount, unit);
  }

  /// "2 large", "150 g". Grams alone when that is how it was entered.
  static String describe({
    required double grams,
    double? quantity,
    String? unit,
  }) {
    if (quantity == null || unit == null || unit == PortionUnit.gram.label) {
      return grams > 0 ? '${formatNumber(grams)} g' : '';
    }
    return '${formatNumber(quantity)} $unit';
  }

  /// At most two decimals, with no trailing zeros.
  static String formatNumber(double value) {
    if (value == value.roundToDouble()) return value.toStringAsFixed(0);
    return value
        .toStringAsFixed(value < 10 ? 2 : 1)
        .replaceFirst(RegExp(r'\.?0+$'), '');
  }
}
