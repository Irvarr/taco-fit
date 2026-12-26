// lib/screens/goals_screen.dart
//
// Daily targets. Grams are what is stored; the share of calories beside each
// one follows from them. The macros do not have to add up to the calorie goal:
// the difference is shown, and saving is never blocked over it.

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../models/user_goals.dart';
import '../providers/goals_provider.dart';
import '../utils/formatting.dart';
import '../widgets/feedback.dart';
import '../widgets/number_field.dart';

class GoalsScreen extends StatefulWidget {
  final Widget settingsButton;

  const GoalsScreen({super.key, required this.settingsButton});

  @override
  State<GoalsScreen> createState() => _GoalsScreenState();
}

class _GoalsScreenState extends State<GoalsScreen> {
  static const Map<String, (int, int, int)> _splits = {
    'Balanced': (30, 40, 30),
    'Higher protein': (40, 30, 30),
    'Higher carb': (20, 55, 25),
    'Lower carb': (30, 20, 50),
  };

  final GlobalKey<FormState> _form = GlobalKey<FormState>();
  final TextEditingController _calories = TextEditingController();
  final TextEditingController _protein = TextEditingController();
  final TextEditingController _carbs = TextEditingController();
  final TextEditingController _fat = TextEditingController();
  UserGoals? _loaded;
  bool _saving = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Also picks up goals replaced by a restore.
    final goals = context.watch<GoalsProvider>().goals;
    if (!identical(goals, _loaded)) {
      _loaded = goals;
      _show(goals.calories, goals.protein, goals.carbs, goals.fats);
    }
  }

  @override
  void dispose() {
    for (final c in [_calories, _protein, _carbs, _fat]) {
      c.dispose();
    }
    super.dispose();
  }

  void _show(double calories, double protein, double carbs, double fat) {
    _calories.text = calories.round().toString();
    _protein.text = protein.round().toString();
    _carbs.text = carbs.round().toString();
    _fat.text = fat.round().toString();
  }

  double _value(TextEditingController c) => parseNumber(c.text) ?? 0;

  bool get _changed {
    final g = _loaded!;
    return _value(_calories) != g.calories.round() ||
        _value(_protein) != g.protein.round() ||
        _value(_carbs) != g.carbs.round() ||
        _value(_fat) != g.fats.round();
  }

  void _applySplit((int, int, int) split) {
    final calories = _value(_calories);
    if (calories <= 0) return;
    setState(
      () => _show(
        calories,
        calories * split.$1 / 100 / 4,
        calories * split.$2 / 100 / 4,
        calories * split.$3 / 100 / 9,
      ),
    );
  }

  Future<void> _save() async {
    if (_saving || !_form.currentState!.validate()) return;
    setState(() => _saving = true);
    FocusScope.of(context).unfocus();
    final messenger = ScaffoldMessenger.of(context);
    final goals = context.read<GoalsProvider>();
    final saved = await tryWrite(
      messenger,
      () => goals.saveGoals(
        UserGoals(
          calories: _value(_calories),
          protein: _value(_protein),
          carbs: _value(_carbs),
          fats: _value(_fat),
        ),
      ),
    );
    if (saved) showMessage(messenger, 'Goals saved');
    if (mounted) setState(() => _saving = false);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final calories = _value(_calories);
    final fromMacros =
        _value(_protein) * 4 + _value(_carbs) * 4 + _value(_fat) * 9;
    final difference = fromMacros - calories;

    String share(TextEditingController c, int perGram) => calories <= 0
        ? ''
        : '${(_value(c) * perGram / calories * 100).round()}% of calories';

    Widget field(TextEditingController c, String label, {int? perGram}) =>
        Padding(
          padding: const EdgeInsets.only(bottom: 16),
          child: NumberField(
            controller: c,
            label: label,
            unit: perGram == null ? 'kcal' : 'g',
            helper: perGram == null ? null : share(c, perGram),
            required: perGram == null,
            max: perGram == null ? 15000 : 3000,
            onChanged: (_) => setState(() {}),
          ),
        );

    return Scaffold(
      appBar: AppBar(
        title: const Text('Goals'),
        actions: [widget.settingsButton],
      ),
      body: Form(
        key: _form,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
          children: [
            field(_calories, 'Calories a day'),
            if (calories > 0 && calories < 1200)
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 0, 4, 16),
                child: Text(
                  'Under 1,200 kcal a day is too little for most adults. '
                  'Please talk to a doctor or dietitian first.',
                  style: theme.textTheme.bodyMedium,
                ),
              ),
            Text('Set macros from a split', style: theme.textTheme.titleSmall),
            const SizedBox(height: 4),
            Wrap(
              spacing: 8,
              children: [
                for (final MapEntry(:key, :value) in _splits.entries)
                  ActionChip(
                    label: Text(key),
                    tooltip:
                        '${value.$1}% protein, ${value.$2}% carbs, '
                        '${value.$3}% fat',
                    onPressed: () => _applySplit(value),
                  ),
              ],
            ),
            const SizedBox(height: 16),
            field(_protein, 'Protein', perGram: 4),
            field(_carbs, 'Carbs', perGram: 4),
            field(_fat, 'Fat', perGram: 9),
            Text(
              difference.abs() < 25
                  ? 'These macros add up to your calorie goal.'
                  : 'These macros add up to ${formatWhole(fromMacros)} kcal, '
                        '${formatWhole(difference.abs())} '
                        '${difference > 0 ? 'more' : 'less'} than your goal.',
              style: theme.textTheme.bodyMedium?.copyWith(color: muted),
            ),
            const SizedBox(height: 20),
            FilledButton(
              onPressed: _changed && !_saving ? _save : null,
              child: const Text('Save goals'),
            ),
          ],
        ),
      ),
    );
  }
}
