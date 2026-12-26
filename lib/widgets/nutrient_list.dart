// lib/widgets/nutrient_list.dart
//
// Fibre, sodium, vitamins and the rest. A nutrient nobody reported is listed
// as not reported; it is never shown as 0.

import 'package:material_ui/material_ui.dart';

import '../food/nutrient_amounts.dart';
import '../food/nutrient_registry.dart';
import '../utils/formatting.dart';

class NutrientList extends StatelessWidget {
  final Iterable<NutrientAmounts> items;

  /// Used for a day: says when a total leaves some foods out.
  final bool explainGaps;

  const NutrientList({
    super.key,
    required this.items,
    this.explainGaps = false,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final totals = NutrientAggregator.totalAll(items);
    final definitions = NutrientRegistry.extended.toList()
      ..sort((a, b) => a.displayOrder.compareTo(b.displayOrder));

    return Column(
      children: [
        for (final n in definitions)
          MergeSemantics(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(n.displayName, style: theme.textTheme.bodyLarge),
                        if (explainGaps && totals[n.id]!.isPartial)
                          Text(
                            'From ${totals[n.id]!.foodsWithData} of '
                            '${totals[n.id]!.totalFoods} foods',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: muted,
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  if (totals[n.id]!.hasData)
                    Text(
                      '${formatAmount(totals[n.id]!.amount)} ${n.unitSymbol}',
                      style: theme.textTheme.titleMedium,
                    )
                  else
                    Flexible(
                      child: Text(
                        'Not reported',
                        textAlign: TextAlign.end,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: muted,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}
