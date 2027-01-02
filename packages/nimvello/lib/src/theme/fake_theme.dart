import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart' show ThemeMode;
import 'package:nimvello_storage/nimvello_storage.dart';

import 'theme.dart';

/// A [NimvelloTheme] that keeps the mode in memory.
///
/// ```dart
/// final theme = FakeTheme(mode: ThemeMode.dark);
/// await Nimvello.testBoot(theme: theme);
/// theme.failure = 'disk full';
/// ```
class FakeTheme implements NimvelloTheme {
  FakeTheme({ThemeMode mode = ThemeMode.system}) : _mode = mode.obs;

  final Rx<ThemeMode> _mode;

  /// While set, [setMode] changes nothing and throws a `StorageException` with
  /// this as its cause.
  Object? failure;

  @override
  ThemeMode get mode => _mode.value;

  @override
  Future<void> setMode(ThemeMode mode) async {
    if (failure case final cause?) {
      throw StorageException(themeModeStorageKey, cause);
    }
    _mode.value = mode;
  }
}
