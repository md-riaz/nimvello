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
  Future<void> register(NimvelloContext context) =>
      registerMediaPicker(context, picker ?? MediaService());
}

/// Makes [picker] the app's, also when an earlier boot registered another.
Future<void> registerMediaPicker(
  NimvelloContext context,
  MediaPicker picker,
) async {
  // put() keeps the instance of an earlier boot.
  if (context.isRegistered<MediaPicker>()) {
    await Get.delete<MediaPicker>(force: true);
  }
  context.put<MediaPicker>(picker);
}

/// Package-level facade for the picker [NimvelloMediaPlugin] registers.
class NimvelloMedia {
  const NimvelloMedia._();

  static MediaPicker get picker => Get.find<MediaPicker>();
}
