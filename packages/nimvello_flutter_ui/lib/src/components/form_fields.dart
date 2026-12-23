import 'package:material_ui/material_ui.dart';

/// A form field that picks a date in Material's date picker.
///
/// Shows its label, hint and error through [InputDecoration], as
/// [TextFormField] does. A picked date is a [DateTime] at midnight.
class DateFormField extends FormField<DateTime> {
  /// Creates a date field that accepts [firstDate] to [lastDate].
  DateFormField({
    super.key,
    required DateTime firstDate,
    required DateTime lastDate,
    InputDecoration decoration = const InputDecoration(),
    ValueChanged<DateTime>? onChanged,
    super.initialValue,
    super.onSaved,
    super.validator,
    super.enabled,
    super.autovalidateMode,
  }) : super(
         builder: (field) {
           final context = field.context;
           final theme = Theme.of(context);
           final localizations = MaterialLocalizations.of(context);
           final enabled = field.widget.enabled;
           final value = field.value;

           Future<void> pick() async {
             // The picker refuses to open on a date outside its range.
             var initial = value ?? DateTime.now();
             if (initial.isBefore(firstDate)) initial = firstDate;
             if (initial.isAfter(lastDate)) initial = lastDate;
             final picked = await showDatePicker(
               context: context,
               initialDate: initial,
               firstDate: firstDate,
               lastDate: lastDate,
             );
             if (picked == null || !field.mounted) return;
             field.didChange(picked);
             onChanged?.call(picked);
           }

           return InkWell(
             onTap: enabled ? pick : null,
             child: InputDecorator(
               decoration: decoration.copyWith(
                 enabled: enabled,
                 errorText: field.errorText,
                 suffixIcon:
                     decoration.suffixIcon ?? const Icon(Icons.calendar_today),
               ),
               isEmpty: value == null,
               child: Text(
                 value == null ? '' : localizations.formatCompactDate(value),
                 style: theme.textTheme.bodyLarge?.copyWith(
                   color: enabled ? null : theme.disabledColor,
                 ),
               ),
             ),
           );
         },
       );
}

/// A [CheckboxListTile] that belongs to a [Form]. An error takes the place of
/// [CheckboxListTile.subtitle].
class CheckboxFormField extends FormField<bool> {
  /// Creates a checkbox field, unchecked unless [initialValue] is `true`.
  CheckboxFormField({
    super.key,
    required Widget title,
    Widget? subtitle,
    ValueChanged<bool>? onChanged,
    super.initialValue = false,
    super.onSaved,
    super.validator,
    super.enabled,
    super.autovalidateMode,
  }) : super(
         builder: (field) => CheckboxListTile(
           title: title,
           subtitle: _errorOr(subtitle, field),
           isError: field.hasError,
           value: field.value ?? false,
           onChanged: field.widget.enabled
               ? (value) {
                   field.didChange(value);
                   onChanged?.call(value ?? false);
                 }
               : null,
         ),
       );
}

/// A [SwitchListTile] that belongs to a [Form]. An error takes the place of
/// [SwitchListTile.subtitle].
class SwitchFormField extends FormField<bool> {
  /// Creates a switch field, off unless [initialValue] is `true`.
  SwitchFormField({
    super.key,
    required Widget title,
    Widget? subtitle,
    ValueChanged<bool>? onChanged,
    super.initialValue = false,
    super.onSaved,
    super.validator,
    super.enabled,
    super.autovalidateMode,
  }) : super(
         builder: (field) => SwitchListTile(
           title: title,
           subtitle: _errorOr(subtitle, field),
           value: field.value ?? false,
           onChanged: field.widget.enabled
               ? (value) {
                   field.didChange(value);
                   onChanged?.call(value);
                 }
               : null,
         ),
       );
}

/// The error of [field] in the style of a text field's error, or [subtitle].
Widget? _errorOr(Widget? subtitle, FormFieldState<bool> field) {
  final error = field.errorText;
  if (error == null) return subtitle;
  final theme = Theme.of(field.context);
  final themed = theme.inputDecorationTheme.errorStyle;
  final style = theme.textTheme.bodySmall?.copyWith(
    color: theme.colorScheme.error,
  );
  return Text(error, style: style?.merge(themed));
}
