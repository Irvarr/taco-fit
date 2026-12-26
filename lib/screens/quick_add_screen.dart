// lib/screens/quick_add_screen.dart
//
// Calories, with macros if known, for food that is not worth looking up. Also
// edits an entry made this way.

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../food/portion.dart';
import '../models/meal_entry.dart';
import '../providers/meal_log_provider.dart';
import '../utils/formatting.dart';
import '../widgets/feedback.dart';
import '../widgets/meal_category_ui.dart';
import '../widgets/number_field.dart';
import 'diary_screen.dart';

class QuickAddScreen extends StatefulWidget {
  final String category;

  /// Values to start from.
  final MealEntry? template;

  /// Whether [template] is being edited rather than copied.
  final bool editing;

  const QuickAddScreen.add({super.key, required this.category, this.template})
    : editing = false;

  QuickAddScreen.edit(MealEntry this.template, {super.key})
    : editing = true,
      category = template.category ?? MealCategory.snack;

  @override
  State<QuickAddScreen> createState() => _QuickAddScreenState();
}

class _QuickAddScreenState extends State<QuickAddScreen> {
  final GlobalKey<FormState> _form = GlobalKey<FormState>();
  late final TextEditingController _name;
  late final TextEditingController _calories;
  late final TextEditingController _protein;
  late final TextEditingController _carbs;
  late final TextEditingController _fat;
  late String _category = widget.category;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final t = widget.template;
    String text(double? value) =>
        value == null || value == 0 ? '' : Portion.formatNumber(value);
    _name = TextEditingController(
      text: t == null || t.foodName == 'Quick add' ? '' : t.foodName,
    );
    _calories = TextEditingController(text: text(t?.calories));
    _protein = TextEditingController(text: text(t?.protein));
    _carbs = TextEditingController(text: text(t?.carbs));
    _fat = TextEditingController(text: text(t?.fats));
  }

  @override
  void dispose() {
    for (final c in [_name, _calories, _protein, _carbs, _fat]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _submit() async {
    if (_saving || !_form.currentState!.validate()) return;
    setState(() => _saving = true);
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    final log = context.read<MealLogProvider>();
    final calories = parseNumber(_calories.text)!;
    final protein = parseNumber(_protein.text) ?? 0;
    final carbs = parseNumber(_carbs.text) ?? 0;
    final fats = parseNumber(_fat.text) ?? 0;

    final saved = await tryWrite(messenger, () async {
      if (widget.editing) {
        final name = _name.text.trim();
        await log.updateMeal(
          widget.template!.copyWith(
            foodName: name.isEmpty ? 'Quick add' : name,
            calories: calories,
            protein: protein,
            carbs: carbs,
            fats: fats,
            category: _category,
          ),
        );
      } else {
        await log.quickAdd(
          name: _name.text,
          calories: calories,
          protein: protein,
          carbs: carbs,
          fats: fats,
          category: _category,
        );
      }
    });
    if (!saved) {
      if (mounted) setState(() => _saving = false);
      return;
    }
    navigator.popUntil((route) => route.isFirst);
    showMessage(
      messenger,
      widget.editing
          ? 'Saved'
          : 'Added to ${MealCategory.labelFor(_category).toLowerCase()}',
    );
  }

  Future<void> _delete() async {
    final navigator = Navigator.of(context);
    if (await deleteWithUndo(context, widget.template!)) navigator.pop();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.editing ? 'Edit' : 'Quick add'),
        actions: [
          if (widget.editing)
            IconButton(
              tooltip: 'Delete',
              onPressed: _delete,
              icon: const Icon(Icons.delete_outline_rounded),
            ),
        ],
      ),
      body: Form(
        key: _form,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            NumberField(
              controller: _calories,
              label: 'Calories',
              unit: 'kcal',
              required: true,
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _name,
              maxLength: 80,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(
                labelText: 'What was it? (optional)',
                counterText: '',
              ),
            ),
            const SizedBox(height: 16),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: NumberField(
                    controller: _protein,
                    label: 'Protein',
                    unit: 'g',
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: NumberField(
                    controller: _carbs,
                    label: 'Carbs',
                    unit: 'g',
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: NumberField(controller: _fat, label: 'Fat', unit: 'g'),
                ),
              ],
            ),
            const SizedBox(height: 16),
            MealPicker(
              value: _category,
              onChanged: (value) => setState(() => _category = value),
            ),
            const SizedBox(height: 24),
            FilledButton(
              onPressed: _saving ? null : _submit,
              child: Text(
                widget.editing
                    ? 'Save'
                    : 'Add to ${MealCategory.labelFor(_category).toLowerCase()}',
              ),
            ),
          ],
        ),
      ),
    );
  }
}
