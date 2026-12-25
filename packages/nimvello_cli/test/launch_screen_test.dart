import 'dart:convert';

import 'package:nimvello_cli/src/launch_screen.dart';
import 'package:test/test.dart';

void main() {
  test('the Android launch background takes the theme color', () {
    for (final white in ['@android:color/white', '?android:colorBackground']) {
      expect(
        androidLaunchBackground('<item android:drawable="$white" />'),
        '<item android:drawable="@color/nimvello_launch_background" />',
      );
    }
    expect(androidLaunchColors('FBF8FF'), contains('>#FBF8FF<'));
  });

  test('Android 12 gets the color of its splash screen', () {
    final v31 = androidStylesV31(
      '<item name="android:windowBackground">@drawable/launch_background'
      '</item>',
    );
    expect(v31, contains('android:windowSplashScreenBackground'));
  });

  test('the iOS launch screen uses a color set with a dark variant', () {
    final storyboard = iosLaunchStoryboard(
      '<dependencies>\n</dependencies>\n'
      '<color key="backgroundColor" red="1" green="1" blue="1" alpha="1" '
      'colorSpace="custom" customColorSpace="sRGB"/>\n'
      '<resources>\n</resources>',
    );
    expect(storyboard, contains('name="LaunchBackground"/>'));
    expect(storyboard, contains('<namedColor name="LaunchBackground">'));

    final colors = jsonDecode(iosLaunchColorSet()) as Map<String, dynamic>;
    expect(colors['colors'], hasLength(2));
  });

  test('the web page is painted before the engine loads', () {
    expect(
      webLaunchBackground('<head></head>'),
      allOf(contains('#FBF8FF'), contains('#121318')),
    );
  });

  test('a file that the app changed is left alone', () {
    expect(androidLaunchBackground('<item />'), isNull);
    expect(androidStyles('<style/>'), isNull);
    expect(iosLaunchStoryboard('<document/>'), isNull);
    expect(webLaunchBackground('<body/>'), isNull);
  });
}
