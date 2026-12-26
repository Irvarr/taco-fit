// lib/screens/profile_screen.dart
//
// Goals & Settings screen. Calories, macro grams, and macro percentages are
// shown together and kept in sync as the user edits.

import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../models/user_goals.dart';
import '../providers/goals_provider.dart';

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  final _formKey = GlobalKey<FormState>();

  late final TextEditingController _calCtrl;
  late final TextEditingController _proGCtrl;
  late final TextEditingController _carbGCtrl;
  late final TextEditingController _fatGCtrl;
  late final TextEditingController _proPCtrl;
  late final TextEditingController _carbPCtrl;
  late final TextEditingController _fatPCtrl;

  bool _syncing = false;
  bool _dirty = false;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _calCtrl = TextEditingController();
    _proGCtrl = TextEditingController();
    _carbGCtrl = TextEditingController();
    _fatGCtrl = TextEditingController();
    _proPCtrl = TextEditingController();
    _carbPCtrl = TextEditingController();
    _fatPCtrl = TextEditingController();

    _calCtrl.addListener(_onCaloriesChanged);
    _proGCtrl.addListener(() => _onGramsChanged(_Macro.protein));
    _carbGCtrl.addListener(() => _onGramsChanged(_Macro.carbs));
    _fatGCtrl.addListener(() => _onGramsChanged(_Macro.fat));
    _proPCtrl.addListener(() => _onPercentChanged(_Macro.protein));
    _carbPCtrl.addListener(() => _onPercentChanged(_Macro.carbs));
    _fatPCtrl.addListener(() => _onPercentChanged(_Macro.fat));
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_dirty) _syncFromProvider();
  }

  @override
  void dispose() {
    _calCtrl
      ..removeListener(_onCaloriesChanged)
      ..dispose();
    _proGCtrl.dispose();
    _carbGCtrl.dispose();
    _fatGCtrl.dispose();
    _proPCtrl.dispose();
    _carbPCtrl.dispose();
    _fatPCtrl.dispose();
    super.dispose();
  }

  void _syncFromProvider() {
    final g = context.read<GoalsProvider>().goals;
    _syncing = true;
    _setText(_calCtrl, g.calories.toStringAsFixed(0));
    _setText(_proGCtrl, g.effectiveProtein.toStringAsFixed(0));
    _setText(_carbGCtrl, g.effectiveCarbs.toStringAsFixed(0));
    _setText(_fatGCtrl, g.effectiveFats.toStringAsFixed(0));
    _syncPercentsFromGrams();
    _syncing = false;
  }

  void _onCaloriesChanged() {
    if (_syncing) return;
    _syncing = true;
    _syncGramsFromPercents();
    _syncing = false;
    _markDirty();
  }

  void _onGramsChanged(_Macro macro) {
    if (_syncing) return;
    _syncing = true;
    _setPercentController(macro, _pctForMacro(macro));
    _syncing = false;
    _markDirty();
  }

  void _onPercentChanged(_Macro macro) {
    if (_syncing) return;
    _syncing = true;
    _setGramController(macro, _gramsForMacro(macro));
    _syncing = false;
    _markDirty();
  }

  void _markDirty() {
    if (!_dirty && mounted) setState(() => _dirty = true);
  }

  double get _calories => double.tryParse(_calCtrl.text) ?? 0;
  double get _proteinGrams => double.tryParse(_proGCtrl.text) ?? 0;
  double get _carbGrams => double.tryParse(_carbGCtrl.text) ?? 0;
  double get _fatGrams => double.tryParse(_fatGCtrl.text) ?? 0;
  double get _proteinPct => double.tryParse(_proPCtrl.text) ?? 0;
  double get _carbPct => double.tryParse(_carbPCtrl.text) ?? 0;
  double get _fatPct => double.tryParse(_fatPCtrl.text) ?? 0;

  double get _pctTotal => _proteinPct + _carbPct + _fatPct;
  bool get _pctValid => (_pctTotal - 100).abs() < 0.05;

  void _syncPercentsFromGrams() {
    _setText(_proPCtrl, _formatPct(_pctForMacro(_Macro.protein)));
    _setText(_carbPCtrl, _formatPct(_pctForMacro(_Macro.carbs)));
    _setText(_fatPCtrl, _formatPct(_pctForMacro(_Macro.fat)));
  }

  void _syncGramsFromPercents() {
    _setText(_proGCtrl, _formatGrams(_gramsForMacro(_Macro.protein)));
    _setText(_carbGCtrl, _formatGrams(_gramsForMacro(_Macro.carbs)));
    _setText(_fatGCtrl, _formatGrams(_gramsForMacro(_Macro.fat)));
  }

  double _pctForMacro(_Macro macro) {
    if (_calories <= 0) return 0;
    return switch (macro) {
      _Macro.protein => _proteinGrams * 4 / _calories * 100,
      _Macro.carbs => _carbGrams * 4 / _calories * 100,
      _Macro.fat => _fatGrams * 9 / _calories * 100,
    };
  }

  double _gramsForMacro(_Macro macro) {
    if (_calories <= 0) return 0;
    return switch (macro) {
      _Macro.protein => _calories * _proteinPct / 100 / 4,
      _Macro.carbs => _calories * _carbPct / 100 / 4,
      _Macro.fat => _calories * _fatPct / 100 / 9,
    };
  }

  void _setGramController(_Macro macro, double value) {
    final text = _formatGrams(value);
    switch (macro) {
      case _Macro.protein:
        _setText(_proGCtrl, text);
      case _Macro.carbs:
        _setText(_carbGCtrl, text);
      case _Macro.fat:
        _setText(_fatGCtrl, text);
    }
  }

  void _setPercentController(_Macro macro, double value) {
    final text = _formatPct(value);
    switch (macro) {
      case _Macro.protein:
        _setText(_proPCtrl, text);
      case _Macro.carbs:
        _setText(_carbPCtrl, text);
      case _Macro.fat:
        _setText(_fatPCtrl, text);
    }
  }

  static void _setText(TextEditingController controller, String value) {
    if (controller.text == value) return;
    controller.value = TextEditingValue(
      text: value,
      selection: TextSelection.collapsed(offset: value.length),
    );
  }

  static String _formatGrams(double value) =>
      value.isFinite ? value.round().toString() : '0';

  static String _formatPct(double value) {
    if (!value.isFinite) return '0';
    final rounded = (value * 10).round() / 10;
    return rounded == rounded.roundToDouble()
        ? rounded.toStringAsFixed(0)
        : rounded.toStringAsFixed(1);
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    if (!_pctValid) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Macro percentages must total 100%'),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    setState(() => _saving = true);
    final updated = UserGoals(
      calories: _calories,
      protein: _proteinGrams,
      carbs: _carbGrams,
      fats: _fatGrams,
      goalMode: UserGoals.modePercent,
      proteinPct: _proteinPct,
      carbsPct: _carbPct,
      fatsPct: _fatPct,
    );

    await context.read<GoalsProvider>().saveGoals(updated);

    if (!mounted) return;
    setState(() {
      _saving = false;
      _dirty = false;
    });
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: const Text('Goals saved'),
          behavior: SnackBarBehavior.floating,
          margin: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          duration: const Duration(seconds: 2),
        ),
      );
  }

  Future<void> _resetToDefaults() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Reset goals?'),
        content: const Text('Restores default calorie and macro targets.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text(
              'Reset',
              style: TextStyle(color: Color(0xFFEF5350)),
            ),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await context.read<GoalsProvider>().resetToDefaults();
    setState(() => _dirty = false);
    _syncFromProvider();
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF2F2F7),
      appBar: AppBar(
        backgroundColor: const Color(0xFFF2F2F7),
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        title: const Text(
          'Goals',
          style: TextStyle(fontWeight: FontWeight.bold),
        ),
        actions: [
          TextButton(
            onPressed: _resetToDefaults,
            child: const Text(
              'Reset',
              style: TextStyle(color: Color(0xFF8A8A8E)),
            ),
          ),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 104),
        child: Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const _SectionHeader('Calorie Goal'),
              const SizedBox(height: 10),
              _GoalField(
                label: 'Daily Calories',
                unit: 'kcal',
                controller: _calCtrl,
                icon: Icons.local_fire_department_outlined,
                iconColor: const Color(0xFFE8622A),
              ),
              const SizedBox(height: 20),
              Row(
                children: [
                  const Expanded(child: _SectionHeader('Macro Targets')),
                  _PctSumIndicator(total: _pctTotal),
                ],
              ),
              const SizedBox(height: 10),
              _MacroGoalRow(
                label: 'Protein',
                color: const Color(0xFF5C6BC0),
                icon: Icons.fitness_center_outlined,
                gramsController: _proGCtrl,
                percentController: _proPCtrl,
              ),
              const SizedBox(height: 10),
              _MacroGoalRow(
                label: 'Carbs',
                color: const Color(0xFFFF8A65),
                icon: Icons.grain_outlined,
                gramsController: _carbGCtrl,
                percentController: _carbPCtrl,
              ),
              const SizedBox(height: 10),
              _MacroGoalRow(
                label: 'Fat',
                color: const Color(0xFF26A69A),
                icon: Icons.water_drop_outlined,
                gramsController: _fatGCtrl,
                percentController: _fatPCtrl,
              ),
              const SizedBox(height: 16),
              _CalorieMathCard(
                proteinCalories: _proteinGrams * 4,
                carbsCalories: _carbGrams * 4,
                fatCalories: _fatGrams * 9,
                goalCalories: math.max(_calories, 0),
              ),
              const SizedBox(height: 28),
              SizedBox(
                width: double.infinity,
                height: 54,
                child: FilledButton(
                  onPressed: _saving ? null : _save,
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFFE8622A),
                    disabledBackgroundColor: const Color(0xFFD0D0D8),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                  ),
                  child: _saving
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Text(
                          'Save Goals',
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                            color: Colors.white,
                          ),
                        ),
                ),
              ),
              const SizedBox(height: 24),
              const _SectionHeader('About'),
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: const Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Taco Tuesday',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.bold,
                        color: Color(0xFF1C1C1E),
                      ),
                    ),
                    SizedBox(height: 4),
                    Text(
                      'Fast macro tracking with food quality visibility.',
                      style: TextStyle(fontSize: 13, color: Color(0xFF8A8A8E)),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

enum _Macro { protein, carbs, fat }

class _MacroGoalRow extends StatelessWidget {
  final String label;
  final Color color;
  final IconData icon;
  final TextEditingController gramsController;
  final TextEditingController percentController;

  const _MacroGoalRow({
    required this.label,
    required this.color,
    required this.icon,
    required this.gramsController,
    required this.percentController,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          flex: 7,
          child: _GoalField(
            label: label,
            unit: 'g',
            controller: gramsController,
            icon: icon,
            iconColor: color,
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          flex: 5,
          child: _GoalField(
            label: '$label %',
            unit: '%',
            controller: percentController,
            icon: Icons.percent_rounded,
            iconColor: color,
            allowDecimal: true,
            allowZero: true,
            maxValue: 100,
          ),
        ),
      ],
    );
  }
}

class _PctSumIndicator extends StatelessWidget {
  final double total;

  const _PctSumIndicator({required this.total});

  @override
  Widget build(BuildContext context) {
    final isValid = (total - 100).abs() < 0.05;
    final color = isValid ? const Color(0xFF43A047) : const Color(0xFFEF5350);

    return Text(
      '${total.toStringAsFixed(1)}%',
      style: TextStyle(fontSize: 12, color: color, fontWeight: FontWeight.w700),
    );
  }
}

class _CalorieMathCard extends StatelessWidget {
  final double proteinCalories;
  final double carbsCalories;
  final double fatCalories;
  final double goalCalories;

  const _CalorieMathCard({
    required this.proteinCalories,
    required this.carbsCalories,
    required this.fatCalories,
    required this.goalCalories,
  });

  @override
  Widget build(BuildContext context) {
    final macroCalories = proteinCalories + carbsCalories + fatCalories;
    final delta = goalCalories - macroCalories;
    final valid = delta.abs() < 1;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Expanded(
                child: Text(
                  'Macro Calories',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF1C1C1E),
                  ),
                ),
              ),
              Text(
                '${macroCalories.toStringAsFixed(0)} / ${goalCalories.toStringAsFixed(0)} kcal',
                style: TextStyle(
                  color: valid
                      ? const Color(0xFF43A047)
                      : const Color(0xFFEF5350),
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          _MathLine('Protein', proteinCalories, const Color(0xFF5C6BC0)),
          _MathLine('Carbs', carbsCalories, const Color(0xFFFF8A65)),
          _MathLine('Fat', fatCalories, const Color(0xFF26A69A)),
          if (!valid) ...[
            const SizedBox(height: 8),
            Text(
              delta > 0
                  ? '${delta.toStringAsFixed(0)} kcal left unassigned'
                  : '${delta.abs().toStringAsFixed(0)} kcal over goal',
              style: const TextStyle(color: Color(0xFF8A8A8E), fontSize: 12),
            ),
          ],
        ],
      ),
    );
  }
}

class _MathLine extends StatelessWidget {
  final String label;
  final double calories;
  final Color color;

  const _MathLine(this.label, this.calories, this.color);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Row(
        children: [
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              label,
              style: const TextStyle(fontSize: 12, color: Color(0xFF636366)),
            ),
          ),
          Text(
            '${calories.toStringAsFixed(0)} kcal',
            style: const TextStyle(
              fontSize: 12,
              color: Color(0xFF1C1C1E),
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

class _GoalField extends StatelessWidget {
  final String label;
  final String unit;
  final TextEditingController controller;
  final IconData icon;
  final Color iconColor;
  final bool allowDecimal;
  final bool allowZero;
  final double? maxValue;

  const _GoalField({
    required this.label,
    required this.unit,
    required this.controller,
    required this.icon,
    required this.iconColor,
    this.allowDecimal = false,
    this.allowZero = false,
    this.maxValue,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
      ),
      child: TextFormField(
        controller: controller,
        keyboardType: TextInputType.numberWithOptions(decimal: allowDecimal),
        inputFormatters: [
          allowDecimal
              ? FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d*'))
              : FilteringTextInputFormatter.digitsOnly,
        ],
        style: const TextStyle(
          fontSize: 16,
          fontWeight: FontWeight.w600,
          color: Color(0xFF1C1C1E),
        ),
        validator: (v) {
          final n = double.tryParse(v ?? '');
          if (n == null) return 'Enter a number';
          if (!allowZero && n <= 0) return 'Must be positive';
          if (allowZero && n < 0) return 'Must be 0 or more';
          if (maxValue != null && n > maxValue!) {
            return 'Max ${maxValue!.toStringAsFixed(0)}';
          }
          return null;
        },
        decoration: InputDecoration(
          prefixIcon: Icon(icon, color: iconColor, size: 20),
          labelText: label,
          labelStyle: const TextStyle(color: Color(0xFF8A8A8E), fontSize: 14),
          suffixText: unit,
          suffixStyle: const TextStyle(color: Color(0xFFAEAEB2), fontSize: 14),
          filled: true,
          fillColor: Colors.white,
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(16),
            borderSide: BorderSide.none,
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(16),
            borderSide: const BorderSide(color: Color(0xFFE8622A), width: 2),
          ),
          errorBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(16),
            borderSide: const BorderSide(color: Color(0xFFEF5350), width: 1.5),
          ),
          focusedErrorBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(16),
            borderSide: const BorderSide(color: Color(0xFFEF5350), width: 2),
          ),
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 16,
            vertical: 16,
          ),
        ),
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  final String text;

  const _SectionHeader(this.text);

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: const TextStyle(
        fontSize: 13,
        fontWeight: FontWeight.w600,
        color: Color(0xFF8A8A8E),
        letterSpacing: 0.4,
      ),
    );
  }
}
