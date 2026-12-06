import 'package:shared_preferences/shared_preferences.dart';

import '../desktop_ports.dart';

/// [NimvelloDesktopStoragePort] over [SharedPreferences].
class SharedPreferencesStorageAdapter implements NimvelloDesktopStoragePort {
  SharedPreferencesStorageAdapter(this._prefs);

  final SharedPreferences _prefs;

  @override
  Future<String?> get(String key) async => _prefs.getString(key);

  @override
  Future<void> set(String key, String value) async {
    await _prefs.setString(key, value);
  }
}
