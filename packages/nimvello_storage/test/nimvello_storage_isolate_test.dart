@TestOn('vm')
library;

import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';
import 'package:nimvello_storage/nimvello_storage.dart';

void main() {
  test(
    'reload sees background writes in the existing preference store',
    () async {
      final directory = await Directory.systemTemp.createTemp('nimvello_prefs');
      addTearDown(() => directory.delete(recursive: true));
      final path = '${directory.path}/preferences.json';
      await File(path).writeAsString('{"flutter.version":"old"}');
      final previousStore = SharedPreferencesStorePlatform.instance;
      addTearDown(
        () => SharedPreferencesStorePlatform.instance = previousStore,
      );
      SharedPreferencesStorePlatform.instance = _FilePreferencesStore(path);
      final foreground = await StorageService.initialize();
      expect(foreground.get<String>('version'), 'old');
      await foreground.set('enabled', true);

      final workerSawEnabled = await Isolate.run(() => _runWorker(path));

      expect(workerSawEnabled, isTrue);
      expect(foreground.get<String>('version'), 'old');
      expect(foreground.getJson('update'), isNull);
      await foreground.reload();
      expect(foreground.get<String>('version'), 'new');
      expect(foreground.getJson('update'), {'available': true});
    },
  );
}

Future<bool?> _runWorker(String path) async {
  SharedPreferencesStorePlatform.instance = _FilePreferencesStore(path);
  final background = await StorageService.initialize();
  final enabled = background.get<bool>('enabled');
  await background.set('version', 'new');
  await background.setJson('update', {'available': true});
  return enabled;
}

// Each isolate has its own Dart cache and talks to the same backing file.
class _FilePreferencesStore extends SharedPreferencesStorePlatform {
  _FilePreferencesStore(String path) : _file = File(path);

  final File _file;

  @override
  Future<Map<String, Object>> getAll() async =>
      (jsonDecode(await _file.readAsString()) as Map).cast<String, Object>();

  @override
  Future<bool> setValue(String valueType, String key, Object value) async {
    final preferences = await getAll();
    preferences[key] = value;
    await _file.writeAsString(jsonEncode(preferences));
    return true;
  }

  @override
  Future<bool> clear() => throw UnsupportedError('clear');

  @override
  Future<bool> remove(String key) => throw UnsupportedError('remove');
}
