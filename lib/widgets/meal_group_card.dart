// lib/widgets/meal_group_card.dart
//
// One meal on the diary: its entries, a way to add to it, and a way to copy it.

import 'package:material_ui/material_ui.dart';

import '../models/meal_entry.dart';
import '../services/day_aggregation.dart';
import '../utils/formatting.dart';
import 'meal_category_ui.dart';

enum _MealAction { copyPrevious, copyTo }

class MealGroupCard extends StatelessWidget {
  final MealGroupTotals group;

  /// How many entries the previous day has for this meal.
  final int previousCount;
  final VoidCallback onAdd;
  final VoidCallback onCopyPrevious;
  final VoidCallback onCopyTo;
  final ValueChanged<MealEntry> onOpen;

  /// Deletes the entry. The row disappears when the diary rebuilds, so a
  /// failed delete leaves it in place.
  final Future<void> Function(MealEntry) onDelete;

  const MealGroupCard({
    super.key,
    required this.group,
    required this.previousCount,
    required this.onAdd,
    required this.onCopyPrevious,
    required this.onCopyTo,
    required this.onOpen,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final hasMenu = previousCount > 0 || !group.isEmpty;
    return Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 4, 4),
            child: Row(
              children: [
                Icon(
                  mealIcon(group.category),
                  size: 20,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
                const SizedBox(width: 10),
                Expanded(
                  // Wraps the total under the name when text is enlarged.
                  child: Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 8,
                    children: [
                      Semantics(
                        header: true,
                        child: Text(
                          group.label,
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      if (!group.isEmpty)
                        Text(
                          '${formatWhole(group.calories)} kcal',
                          style: theme.textTheme.titleSmall,
                        ),
                    ],
                  ),
                ),
                IconButton(
                  onPressed: onAdd,
                  tooltip: 'Add to ${group.label.toLowerCase()}',
                  icon: Icon(
                    Icons.add_circle_outline_rounded,
                    color: theme.colorScheme.primary,
                  ),
                ),
                if (hasMenu)
                  PopupMenuButton<_MealAction>(
                    tooltip: 'Copy ${group.label.toLowerCase()}',
                    onSelected: (action) => switch (action) {
                      _MealAction.copyPrevious => onCopyPrevious(),
                      _MealAction.copyTo => onCopyTo(),
                    },
                    itemBuilder: (_) => [
                      if (previousCount > 0)
                        PopupMenuItem(
                          value: _MealAction.copyPrevious,
                          child: Text(
                            'Copy from the day before ($previousCount)',
                          ),
                        ),
                      if (!group.isEmpty)
                        const PopupMenuItem(
                          value: _MealAction.copyTo,
                          child: Text('Copy to another day…'),
                        ),
                    ],
                  )
                else
                  const SizedBox(width: 8),
              ],
            ),
          ),
          for (final entry in group.entries) ...[
            const Divider(),
            _EntryRow(
              key: ValueKey(entry.id),
              entry: entry,
              onOpen: () => onOpen(entry),
              onDelete: () => onDelete(entry),
            ),
          ],
        ],
      ),
    );
  }
}

class _EntryRow extends StatelessWidget {
  final MealEntry entry;
  final VoidCallback onOpen;
  final Future<void> Function() onDelete;

  const _EntryRow({
    super.key,
    required this.entry,
    required this.onOpen,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final amount = entry.amountLabel;
    return Dismissible(
      key: ValueKey('dismiss-${entry.id}'),
      direction: DismissDirection.endToStart,
      background: ColoredBox(
        color: theme.colorScheme.errorContainer,
        child: Align(
          alignment: AlignmentDirectional.centerEnd,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Icon(
              Icons.delete_outline_rounded,
              color: theme.colorScheme.onErrorContainer,
            ),
          ),
        ),
      ),
      confirmDismiss: (_) async {
        await onDelete();
        return false;
      },
      child: ListTile(
        onTap: onOpen,
        title: Text(
          entry.foodName,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
        subtitle: amount.isEmpty ? null : Text(amount),
        trailing: Text(
          formatWhole(entry.calories),
          style: theme.textTheme.titleMedium,
          semanticsLabel: '${formatWhole(entry.calories)} calories',
        ),
      ),
    );
  }
}
