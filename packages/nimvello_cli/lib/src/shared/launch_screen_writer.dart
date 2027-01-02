import 'dart:io';

import 'package:nimvello_cli/src/launch_screen.dart';
import 'package:path/path.dart' as p;

import 'project_plan.dart';

/// Paints the launch screens that `flutter create` wrote in [root] like the
/// theme of the app. See `launch_screen.dart`.
void colorLaunchScreens(ProjectPlan plan, String root) {
  void edit(String path, String? Function(String) change) {
    if (!plan.exists(path)) return;
    final changed = change(plan.read(path));
    if (changed != null) plan.write(path, changed);
  }

  void add(String path, String content) {
    if (!plan.exists(path)) plan.write(path, content);
  }

  void addColor(String folder, String hex) {
    final directory = Directory(folder);
    final defined =
        directory.existsSync() &&
        directory.listSync().whereType<File>().any(
          (file) =>
              file.path.endsWith('.xml') &&
              definesAndroidLaunchColor(file.readAsStringSync()),
        );
    if (!defined) {
      add(p.join(folder, androidLaunchColorsFile), androidLaunchColors(hex));
    }
  }

  final res = p.join(root, 'android', 'app', 'src', 'main', 'res');
  if (Directory(res).existsSync()) {
    addColor(p.join(res, 'values'), launchColorLight);
    addColor(p.join(res, 'values-night'), launchColorDark);
    for (final folder in ['drawable', 'drawable-v21']) {
      edit(
        p.join(res, folder, 'launch_background.xml'),
        androidLaunchBackground,
      );
    }
    for (final folder in ['values', 'values-night']) {
      final styles = p.join(res, folder, 'styles.xml');
      edit(styles, androidStyles);
      if (!plan.exists(styles)) continue;
      final v31 = androidStylesV31(plan.read(styles));
      if (v31 != null) add(p.join(res, '$folder-v31', 'styles.xml'), v31);
    }
  }

  final runner = p.join(root, 'ios', 'Runner');
  final storyboard = p.join(runner, 'Base.lproj', 'LaunchScreen.storyboard');
  if (plan.exists(storyboard)) {
    final changed = iosLaunchStoryboard(plan.read(storyboard));
    if (changed != null) {
      plan.write(storyboard, changed);
      add(
        p.join(
          runner,
          'Assets.xcassets',
          'LaunchBackground.colorset',
          'Contents.json',
        ),
        iosLaunchColorSet(),
      );
    }
  }

  edit(p.join(root, 'web', 'index.html'), webLaunchBackground);
}
