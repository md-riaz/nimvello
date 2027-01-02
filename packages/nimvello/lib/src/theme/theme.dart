import 'package:get/get.dart';
// Only the enum: `nimvello.dart` stays free of a UI toolkit.
import 'package:material_ui/material_ui.dart' show ThemeMode;
import 'package:nimvello_storage/nimvello_storage.dart';

/// Where the chosen theme mode is stored.
const themeModeStorageKey = 'nimvello.theme.mode';

/// The app's light, dark or system theme mode. `Nimvello.theme` returns it.
///
/// ```dart
/// Obx(() => MaterialApp(themeMode: Nimvello.theme.mode));
/// ```
///
/// [ThemeMode] is the one of `material_ui`.
abstract interface class NimvelloTheme {
  /// The mode kept in [storage], which [Nimvello.boot] registers by default.
  factory NimvelloTheme(NimvelloStorage storage) = _StoredTheme;

  /// [ThemeMode.system] until one was chosen. Reactive, so an `Obx` follows.
  ThemeMode get mode;

  /// Applies [mode] at once and stores it for the next start.
  ///
  /// Throws a `StorageException` when it can't be stored, and goes back to the
  /// stored mode.
  Future<void> setMode(ThemeMode mode);
}

class _StoredTheme implements NimvelloTheme {
  _StoredTheme(this._storage) {
    final name = _storage.get<Object>(themeModeStorageKey);
    _stored =
        ThemeMode.values.where((mode) => mode.name == name).firstOrNull ??
        ThemeMode.system;
    _mode = _stored.obs;
  }

  final NimvelloStorage _storage;
  late final Rx<ThemeMode> _mode;
  late ThemeMode _stored;
  int _changes = 0;
  // The last write. Writes run one at a time, so [_stored] is what the storage
  // holds when a failed one goes back to it.
  Future<void>? _writing;

  @override
  ThemeMode get mode => _mode.value;

  @override
  Future<void> setMode(ThemeMode mode) {
    final change = ++_changes;
    _mode.value = mode;
    final write = _store(mode, change, after: _writing);
    // The caller gets the failure; the next write only waits.
    _writing = write.then((_) {}, onError: (_) {});
    return write;
  }

  Future<void> _store(
    ThemeMode mode,
    int change, {
    required Future<void>? after,
  }) async {
    if (after != null) await after;
    try {
      await _storage.set(themeModeStorageKey, mode.name);
      _stored = mode;
    } catch (_) {
      // A later call decides what is shown.
      if (change == _changes) _mode.value = _stored;
      rethrow;
    }
  }
}
