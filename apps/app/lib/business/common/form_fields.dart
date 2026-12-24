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

bool _byThousand(String baseUnit) => baseUnit == 'GRAM' || baseUnit == 'ML';

/// What the person typed in eggs, pieces, kg or litres, as eggs, pieces, grams or millilitres.
int? parseQty(String text, String baseUnit) {
  if (!_byThousand(baseUnit)) return int.tryParse(text.trim());
  final v = double.tryParse(text.trim());
  return v == null ? null : (v * 1000).round();
}

/// The opposite of [parseQty].
String qtyInput(int n, String baseUnit) => _byThousand(baseUnit) ? bigQty(n) : '$n';

/// Number field for a quantity; kg and litres can have decimals.
class QtyField extends StatelessWidget {
  const QtyField(
    this.controller,
    this.baseUnit, {
    super.key,
    this.label,
    this.helper,
    this.autofocus = false,
    this.signed = false,
    this.onChanged,
    this.validator,
  });
  final TextEditingController controller;
  final String baseUnit;

  /// Without it the field is called "Number of eggs", "Kilograms" and so on.
  final String? label;
  final String? helper;
  final bool autofocus;
  final bool signed;
  final ValueChanged<String>? onChanged;
  final FormFieldValidator<String>? validator;

  @override
  Widget build(BuildContext context) => TextFormField(
    controller: controller,
    autofocus: autofocus,
    keyboardType: TextInputType.numberWithOptions(decimal: _byThousand(baseUnit), signed: signed),
    decoration: InputDecoration(
      labelText: label ?? context.tr('qty.$baseUnit'),
      suffixText: label == null || !_byThousand(baseUnit) ? null : context.tr('large.$baseUnit', {'n': ''}).trim(),
      helperText: helper,
    ),
    onChanged: onChanged,
    validator: validator,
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
          lastDate: last ?? now.add(const Duration(days: 1100)),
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
