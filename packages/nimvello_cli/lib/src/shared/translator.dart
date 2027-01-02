import 'dart:convert';
import 'dart:io';

import 'package:nimvello_cli/nimvello_cli.dart';
import 'package:path/path.dart' as p;

import 'failure.dart';
import 'files.dart';

/// Moves the [texts] of generated sources into `lang/`, in an app that has
/// `lang/en.json`. Files that were made with plain texts keep them: [made] is
/// one of those that a second run finds.
///
/// The language files are read here, before the command changes anything.
class Translator {
  Translator(File made, this.texts)
    : _files =
          File(p.join('lang', 'en.json')).existsSync() &&
              (!made.existsSync() ||
                  made.readAsStringSync().contains('.trans('))
          ? {
              for (final file in Directory('lang').listSync().whereType<File>())
                if (p.extension(file.path) == '.json')
                  file.path: readLanguageFile(file),
            }
          : null;

  final Map<String, String> texts;

  /// The content of each language file by path, or `null` without translations.
  final Map<String, Map<String, dynamic>>? _files;

  /// [sources] with their texts read from `lang/`. Writes nothing.
  Map<String, String> translate(Map<String, String> sources) {
    if (_files == null) return sources;
    final used = usedTexts(sources.values, texts);
    return {
      for (final MapEntry(:key, :value) in sources.entries)
        key: translateSource(value, used),
    };
  }

  /// Adds the texts that the plain [sources] have to every language file.
  void addTextsOf(Map<String, String> sources) {
    final used = usedTexts(sources.values, texts);
    for (final MapEntry(key: path, value: lang) in (_files ?? {}).entries) {
      writeFile(
        path,
        '${const JsonEncoder.withIndent('  ').convert(addTexts(lang, used))}\n',
      );
    }
  }
}

Map<String, dynamic> readLanguageFile(File file) {
  try {
    // Decoded here, so that other bytes than UTF-8 are a FormatException too.
    final content = jsonDecode(utf8.decode(file.readAsBytesSync()));
    if (content is Map<String, dynamic>) return content;
  } on FormatException {
    // Reported below.
  }
  fail(
    '${file.path} is not a JSON object. Fix it and run this again. '
    'Nothing was changed.',
  );
}
