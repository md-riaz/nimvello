// Runs on the computer while the test runs on the emulator. The test can't
// reach anything while it is offline, so it asks beforehand:
//
//   POST http://10.0.2.2:9000/offline?seconds=30
import 'dart:async';
import 'dart:io';

Future<void> main() async {
  final server = await HttpServer.bind(InternetAddress.anyIPv4, 9000);
  await for (final request in server) {
    final seconds = int.parse(request.uri.queryParameters['seconds'] ?? '30');
    await request.response.close();
    // Leaves the test time for its last requests.
    await Future<void>.delayed(const Duration(seconds: 5));
    await _airplaneMode(true);
    Timer(Duration(seconds: seconds), () => _airplaneMode(false));
  }
}

Future<void> _airplaneMode(bool on) async {
  final result = await Process.run('adb', [
    ...['shell', 'cmd', 'connectivity', 'airplane-mode'],
    on ? 'enable' : 'disable',
  ]);
  stdout.writeln('airplane mode ${on ? 'on' : 'off'}: exit ${result.exitCode}');
}
