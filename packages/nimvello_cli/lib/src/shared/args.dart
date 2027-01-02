import 'package:nimvello_cli/nimvello_cli.dart';

/// Parsed arguments of a discovery command: positionals, boolean flags, and
/// `--name value` / `--name=value` options. Anything not declared is
/// rejected with `ERR_INVALID_ARGUMENT`.
class CliArgs {
  CliArgs(Iterable<String> raw) : _raw = raw.toList();

  final List<String> _raw;
  final List<String> positional = [];
  final Set<String> _flags = {};
  final Map<String, String> _options = {};

  bool get json => _flags.contains('json');
  bool flag(String name) => _flags.contains(name);
  String? option(String name) => _options[name];

  void parse({
    Set<String> flags = const {},
    Set<String> options = const {},
    int maxPositional = 1,
  }) {
    for (var i = 0; i < _raw.length; i++) {
      final arg = _raw[i];
      if (!arg.startsWith('--')) {
        positional.add(arg);
        continue;
      }
      final equals = arg.indexOf('=');
      final name = arg.substring(2, equals < 0 ? arg.length : equals);
      if (name == 'json' || flags.contains(name)) {
        if (equals >= 0) invalidArgument('--$name does not take a value.');
        _flags.add(name);
      } else if (options.contains(name)) {
        if (equals >= 0) {
          _options[name] = arg.substring(equals + 1);
        } else if (i + 1 < _raw.length) {
          _options[name] = _raw[++i];
        } else {
          invalidArgument('--$name needs a value.');
        }
      } else {
        invalidArgument('Unknown option: --$name');
      }
    }
    if (positional.length > maxPositional) {
      invalidArgument('Unexpected argument: ${positional[maxPositional]}');
    }
  }
}

Never invalidArgument(String message) =>
    throw NimvelloCliError(NimvelloErrorCode.invalidArgument, message);
