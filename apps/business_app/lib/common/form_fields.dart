import 'package:edids_core/edids_core.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// Text field with label, optional required check and number keyboard.
class Field extends StatelessWidget {
  const Field(
    this.controller,
    this.labelKey, {
    super.key,
    this.required = false,
    this.number = false,
    this.decimal = false,
    this.maxLength,
    this.validator,
    this.maxLines = 1,
    this.enabled = true,
  });

  final TextEditingController controller;
  final String labelKey;
  final bool required;
  final bool number;
  final bool decimal;
  final int? maxLength;
  final String? Function(String v)? validator;
  final int maxLines;
  final bool enabled;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: TextFormField(
      controller: controller,
      enabled: enabled,
      maxLength: maxLength,
      maxLines: maxLines,
      keyboardType: decimal
          ? const TextInputType.numberWithOptions(decimal: true)
          : number
          ? TextInputType.number
          : null,
      inputFormatters: decimal
          ? [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))]
          : number
          ? [FilteringTextInputFormatter.digitsOnly]
          : null,
      decoration: InputDecoration(labelText: context.tr(labelKey), counterText: ''),
      validator: (v) {
        final t = (v ?? '').trim();
        if (required && t.isEmpty) return context.tr('required');
        if (t.isNotEmpty && validator != null) return validator!(t);
        return null;
      },
    ),
  );
}

String? trimOrNull(TextEditingController c) => c.text.trim().isEmpty ? null : c.text.trim();

/// Picks a date with the Material date picker.
class DateField extends StatelessWidget {
  const DateField({
    super.key,
    required this.labelKey,
    required this.value,
    required this.onChanged,
    this.first,
    this.last,
  });
  final String labelKey;
  final DateTime? value;
  final ValueChanged<DateTime> onChanged;
  final DateTime? first;
  final DateTime? last;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: InkWell(
      onTap: () async {
        final now = DateTime.now();
        final d = await showDatePicker(
          context: context,
          initialDate: value ?? now,
          firstDate: first ?? now.subtract(const Duration(days: 60)),
          lastDate: last ?? now.add(const Duration(days: 120)),
        );
        if (d != null) onChanged(d);
      },
      child: InputDecorator(
        decoration: InputDecoration(labelText: context.tr(labelKey), suffixIcon: const Icon(Icons.calendar_today)),
        child: Text(value == null ? '-' : dateText(value)),
      ),
    ),
  );
}
