import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';

import 'analyze_fixture.dart';

/// Analyzes [source] as the `lib/main.dart` of an app whose `get` package is a
/// stub.
Future<List<FixtureDiagnostic>> analyzeWithGet(String source) async {
  final workspace = Directory.systemTemp.createTempSync('nimvello_lints_test_');
  addTearDown(() {
    if (workspace.existsSync()) workspace.deleteSync(recursive: true);
  });

  final app = Directory.fromUri(workspace.uri.resolve('app/'))..createSync();
  final appLib = Directory.fromUri(app.uri.resolve('lib/'))..createSync();
  final getPackage = Directory.fromUri(workspace.uri.resolve('get/'))
    ..createSync();
  final getLib = Directory.fromUri(getPackage.uri.resolve('lib/'))
    ..createSync();

  File.fromUri(app.uri.resolve('pubspec.yaml')).writeAsStringSync('''
name: app
environment:
  sdk: ^3.14.0
dependencies:
  get:
    path: ../get
''');

  File.fromUri(getPackage.uri.resolve('pubspec.yaml')).writeAsStringSync('''
name: get
environment:
  sdk: ^3.14.0
''');

  File.fromUri(getLib.uri.resolve('get.dart')).writeAsStringSync('''
library get;

import 'dart:collection';

class GetListenable<T> {
  GetListenable(this.value);
  T value;
}

class Rx<T> extends GetListenable<T> {
  Rx(super.value);
}

class RxInt extends Rx<int> {
  RxInt(super.value);
  int call() => value;
  int operator +(int other) => value + other;
  int operator -() => -value;
  @override
  bool operator ==(Object other) => value == other;
  @override
  int get hashCode => value.hashCode;
}

class RxList<E> extends ListBase<E> implements Rx<List<E>> {
  RxList(this.value);

  @override
  List<E> value;

  @override
  int get length => value.length;

  @override
  set length(int newLength) => value.length = newLength;

  @override
  E operator [](int index) => value[index];

  @override
  void operator []=(int index, E element) => value[index] = element;
}

void ever<T>(GetListenable<T> listenable, void Function(T value) callback) {}
void once<T>(GetListenable<T> listenable, void Function(T value) callback) {}

class GetxController {}
class GetxService {}
class SuperController<T> extends GetxController {}
mixin GetLifeCycleMixin {}

extension IntObs on int {
  RxInt get obs => RxInt(this);
}

extension ListObs<E> on List<E> {
  RxList<E> get obs => RxList<E>(this);
}
''');

  final nimvelloLib = Directory.fromUri(workspace.uri.resolve('nimvello/lib/'))
    ..createSync(recursive: true);
  File.fromUri(nimvelloLib.uri.resolve('nimvello.dart')).writeAsStringSync('''
export 'package:nimvello_core/nimvello_core.dart';

abstract interface class NimvelloTheme {
  Object get mode;
}
''');
  final coreLib = Directory.fromUri(workspace.uri.resolve('nimvello_core/lib/'))
    ..createSync(recursive: true);
  File.fromUri(coreLib.uri.resolve('nimvello_core.dart')).writeAsStringSync('''
abstract interface class PermissionService {
  bool can(String permission);
}
''');

  final packageConfigDir = Directory.fromUri(app.uri.resolve('.dart_tool/'))
    ..createSync();
  File.fromUri(packageConfigDir.uri.resolve('package_config.json'))
      .writeAsStringSync(
        jsonEncode({
          'configVersion': 2,
          'packages': [
            {
              'name': 'app',
              'rootUri': app.uri.toString(),
              'packageUri': 'lib/',
              'languageVersion': '3.11',
            },
            {
              'name': 'get',
              'rootUri': getPackage.uri.toString(),
              'packageUri': 'lib/',
              'languageVersion': '3.11',
            },
            {
              'name': 'nimvello',
              'rootUri': workspace.uri.resolve('nimvello/').toString(),
              'packageUri': 'lib/',
              'languageVersion': '3.11',
            },
            {
              'name': 'nimvello_core',
              'rootUri': workspace.uri.resolve('nimvello_core/').toString(),
              'packageUri': 'lib/',
              'languageVersion': '3.11',
            },
          ],
        }),
      );

  File.fromUri(appLib.uri.resolve('main.dart')).writeAsStringSync(source);
  return analyzeFixture(app);
}
