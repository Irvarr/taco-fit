// lib/widgets/number_field.dart

import 'package:material_ui/material_ui.dart';

import '../utils/formatting.dart';

/// A form field for a non-negative number with a unit.
class NumberField extends StatelessWidget {
  final TextEditingController controller;
  final String label;
  final String unit;
  final String? helper;
  final bool required;

  /// Largest believable value; above it is treated as a typing slip.
  final double max;
  final ValueChanged<String>? onChanged;

  const NumberField({
    super.key,
    required this.controller,
    required this.label,
    required this.unit,
    this.helper,
    this.required = false,
    this.max = 20000,
    this.onChanged,
  });

  @override
  Widget build(BuildContext context) => TextFormField(
    controller: controller,
    onChanged: onChanged,
    keyboardType: const TextInputType.numberWithOptions(decimal: true),
    textInputAction: TextInputAction.next,
    autovalidateMode: AutovalidateMode.onUserInteraction,
    decoration: InputDecoration(
      labelText: label,
      suffixText: unit,
      helperText: helper,
      helperMaxLines: 3,
      errorMaxLines: 2,
    ),
    validator: (text) {
      if (text == null || text.trim().isEmpty) {
        return required ? 'Needed' : null;
      }
      final value = parseNumber(text);
      if (value == null) return 'Enter a number';
      if (value > max) return 'Too large';
      if (required && value == 0) return 'Must be more than 0';
      return null;
    },
  );
}
