import 'package:get/get.dart';
import 'package:nimvello_core/nimvello_core.dart';

import 'realtime.dart';

/// Registers the app's [Realtime], which [NimvelloRealtime.realtime] returns.
///
/// ```dart
/// await Nimvello.boot(
///   config: config,
///   plugins: [NimvelloRealtimePlugin()],
/// );
/// ```
class NimvelloRealtimePlugin extends NimvelloPlugin {
  const NimvelloRealtimePlugin({this.realtime = const WebSocketRealtime()});

  /// Tests pass a `FakeRealtime`.
  final Realtime realtime;

  @override
  String get name => 'nimvello_realtime';

  @override
  Future<void> register(NimvelloContext context) async {
    context.put<Realtime>(realtime);
  }
}

/// Package-level facade for what [NimvelloRealtimePlugin] registers.
class NimvelloRealtime {
  const NimvelloRealtime._();

  static Realtime get realtime => Get.find<Realtime>();
}
