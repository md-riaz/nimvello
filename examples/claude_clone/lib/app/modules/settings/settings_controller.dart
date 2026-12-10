import '../../shared/app_theme_mode.dart';

import 'package:material_ui/material_ui.dart';
import 'package:nimvello/nimvello.dart';

import '../../shared/feature_ids.dart';

/// Demonstrates theme and [FeatureService] patterns.
///
/// Demo features are registered once at app startup (see [main]) so they
/// persist across [SettingsController] lifecycles.  The controller toggles
/// them with [FeatureService.enable] / [FeatureService.disable].
class SettingsController extends NimvelloController {
  // ---------------------------------------------------------------------------
  // Theme
  // ---------------------------------------------------------------------------

  ThemeMode get currentTheme => AppThemeMode.mode.value;

  void setTheme(ThemeMode mode) {
    AppThemeMode.setMode(mode);
  }

  // ---------------------------------------------------------------------------
  // Feature flags
  // ---------------------------------------------------------------------------

  static const demoFeatures = [
    (
      id: AppFeatures.voice,
      label: 'Voice input',
      description: 'Speak instead of type',
    ),
    (
      id: AppFeatures.canvas,
      label: 'Canvas mode',
      description: 'Side-by-side editor view',
    ),
    (
      id: AppFeatures.codeInterpreter,
      label: 'Code interpreter',
      description: 'Run code in chat',
    ),
    (
      id: AppFeatures.artifacts,
      label: 'Artifacts',
      description: 'Render live previews',
    ),
  ];

  bool isEnabled(String featureId) => Nimvello.feature.enabled(featureId);

  void toggle(String featureId) {
    if (Nimvello.feature.enabled(featureId)) {
      Nimvello.feature.disable(featureId);
    } else {
      Nimvello.feature.enable(featureId);
    }
  }
}
