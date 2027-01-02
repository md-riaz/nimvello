/// A file of `templates/`, embedded by `tool/embed_templates.dart`.
class Template {
  const Template(this.path, this.text);

  /// Where the file is in `templates/`, for error messages.
  final String path;
  final String text;

  static final _braces = RegExp(r'\{\{(?:(\w+)\}\})?');

  /// The names of the `{{name}}` placeholders. Throws a [StateError] for a `{{`
  /// that doesn't start one.
  Set<String> get placeholders => {
    for (final match in _braces.allMatches(text))
      match[1] ?? (throw StateError('$path: "{{" is not a {{name}}.')),
  };

  /// [text] with each placeholder replaced by its value. [values] has to name
  /// exactly the [placeholders]; anything else is a bug of the CLI, which must
  /// not write half a file.
  String render([Map<String, String> values = const {}]) {
    final used = placeholders;
    final unfilled = used.difference(values.keys.toSet());
    final unknown = values.keys.toSet().difference(used);
    if (unfilled.isNotEmpty || unknown.isNotEmpty) {
      throw StateError(
        '$path: no value for {${unfilled.join(', ')}}, '
        'no placeholder for {${unknown.join(', ')}}.',
      );
    }
    // In one pass, so that braces inside a value stay as they are.
    return text.replaceAllMapped(_braces, (match) => values[match[1]]!);
  }
}
