import 'dart:io';

import 'package:nimvello_cli/src/launch_screen.dart';
import 'package:path/path.dart' as p;

/// Paints the launch screens that `flutter create` wrote in [root] like the
/// theme of the app. See `launch_screen.dart`.
void colorLaunchScreens(String root) {
  void edit(String path, String? Function(String) change) {
    final file = File(path);
    if (!file.existsSync()) return;
    final changed = change(file.readAsStringSync());
    if (changed != null) file.writeAsStringSync(changed);
  }

  void add(String path, String content) {
    final file = File(path);
    if (!file.existsSync()) {
      file
        ..createSync(recursive: true)
        ..writeAsStringSync(content);
    }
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
      if (!File(styles).existsSync()) continue;
      final v31 = androidStylesV31(File(styles).readAsStringSync());
      if (v31 != null) add(p.join(res, '$folder-v31', 'styles.xml'), v31);
    }
  }

  final runner = p.join(root, 'ios', 'Runner');
  final storyboard = File(
    p.join(runner, 'Base.lproj', 'LaunchScreen.storyboard'),
  );
  if (storyboard.existsSync()) {
    final changed = iosLaunchStoryboard(storyboard.readAsStringSync());
    if (changed != null) {
      storyboard.writeAsStringSync(changed);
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
