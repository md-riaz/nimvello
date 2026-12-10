import 'package:shared_preferences/shared_preferences.dart';

import '../ports.dart';

/// [DesktopStoragePort] over [SharedPreferences].
class SharedPreferencesStorageAdapter implements DesktopStoragePort {
  SharedPreferencesStorageAdapter(this._prefs);

  final SharedPreferences _prefs;

  @override
  Future<String?> get(String key) async => _prefs.getString(key);

  @override
  Future<void> set(String key, String value) async {
    await _prefs.setString(key, value);
  }
}
