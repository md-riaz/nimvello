import 'package:analysis_server_plugin/plugin.dart';
import 'package:analysis_server_plugin/registry.dart';

import 'src/rules/ever_in_widget_build.dart';
import 'src/rules/hardcoded_spacing.dart';
import 'src/rules/hardcoded_ui_color.dart';
import 'src/rules/obx_missing_reactive_read.dart';
import 'src/rules/obx_with_no_reads.dart';
import 'src/rules/rx_in_build_without_obx.dart';

final plugin = _NimvelloLints();

class _NimvelloLints extends Plugin {
  @override
  String get name => 'nimvello_lints';

  @override
  void register(PluginRegistry registry) {
    registry
      ..registerWarningRule(ObxMissingReactiveRead())
      ..registerWarningRule(ObxWithNoReads())
      ..registerWarningRule(EverInWidgetBuild())
      ..registerWarningRule(RxInBuildWithoutObx())
      ..registerWarningRule(HardcodedUiColor())
      ..registerWarningRule(HardcodedSpacing());
  }
}
