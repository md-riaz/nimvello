/// Keeps C++ exceptions catchable in a Linux app.
///
/// Flutter's engine exports part of its own unwinder, which then takes over
/// from the system's for every plugin. A throw starts in one and continues in
/// the other, so the process aborts although the plugin catches it:
/// `flutter_secure_storage` does so without a keyring.
/// https://github.com/flutter/flutter/issues/196402
library;

/// The path of the file to change, from the root of the app.
const linuxRunnerCMake = 'linux/runner/CMakeLists.txt';

/// What [linkSystemUnwinder] adds: `libgcc_s` ahead of the engine, so that the
/// loader takes the unwinder from it.
const linuxUnwinderLink = r'''
# The engine exports part of its own unwinder, which makes a plugin abort the
# app where it catches a C++ exception, for example without a keyring:
# https://github.com/flutter/flutter/issues/196402
# Linking libgcc_s first makes the unwinder of the system win.
target_link_options(${BINARY_NAME} PRIVATE
  "LINKER:--push-state,--no-as-needed,-lgcc_s,--pop-state")
''';

/// `-lgcc_s` where `--as-needed`, the default of many linkers, doesn't apply.
/// Nothing needs it where it is linked, so it would be dropped otherwise.
final _forcedUnwinder = RegExp(
  r'--no-as-needed(?:(?!--as-needed|--pop-state|\))[\s\S])*?-lgcc_s\b',
);

/// Whether [cmake], a [linuxRunnerCMake], links the system's unwinder first.
bool linksSystemUnwinder(String cmake) => cmake
    .replaceAll(RegExp(r'#\[\[.*?\]\]', dotAll: true), '')
    .replaceAll(RegExp('#.*'), '')
    .contains(_forcedUnwinder);

/// [cmake], a [linuxRunnerCMake], with [linuxUnwinderLink]. It is unchanged
/// when the unwinder is linked already, and `null` when the file isn't the one
/// `flutter create` wrote.
String? linkSystemUnwinder(String cmake) {
  if (linksSystemUnwinder(cmake)) return cmake;
  const anchor = r'target_link_libraries(${BINARY_NAME} PRIVATE flutter)';
  final at = cmake.indexOf(anchor);
  if (at == -1) return null;
  final newline = cmake.contains('\r\n') ? '\r\n' : '\n';
  return cmake.replaceRange(
    at,
    at,
    '${linuxUnwinderLink.replaceAll('\n', newline)}$newline',
  );
}
