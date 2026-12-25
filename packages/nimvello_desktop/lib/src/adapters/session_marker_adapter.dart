import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

import '../ports.dart';

/// [SessionMarkerPort] over one small file.
///
/// Each write goes to a temporary file that then replaces the marker, so a
/// process that dies mid-write leaves the previous marker intact.
class FileSessionMarkerAdapter implements SessionMarkerPort {
  /// [file] is resolved once, on first use.
  FileSessionMarkerAdapter(Future<File> Function() file) : _resolve = file;

  /// Keeps the marker in the app's private data directory. [appId] is part of
  /// the file name, because two variants of an app can share that directory.
  FileSessionMarkerAdapter.applicationSupport({required String appId})
    : _resolve = (() async {
        final directory = await getApplicationSupportDirectory();
        final name = appId.replaceAll(RegExp('[^A-Za-z0-9._-]'), '_');
        return File(
          '${directory.path}${Platform.pathSeparator}'
          'nimvello_desktop_session.$name.json',
        );
      });

  final Future<File> Function() _resolve;
  late final Future<File> _file = _resolve();

  /// The path of the marker file, for `WindowsSessionEndAdapter`.
  Future<String> get path async => (await _file).path;

  @override
  Future<String?> read() async {
    final file = await _file;
    if (!file.existsSync()) return null;
    return utf8.decode(await file.readAsBytes(), allowMalformed: true);
  }

  @override
  Future<void> write(String marker) async {
    final file = await _file;
    await file.parent.create(recursive: true);
    final temporary = File('${file.path}.tmp');
    await temporary.writeAsString(marker, flush: true);
    await temporary.rename(file.path);
  }
}
