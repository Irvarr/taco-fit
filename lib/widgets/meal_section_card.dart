// lib/widgets/meal_section_card.dart
//
// A card for one meal category (Breakfast / Lunch / Dinner / Snacks).
// Shows meal total + list of food entries. Used by Home and Nutrition screens.

import 'package:material_ui/material_ui.dart';

import '../models/meal_entry.dart';
import '../services/day_aggregation.dart';
import '../utils/food_rating.dart';

class MealSectionCard extends StatelessWidget {
  final MealGroupTotals group;
  final void Function(String id) onDelete;

  /// If provided, show an "Add Food" hint button. Called with this card's category.
  final void Function(String category)? onAddFood;

  const MealSectionCard({
    super.key,
    required this.group,
    required this.onDelete,
    this.onAddFood,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        children: [
          // ── Header ──
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
            child: Row(
              children: [
                Icon(
                  MealCategory.iconFor(group.category),
                  size: 18,
                  color: const Color(0xFF636366),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    group.label,
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.bold,
                      color: Color(0xFF1C1C1E),
                    ),
                  ),
                ),
                if (!group.isEmpty) ...[
                  Text(
                    '${group.calories.toStringAsFixed(0)} kcal',
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: Color(0xFF1C1C1E),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    'P${group.protein.toStringAsFixed(0)} '
                    'C${group.carbs.toStringAsFixed(0)} '
                    'F${group.fats.toStringAsFixed(0)}',
                    style: const TextStyle(
                      fontSize: 10,
                      color: Color(0xFF8A8A8E),
                    ),
                  ),
                ],
              ],
            ),
          ),

          // ── Divider only if there are entries ──
          if (!group.isEmpty)
            const Divider(
              height: 1,
              indent: 16,
              endIndent: 16,
              color: Color(0xFFF2F2F7),
            ),

          // ── Food entries ──
          ...group.entries.map(
            (entry) =>
                _FoodEntryRow(entry: entry, onDelete: () => onDelete(entry.id)),
          ),

          // ── Empty state ──
          if (group.isEmpty)
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 0, 16, 14),
              child: Text(
                'Nothing logged',
                style: TextStyle(fontSize: 12, color: Color(0xFFAEAEB2)),
              ),
            ),

          // ── Add food row ──
          if (onAddFood != null) ...[
            const Divider(
              height: 1,
              indent: 16,
              endIndent: 16,
              color: Color(0xFFF2F2F7),
            ),
            InkWell(
              onTap: onAddFood != null
                  ? () => onAddFood!(group.category)
                  : null,
              borderRadius: const BorderRadius.vertical(
                bottom: Radius.circular(18),
              ),
              child: const Padding(
                padding: EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                child: Row(
                  children: [
                    Icon(Icons.add_rounded, size: 16, color: Color(0xFFE8622A)),
                    SizedBox(width: 6),
                    Text(
                      'Add Food',
                      style: TextStyle(
                        fontSize: 13,
                        color: Color(0xFFE8622A),
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

// ─── Food entry row (inside a section card) ───────────────────────────────────

class _FoodEntryRow extends StatelessWidget {
  final MealEntry entry;
  final VoidCallback onDelete;

  const _FoodEntryRow({required this.entry, required this.onDelete});

  @override
  Widget build(BuildContext context) {
    final levelColor = FoodRating.colorFor(entry.processingLevel);
    final time = _fmt(entry.loggedAt);

    return Dismissible(
      key: ValueKey(entry.id),
      direction: DismissDirection.endToStart,
      onDismissed: (_) => onDelete(),
      background: Container(
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 20),
        color: const Color(0xFFEF5350),
        child: const Icon(Icons.delete_rounded, color: Colors.white, size: 18),
      ),
      child: Container(
        decoration: BoxDecoration(
          border: Border(left: BorderSide(color: levelColor, width: 3)),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      entry.foodName,
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: Color(0xFF1C1C1E),
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${entry.grams.toStringAsFixed(0)}g  ·  '
                      'P${entry.protein.toStringAsFixed(0)} '
                      'C${entry.carbs.toStringAsFixed(0)} '
                      'F${entry.fats.toStringAsFixed(0)}  ·  $time',
                      style: const TextStyle(
                        fontSize: 11,
                        color: Color(0xFF8A8A8E),
                      ),
                    ),
                  ],
                ),
              ),
              Text(
                entry.calories.toStringAsFixed(0),
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.bold,
                  color: Color(0xFF1C1C1E),
                ),
              ),
              const SizedBox(width: 2),
              const Text(
                'kcal',
                style: TextStyle(fontSize: 10, color: Color(0xFFAEAEB2)),
              ),
            ],
          ),
        ),
      ),
    );
  }

  static String _fmt(DateTime dt) {
    final h = dt.hour;
    final m = dt.minute.toString().padLeft(2, '0');
    final p = h >= 12 ? 'PM' : 'AM';
    final hr = h > 12 ? h - 12 : (h == 0 ? 12 : h);
    return '$hr:$m $p';
  }
}
