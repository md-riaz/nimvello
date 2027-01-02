/// The fields that `make:module` takes, such as `amount:number`.
library;

import 'package:nimvello_cli/nimvello_cli.dart' show sqlKeywords;

/// A field of a generated module. The first one names the record.
class ModuleField {
  final String name;
  final String type;
  final bool nullable;

  const ModuleField(this.name, {this.type = 'text', this.nullable = false});

  static const types = ['text', 'number', 'integer', 'date', 'bool'];

  /// The name in Dart: `spentOn` for `spent_on`.
  String get property => name.replaceAllMapped(
    RegExp('_(.)'),
    (match) => match.group(1)!.toUpperCase(),
  );

  /// The label on the pages: `Spent on` for `spent_on`.
  String get label =>
      name[0].toUpperCase() + name.substring(1).replaceAll('_', ' ');

  /// A date can be missing also where the form requires one, because an
  /// answer of the server may lack it.
  bool get _optional => nullable || type == 'date';

  String get _declaration {
    final dartType = switch (type) {
      'number' => 'num',
      'integer' => 'int',
      'date' => 'DateTime',
      'bool' => 'bool',
      _ => 'String',
    };
    return '  final $dartType${_optional ? '?' : ''} $property;\n';
  }

  String get _parameter => '${_optional ? '' : 'required '}this.$property';

  String get _fromJson {
    final json = "json['$name']";
    final value = switch (type) {
      'number' => "num.tryParse('\${$json}')${nullable ? '' : ' ?? 0'}",
      'integer' => "int.tryParse('\${$json}')${nullable ? '' : ' ?? 0'}",
      'date' => "DateTime.tryParse('\${$json}')",
      // The table has 1 for true.
      'bool' => '$json == true || $json == 1',
      _ => "$json?.toString()${nullable ? '' : " ?? ''"}",
    };
    return '      $property: $value,\n';
  }

  String get _toJson {
    final value = type == 'date'
        ? "$property?.toIso8601String().split('T').first"
        : property;
    return "      '$name': $value,\n";
  }

  String get _column {
    final sqlType = switch (type) {
      'number' => 'NUMERIC',
      'integer' || 'bool' => 'INTEGER',
      _ => 'TEXT',
    };
    return '$name $sqlType${_optional ? '' : ' NOT NULL'}';
  }

  /// The value of `item` as a text.
  String get _text => switch (type) {
    'date' => "item.$property?.toIso8601String().split('T').first ?? ''",
    'text' => 'item.$property${nullable ? " ?? ''" : ''}',
    _ => "'\${item.$property${nullable ? " ?? ''" : ''}}'",
  };

  /// What the record is called.
  String get _title => switch (type) {
    'text' when nullable => "item.$property ?? 'Untitled'",
    'text' => "item.$property.isEmpty ? 'Untitled' : item.$property",
    _ => _text,
  };

  String get _formField {
    if (type == 'bool') {
      return '''
                SwitchFormField(
                  title: const Text('$label'),
                  initialValue: item?.$property ?? false,
                  validator: controller.rules('$name', ''),
                  onSaved: (value) => _data['$name'] = value ?? false,
                ),
''';
    }
    final rules = [
      if (!nullable) 'required',
      switch (type) {
        'number' => 'numeric',
        'integer' => 'integer',
        'date' => 'date',
        _ => 'max:255',
      },
    ].join('|');
    if (type == 'date') {
      return '''
                DateFormField(
                  initialValue: item?.$property,
                  decoration: const InputDecoration(labelText: '$label'),
                  firstDate: DateTime(1900),
                  lastDate: DateTime(2100),
                  validator: controller.rules('$name', '$rules'),
                  onSaved: (value) => _data['$name'] = value?.toIso8601String().split('T').first,
                ),
''';
    }
    final initial = type == 'text'
        ? 'item?.$property'
        : 'item?.$property${nullable ? '?' : ''}.toString()';
    final keyboard = switch (type) {
      'number' => '                  keyboardType: const TextInputType.numberWithOptions(decimal: true),\n',
      'integer' => '                  keyboardType: TextInputType.number,\n',
      _ => '',
    };
    final saved = switch (type) {
      'number' => 'num.tryParse(value!.trim())',
      'integer' => 'int.tryParse(value!.trim())',
      _ when nullable => 'value!.trim().isEmpty ? null : value.trim()',
      _ => 'value?.trim()',
    };
    return '''
                TextFormField(
                  initialValue: $initial,
                  decoration: const InputDecoration(labelText: '$label'),
$keyboard                  validator: controller.rules('$name', '$rules'),
                  onSaved: (value) => _data['$name'] = $saved,
                ),
''';
  }

  String _tableColumn({required bool first}) {
    final cell = first
        ? 'Text($_title)'
        : type == 'bool'
        ? 'Checkbox(value: item.$property, onChanged: null)'
        : 'Text($_text)';
    final numeric = type == 'number' || type == 'integer';
    return '''
              ResponsiveDataColumn(
                id: '$name',
                label: '$label',
${numeric ? '                numeric: true,\n' : ''}                cell: (item) => $cell,
              ),
''';
  }

  String get _detail => type == 'bool'
      ? "              CheckboxListTile(title: const Text('$label'), value: item.$property, onChanged: null),\n"
      : "              ListTile(title: const Text('$label'), subtitle: Text($_text)),\n";

  /// A value for the generated test, as `create()` takes it.
  String get _sample => switch (type) {
    'number' || 'integer' => '1',
    'date' => "'2026-01-31'",
    'bool' => 'true',
    _ => "'First'",
  };
}

/// The field of a module that is made without any.
const _name = ModuleField('name');

/// Words that Dart or a generated model uses itself.
const _taken = {
  'assert', 'break', 'case', 'catch', 'class', 'const', 'continue', //
  'default', 'do', 'else', 'enum', 'extends', 'false', 'final', 'finally',
  'for', 'if', 'in', 'is', 'new', 'null', 'rethrow', 'return', 'super',
  'switch', 'this', 'throw', 'true', 'try', 'var', 'void', 'while', 'with',
  'attributes', 'hash_code', 'id', 'runtime_type', 'to_json',
};

/// Reads fields such as `name`, `amount:number` and `note:text:nullable`.
/// Throws a [FormatException] that says what is wrong with one.
List<ModuleField> parseFields(Iterable<String> args, {required bool offline}) {
  final fields = <ModuleField>[];
  for (final arg in args) {
    final [name, ...rest] = arg.split(':');
    final nullable = rest.isNotEmpty && rest.last == 'nullable';
    if (nullable) rest.removeLast();
    final type = rest.isEmpty ? 'text' : rest.first;
    if (rest.length > 1 || !ModuleField.types.contains(type)) {
      throw FormatException(
        'Write the field $arg as name:type or name:type:nullable, with one of '
        'the types ${ModuleField.types.join(', ')}.',
      );
    }
    if (!RegExp(r'^[a-z][a-z0-9]*(_[a-z0-9]+)*$').hasMatch(name)) {
      throw FormatException('Write the field "$name" in snake_case.');
    }
    if (_taken.contains(name) || (offline && sqlKeywords.contains(name))) {
      throw FormatException('A field can\'t be called $name.');
    }
    if (type == 'bool' && nullable) {
      throw FormatException('$name is a bool, which is false when empty.');
    }
    if (fields.any((field) => field.name == name)) {
      throw FormatException('The field $name is there twice.');
    }
    fields.add(ModuleField(name, type: type, nullable: nullable));
  }
  return fields;
}

/// Adds the labels of [fields] to the [texts] of a module, with their keys in
/// `lang/`.
Map<String, String> fieldTexts(
  String module,
  Map<String, String> texts,
  List<ModuleField> fields,
) {
  final result = {...texts};
  for (final field in fields) {
    final key = '$module.${field.name}';
    result.putIfAbsent(
      field.label,
      // `title` is the title of the module, for example.
      () => texts.containsValue(key) ? '${key}_field' : key,
    );
  }
  return result;
}

/// The columns of the table, for the migration of an offline module.
String tableColumns(List<ModuleField> fields) =>
    fields.map((field) => field._column).join(',\n        ');

/// Puts [fields] into a file that was generated for the field `name`.
String withFields(String source, List<ModuleField> fields) {
  String each(String Function(ModuleField field) write) =>
      fields.map(write).join();
  final first = fields.first;
  final parameters = fields.map((field) => field._parameter);
  final inOneLine = '({required this.id, ${parameters.join(', ')}})';
  final needed = fields.where((field) => !field.nullable);

  final replacements = {
    // The model.
    _name._declaration: each((field) => field._declaration),
    '({required this.id, required this.name})': inOneLine.length <= 60
        ? inOneLine
        : '({\n    required this.id,\n'
              '${parameters.map((it) => '    $it,\n').join()}  })',
    '    this.id,\n    required this.name,\n':
        '    this.id,\n${each((field) => '    ${field._parameter},\n')}',
    _name._fromJson: each((field) => field._fromJson),
    _name._toJson: each((field) => field._toJson),
    // The form.
    _name._formField: fields
        .map((field) => field._formField)
        .join('                const SizedBox(height: 16),\n'),
    // The list, with room for four columns.
    _name._tableColumn(first: true): fields
        .take(4)
        .map((field) => field._tableColumn(first: field == first))
        .join(),
    'rowLabel: (item) => item.name,': 'rowLabel: (item) => ${first._text},',
    // The details.
    'Text(${_name._title}, style': 'Text(${first._title}, style',
    if (fields.length > 1) ...{
      "import 'dart:convert';\n\n": '',
      "              SelectableText(const JsonEncoder.withIndent('  ').convert(item.toJson())),\n":
          fields.skip(1).map((field) => field._detail).join(),
    },
    // The test.
    "{'name': 'First'}":
        '{${needed.map((it) => "'${it.name}': ${it._sample}").join(', ')}}',
    ".single.name, 'First'": first.nullable
        ? '.single.${first.property}, isNull'
        : '.single.${first.property}, '
              '${first.type == 'date' ? 'DateTime(2026, 1, 31)' : first._sample}',
  };
  var result = source;
  for (final MapEntry(:key, :value) in replacements.entries) {
    result = result.replaceFirst(key, value);
  }

  final widgets = [
    for (final widget in ['DateFormField', 'SwitchFormField'])
      if (result.contains('$widget(')) widget,
  ];
  if (widgets.isEmpty) return result;
  final nimvello = RegExp("import 'package:nimvello/nimvello.dart'[^;]*;\n");
  return result.replaceFirstMapped(
    nimvello,
    (match) =>
        "${match[0]}import 'package:nimvello_flutter_ui/nimvello_flutter_ui.dart'\n"
        "    show ${widgets.join(', ')};\n",
  );
}
