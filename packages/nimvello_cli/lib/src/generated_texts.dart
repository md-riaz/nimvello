/// The English texts of the login that `make:auth` writes, and their keys in
/// `lang/`.
const authTexts = {
  'Sign in': 'auth.sign_in',
  'Welcome back': 'auth.welcome_back',
  'Your session has ended. Sign in again to continue.': 'auth.session_ended',
  'Email': 'auth.email',
  'Password': 'auth.password',
  'Login': 'auth.login',
  'Log out': 'auth.log_out',
};

/// The English texts of a module that `make:module` writes, and their keys.
Map<String, String> moduleTexts(String name, String className, String title) =>
    {
      'Create': 'common.create',
      'Edit': 'common.edit',
      'Delete': 'common.delete',
      'Save': 'common.save',
      'Cancel': 'common.cancel',
      'Refresh': 'common.refresh',
      'Validate': 'common.validate',
      'Open form': 'common.open_form',
      'Untitled': 'common.untitled',
      'ID': 'common.id',
      'Delete this record?': 'common.confirm_delete',
      'No records found.': 'common.no_records',
      'Not saved': 'common.not_saved',
      'Retry': 'common.retry',
      'Discard': 'common.discard',
      'Discard the changes that are not saved?': 'common.confirm_discard',
      title: '$name.title',
      'Create $title': '$name.create',
      'Edit $title': '$name.edit',
      '$title details': '$name.details',
      '$title form': '$name.form',
      '$className created': '$name.created',
      '$className updated': '$name.updated',
      '$className deleted': '$name.deleted',
      'Name': '$name.name',
    };

/// Whether [source] has one of [texts] as a string of its own.
bool _has(String source, String text) => source.contains("'$text'");

/// The entries of [texts] that [sources] have.
Map<String, String> usedTexts(
  Iterable<String> sources,
  Map<String, String> texts,
) => {
  for (final MapEntry(key: text, value: key) in texts.entries)
    if (sources.any((source) => _has(source, text))) text: key,
};

/// Reads the [texts] of a generated Dart file from `lang/` instead.
String translateSource(String source, Map<String, String> texts) {
  var result = source;
  for (final MapEntry(key: text, value: key) in texts.entries) {
    if (!_has(result, text)) continue;
    // A widget with a text of `trans()` can't be const.
    result = result
        .replaceAllMapped(
          RegExp("const ((?:\\w+\\(\\s*(?:\\w+: )?)+'${RegExp.escape(text)}')"),
          (match) => match.group(1)!,
        )
        .replaceAll("'$text'", "'$key'.trans()");
  }
  if (result == source) return source;
  const nimvello = "import 'package:nimvello/nimvello.dart'";
  if (result.contains('$nimvello;')) return result;
  final show = RegExp('${RegExp.escape(nimvello)}\\s+show\\s+')
      .firstMatch(result);
  return show != null
      ? result.replaceRange(show.end, show.end, 'NimvelloTrans, ')
      : result.replaceFirst(
          _materialImport,
          '$_materialImport$nimvello show NimvelloTrans;\n',
        );
}

const _materialImport = "import 'package:material_ui/material_ui.dart';\n";

/// Adds [texts] to the content of a `lang/*.json` file. Keeps what is there.
Map<String, dynamic> addTexts(
  Map<String, dynamic> lang,
  Map<String, String> texts,
) {
  final result = {...lang};
  for (final MapEntry(key: text, value: key) in texts.entries) {
    final [group, name] = key.split('.');
    final present = result[group] ?? const <String, dynamic>{};
    // An app may also write a whole key, or a text of its own there.
    if (result.containsKey(key) || present is! Map<String, dynamic>) continue;
    if (!present.containsKey(name)) result[group] = {...present, name: text};
  }
  return result;
}
