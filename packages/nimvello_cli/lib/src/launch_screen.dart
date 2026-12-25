/// Gives the native launch screen of a new app the background of its theme,
/// so that no white screen shows before the first frame.
///
/// Each function returns `null` when the file isn't the one `flutter create`
/// wrote, which is then left alone.
library;

/// `ColorScheme.fromSeed(seedColor: Colors.indigo).surface`, the scaffold
/// background of the generated `AppTheme`, light and dark.
const launchColorLight = 'FBF8FF';
const launchColorDark = '121318';

const _androidColor = '@color/nimvello_launch_background';

/// `res/values[-night]/nimvello_colors.xml`. A file of its own, because the
/// app may already have a `colors.xml`.
const androidLaunchColorsFile = 'nimvello_colors.xml';

/// Whether [xml], a file of a `res/values` folder, defines the launch color,
/// which a second definition would break the build with.
bool definesAndroidLaunchColor(String xml) =>
    xml.contains('name="nimvello_launch_background"');

String androidLaunchColors(String hex) =>
    '''<?xml version="1.0" encoding="utf-8"?>
<resources>
    <!-- The scaffold background of lib/resources/theme/app_theme.dart. -->
    <color name="nimvello_launch_background">#$hex</color>
</resources>
''';

/// `res/drawable[-v21]/launch_background.xml`.
String? androidLaunchBackground(String xml) => _replaceOnce(
  xml,
  RegExp(
    r'<item android:drawable="(@android:color/white|\?android:colorBackground)" />',
  ),
  '<item android:drawable="$_androidColor" />',
);

/// `res/values[-night]/styles.xml`: the window behind Flutter until it draws.
String? androidStyles(String xml) => _replaceOnce(
  xml,
  '<item name="android:windowBackground">?android:colorBackground</item>',
  '<item name="android:windowBackground">$_androidColor</item>',
);

/// `res/values[-night]-v31/styles.xml`, made from the edited [styles]: Android
/// 12 draws its own splash screen and reads its color from here.
String? androidStylesV31(String styles) => _replaceOnce(
  styles,
  '<item name="android:windowBackground">@drawable/launch_background</item>',
  '<item name="android:windowBackground">@drawable/launch_background</item>\n'
      '        <item name="android:windowSplashScreenBackground">'
      '$_androidColor</item>',
);

/// `ios/Runner/Base.lproj/LaunchScreen.storyboard`, pointed at the color set
/// of [iosLaunchColorSet].
String? iosLaunchStoryboard(String xml) {
  const white =
      '<color key="backgroundColor" red="1" green="1" blue="1" alpha="1" '
      'colorSpace="custom" customColorSpace="sRGB"/>';
  if (!xml.contains(white) ||
      !xml.contains('</dependencies>') ||
      !xml.contains('</resources>')) {
    return null;
  }
  return xml
      .replaceFirst(
        white,
        '<color key="backgroundColor" name="LaunchBackground"/>',
      )
      .replaceFirst(
        '</dependencies>',
        '    <capability name="Named colors" minToolsVersion="9.0"/>\n'
            '    </dependencies>',
      )
      .replaceFirst(
        '</resources>',
        '    <namedColor name="LaunchBackground">\n'
            '            <color ${_storyboardColor(launchColorLight)} '
            'alpha="1" colorSpace="custom" customColorSpace="sRGB"/>\n'
            '        </namedColor>\n'
            '    </resources>',
      );
}

String _storyboardColor(String hex) {
  final [red, green, blue] = _channels(hex);
  String part(int value) => (value / 255).toStringAsFixed(4);
  return 'red="${part(red)}" green="${part(green)}" blue="${part(blue)}"';
}

List<int> _channels(String hex) => [
  for (var i = 0; i < 6; i += 2) int.parse(hex.substring(i, i + 2), radix: 16),
];

/// `Assets.xcassets/LaunchBackground.colorset/Contents.json`.
String iosLaunchColorSet() {
  String color(String hex) {
    final [red, green, blue] = [
      for (final value in _channels(hex))
        '0x${value.toRadixString(16).padLeft(2, '0').toUpperCase()}',
    ];
    return '''
      "color" : {
        "color-space" : "srgb",
        "components" : {
          "alpha" : "1.000",
          "blue" : "$blue",
          "green" : "$green",
          "red" : "$red"
        }
      },
      "idiom" : "universal"''';
  }

  return '''
{
  "colors" : [
    {
${color(launchColorLight)}
    },
    {
      "appearances" : [
        {
          "appearance" : "luminosity",
          "value" : "dark"
        }
      ],
${color(launchColorDark)}
    }
  ],
  "info" : {
    "author" : "xcode",
    "version" : 1
  }
}
''';
}

/// `web/index.html`: the page's background while the engine loads.
String? webLaunchBackground(String html) =>
    _replaceOnce(html, '</head>', '''  <style>
    body { background: #$launchColorLight; }
    @media (prefers-color-scheme: dark) {
      body { background: #$launchColorDark; }
    }
  </style>
</head>''');

String? _replaceOnce(String text, Pattern from, String to) =>
    from.allMatches(text).length == 1 ? text.replaceFirst(from, to) : null;
