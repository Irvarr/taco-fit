// test/food/catalog_search_quality_test.dart
//
// What people type, and what they should see first, on the catalogue the app
// actually ships. This is the test to run after rebuilding the catalogue or
// changing a ranking weight.
//
// It checks the first result, because the + button on that row is how most
// food gets logged.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:macro_taco/database/catalog_database.dart';
import 'package:macro_taco/food/portion.dart';
import 'package:macro_taco/food/sqlite_food_repository.dart';

const String _path = 'assets/catalog/food_catalog.db';

/// Query to the start of an acceptable first result.
const Map<String, String> _first = <String, String>{
  'chicken breast': 'Chicken, breast, boneless, skinless',
  'banana': 'Banana, raw',
  'egg': 'Egg, whole',
  'eggs': 'Egg, whole',
  'scrambled eggs': 'Egg, whole, cooked, scrambled',
  'white rice': 'Rice, white, cooked',
  'brown rice': 'Rice, brown, cooked',
  'rice': 'Rice, cooked',
  'oatmeal': 'Oatmeal',
  'milk': 'Milk',
  'whole milk': 'Milk, whole',
  'coffee': 'Coffee',
  'black coffee': 'Coffee, brewed',
  'apple': 'Apple, raw',
  'avocado': 'Avocado, raw',
  'salmon': 'Fish, salmon, raw',
  'ground beef': 'Beef, ground',
  'broccoli': 'Broccoli, raw',
  'bread': 'Bread',
  'whole wheat bread': 'Bread, whole wheat',
  'greek yogurt': 'Yogurt, Greek',
  'cheddar cheese': 'Cheese, cheddar',
  'peanut butter': 'Peanut butter',
  'taco': 'Taco',
  'tacos': 'Taco',
  'burrito': 'Burrito',
  'pizza': 'Pizza, cheese',
  'cheeseburger': 'Cheeseburger',
  'french fries': 'Potato, french fries',
  'potato': 'Potato',
  'sweet potato': 'Sweet potato',
  'pasta': 'Pasta, cooked',
  'spaghetti': 'Pasta, cooked',
  'orange juice': 'Orange juice, 100%',
  'water': 'Water',
  'beer': 'Beer',
  'tofu': 'Tofu',
  'almonds': 'Almonds',
  'olive oil': 'Olive oil',
  'butter': 'Butter',
  'steak': 'Beef, steak',
  'ribeye': 'Beef, ribeye',
  'bacon': 'Bacon, cooked',
  'tuna': 'Fish, tuna',
  'hummus': 'Hummus',
  'black beans': 'Black beans',
  'cottage cheese': 'Cheese, cottage',
  'tortilla': 'Tortilla',
  'salsa': 'Salsa',
  'guacamole': 'Guacamole',
  'quinoa': 'Quinoa',
  'strawberries': 'Strawberries, raw',
  'ice cream': 'Ice cream',
  // Still typing.
  'chick': 'Chick',
  'brocc': 'Broccoli',
};

void main() {
  late CatalogDatabase database;
  late SqliteFoodRepository repository;

  setUpAll(() {
    database = CatalogDatabase.open(_path);
    repository = SqliteFoodRepository(database);
  });

  tearDownAll(() => database.close());

  test('the bundled catalogue is valid and matches its version file', () {
    final validation = CatalogDatabase.validateFile(_path);
    expect(validation.problems, isEmpty);
    expect(
      File('assets/catalog/catalog_version.txt').readAsStringSync().trim(),
      validation.metadata!.catalogVersion,
      reason: 'a stale version file would stop phones getting an update',
    );
    expect(validation.metadata!.foodCount, greaterThan(12000));
  });

  test('everyday searches lead with the everyday food', () async {
    final wrong = <String>[];
    for (final MapEntry(key: query, value: expected) in _first.entries) {
      final results = await repository.search(query);
      final first = results.isEmpty ? '(nothing)' : results.first.name;
      if (!first.toLowerCase().startsWith(expected.toLowerCase())) {
        wrong.add('$query → $first');
      }
    }
    expect(wrong, isEmpty);
  });

  test('the first screen of results never repeats a food', () async {
    for (final query in _first.keys) {
      final results = await repository.search(query);
      final rows = results
          .map((f) => '${f.name.toLowerCase()}|${f.kcalPer100?.round()}')
          .toList();
      expect(rows.toSet().length, rows.length, reason: query);
    }
  });

  test('a misspelt extra word still finds something', () async {
    expect(await repository.search('grilled chicken brest'), isNotEmpty);
  });

  test('every result can be logged with believable numbers', () async {
    for (final query in _first.keys) {
      for (final food in await repository.search(query)) {
        expect(food.kcalPer100, inInclusiveRange(0, 910), reason: food.name);
        for (final macro in [
          food.proteinPer100,
          food.carbPer100,
          food.fatPer100,
        ]) {
          expect(macro, inInclusiveRange(0, 101), reason: food.name);
        }
        final portion = Portion.defaultFor(food);
        expect(portion.grams, inExclusiveRange(0, 3000), reason: food.name);
      }
    }
  });

  test('foods that infants eat are not in an adult diary', () async {
    expect(await repository.search('babyfood'), isEmpty);
  });

  test('a food replaced by a newer analysis is hidden but still found by '
      'id', () async {
    final row = database.database
        .select('SELECT id, name FROM food WHERE superseded_by IS NOT NULL')
        .first;
    final food = await repository.getById('${row['id']}');
    expect(food!.supersededBy, startsWith('usda:foundation:'));
    final found = await repository.search('${row['name']}');
    expect(found.map((f) => f.id), isNot(contains(food.id)));
  });
}
