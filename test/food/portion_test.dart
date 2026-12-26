import 'package:flutter_test/flutter_test.dart';
import 'package:macro_taco/food/catalog_food.dart';
import 'package:macro_taco/food/portion.dart';
import 'package:macro_taco/food/serving.dart';

CatalogFood food(List<Serving> servings) => CatalogFood.fromSource(
  source: 'usda_foundation',
  sourceRef: '1',
  name: 'Food',
  kcalPer100: 100,
  servings: servings,
);

void main() {
  test('"0.5 cup (120 g)" becomes a 240 g cup, half of one by default', () {
    final f = food(const [
      Serving(amount: 0.5, description: 'cup', grams: 120),
    ]);
    final unit = PortionUnit.forFood(f).first;
    expect(unit.gramsEach, 240);
    expect(Portion.defaultFor(f).quantity, 0.5);
    expect(Portion.defaultFor(f).grams, 120);
  });

  test('grams and ounces are always offered, once', () {
    final f = food(const [Serving(amount: 3, description: 'oz', grams: 85)]);
    expect(PortionUnit.forFood(f).map((u) => u.label), ['g', 'oz']);
    expect(PortionUnit.forFood(food(const [])).length, 2);
  });

  test('a food without servings starts at 100 g', () {
    expect(Portion.defaultFor(food(const [])).grams, 100);
  });

  test('a serving of unknown weight is not offered', () {
    final f = food(const [Serving(amount: 1, description: 'container')]);
    expect(PortionUnit.forFood(f).map((u) => u.label), ['g', 'oz']);
    expect(Portion.defaultFor(f).unit.isGram, isTrue);
  });

  test('amounts read naturally', () {
    expect(Portion.describe(grams: 100, quantity: 2, unit: 'large'), '2 large');
    expect(
      Portion.describe(grams: 100, quantity: 1.5, unit: 'cup, chopped'),
      '1.5 cup, chopped',
    );
    expect(Portion.describe(grams: 150), '150 g');
    expect(Portion.describe(grams: 0), '');
    expect(Portion.formatNumber(10), '10');
    expect(Portion.formatNumber(100), '100');
    expect(Portion.formatNumber(0.333), '0.33');
    expect(Portion.formatNumber(12.04), '12');
  });
}
