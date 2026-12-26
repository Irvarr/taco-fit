// lib/widgets/meal_category_ui.dart

import 'package:material_ui/material_ui.dart';

import '../models/meal_entry.dart';

IconData mealIcon(String category) => switch (category) {
  MealCategory.breakfast => Icons.wb_twilight_rounded,
  MealCategory.lunch => Icons.wb_sunny_outlined,
  MealCategory.dinner => Icons.nightlight_outlined,
  _ => Icons.cookie_outlined,
};

/// Chooses which meal something belongs to.
class MealPicker extends StatelessWidget {
  final String value;
  final ValueChanged<String> onChanged;

  const MealPicker({super.key, required this.value, required this.onChanged});

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 8,
    children: [
      for (final category in MealCategory.all)
        ChoiceChip(
          label: Text(MealCategory.labelFor(category)),
          selected: category == value,
          // The fill already shows it, and four chips then fit on one line.
          showCheckmark: false,
          onSelected: (_) => onChanged(category),
        ),
    ],
  );
}
