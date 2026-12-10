import 'package:material_ui/material_ui.dart';
import 'package:nimvello/nimvello.dart';

class AppThemeMode {
  static final mode = ThemeMode.system.obs;
  static void init() {
    final saved = Nimvello.storage.get<String>('nimvello.theme.mode');
    mode.value = ThemeMode.values.firstWhere(
      (value) => value.name == saved,
      orElse: () => ThemeMode.system,
    );
  }

  static void setMode(ThemeMode value) {
    mode.value = value;
    Nimvello.storage.set('nimvello.theme.mode', value.name);
  }

  static void toggle() =>
      setMode(mode.value == ThemeMode.dark ? ThemeMode.light : ThemeMode.dark);
}
