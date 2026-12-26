// lib/widgets/macro_bar.dart

import 'package:material_ui/material_ui.dart';

import '../utils/formatting.dart';

/// A thin progress bar in a macro or brand colour.
class ProgressBar extends StatelessWidget {
  final double progress;
  final Color color;

  const ProgressBar({super.key, required this.progress, required this.color});

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(4),
    child: LinearProgressIndicator(
      value: progress.clamp(0.0, 1.0),
      minHeight: 8,
      color: color,
      backgroundColor: Theme.of(context).colorScheme.surfaceContainerHighest,
    ),
  );
}

/// "Protein 73 / 150 g" over a bar.
class MacroBar extends StatelessWidget {
  final String label;
  final double amount;
  final double target;
  final Color color;

  const MacroBar({
    super.key,
    required this.label,
    required this.amount,
    required this.target,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Semantics(
      label: '$label: ${formatWhole(amount)} of ${formatWhole(target)} grams',
      excludeSemantics: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: theme.textTheme.labelLarge),
          const SizedBox(height: 2),
          Text.rich(
            TextSpan(
              text: formatWhole(amount),
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
              children: [
                TextSpan(
                  text: ' / ${formatWhole(target)} g',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 6),
          ProgressBar(progress: target > 0 ? amount / target : 0, color: color),
        ],
      ),
    );
  }
}
