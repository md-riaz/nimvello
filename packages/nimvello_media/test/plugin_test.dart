import 'package:flutter_test/flutter_test.dart';
import 'package:nimvello/nimvello.dart';
import 'package:nimvello/testing.dart';
import 'package:nimvello_media/nimvello_media.dart';
import 'package:nimvello_media/testing.dart';

void main() {
  tearDown(Nimvello.reset);

  Future<void> bootAgain(List<NimvelloPlugin> plugins) => Nimvello.boot(
    config: Nimvello.config,
    storage: FakeStorage(),
    plugins: plugins,
    deferStartup: false,
  );

  test('the plugin registers the platform pickers by default', () async {
    await Nimvello.testBoot(plugins: [NimvelloMediaPlugin()]);

    expect(NimvelloMedia.picker, isA<MediaService>());
  });

  test('a fake picker answers for the app', () async {
    final picker = FakeMediaPicker(
      picks: [MediaAttachment.local(path: '/a.pdf', name: 'a.pdf')],
    );
    await Nimvello.testBoot(plugins: [picker]);

    expect(NimvelloMedia.picker, same(picker));
    expect((await NimvelloMedia.picker.pickFile())?.name, 'a.pdf');
  });

  test('a later boot replaces the picker', () async {
    await Nimvello.testBoot(plugins: [FakeMediaPicker()]);
    final next = FakeMediaPicker();

    await bootAgain([NimvelloMediaPlugin(picker: next)]);

    expect(NimvelloMedia.picker, same(next));
  });

  test('a failed boot takes the picker out again', () async {
    await Nimvello.testBoot();

    await expectLater(
      bootAgain([NimvelloMediaPlugin(), _FailingPlugin()]),
      throwsStateError,
    );

    expect(Get.isRegistered<MediaPicker>(), isFalse);
  });

  test('reset removes the picker', () async {
    await Nimvello.testBoot(plugins: [NimvelloMediaPlugin()]);

    await Nimvello.reset();

    expect(Get.isRegistered<MediaPicker>(), isFalse);
  });
}

class _FailingPlugin extends NimvelloPlugin {
  @override
  String get name => 'failing';

  @override
  Future<void> register(NimvelloContext context) async =>
      throw StateError('no');
}
