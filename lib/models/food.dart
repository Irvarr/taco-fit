// lib/models/food.dart
//
// Food is a read-only reference model loaded from assets/foods.json at startup.
// It is never written to Hive — the local JSON IS the database for Phase 1.
// Future phases can swap FoodDataLoader to hit an API without touching this model.

class Food {
  final String id;
  final String name;
  final double caloriesPer100g;
  final double proteinPer100g;
  final double carbsPer100g;
  final double fatsPer100g;
  final String processingLevel; // unprocessed | minimally_processed | processed | ultra_processed

  const Food({
    required this.id,
    required this.name,
    required this.caloriesPer100g,
    required this.proteinPer100g,
    required this.carbsPer100g,
    required this.fatsPer100g,
    required this.processingLevel,
  });

  factory Food.fromJson(Map<String, dynamic> json) {
    return Food(
      id: json['id'] as String,
      name: json['name'] as String,
      caloriesPer100g: (json['caloriesPer100g'] as num).toDouble(),
      proteinPer100g: (json['proteinPer100g'] as num).toDouble(),
      carbsPer100g: (json['carbsPer100g'] as num).toDouble(),
      fatsPer100g: (json['fatsPer100g'] as num).toDouble(),
      processingLevel: json['processingLevel'] as String,
    );
  }

  // Compute scaled macros for a given gram weight.
  // Called when a user logs a meal to build a MealEntry.
  double caloriesForGrams(double grams) => (caloriesPer100g / 100) * grams;
  double proteinForGrams(double grams) => (proteinPer100g / 100) * grams;
  double carbsForGrams(double grams) => (carbsPer100g / 100) * grams;
  double fatsForGrams(double grams) => (fatsPer100g / 100) * grams;

  @override
  String toString() => 'Food($id, $name)';
}
