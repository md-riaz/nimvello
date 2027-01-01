import 'package:get/get.dart';
import 'package:nimvello_core/nimvello_core.dart';

import 'media_picker.dart';
import 'media_service.dart';

/// Registers the app's [MediaPicker], which [NimvelloMedia.picker] returns.
///
/// ```dart
/// await Nimvello.boot(config: myConfig, plugins: [NimvelloMediaPlugin()]);
/// ```
class NimvelloMediaPlugin extends NimvelloPlugin {
  NimvelloMediaPlugin({this.picker});

  /// What [NimvelloMedia.picker] returns. Defaults to a [MediaService].
  final MediaPicker? picker;

  @override
  String get name => 'nimvello_media';

  @override
  Future<void> register(NimvelloContext context) async =>
      context.put<MediaPicker>(picker ?? MediaService());
}

/// Package-level facade for the picker [NimvelloMediaPlugin] registers.
class NimvelloMedia {
  const NimvelloMedia._();

  static MediaPicker get picker => Get.find<MediaPicker>();
}
