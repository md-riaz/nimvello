import 'package:flutter_test/flutter_test.dart';
import 'package:nimvello/nimvello.dart';
import 'package:nimvello/testing.dart';

void main() {
  tearDown(Nimvello.reset);

  test('boot and testBoot accept a replacement picker', () async {
    final picker = FakeMediaPicker(
      picks: [MediaAttachment.local(path: '/a.pdf', name: 'a.pdf')],
    );
    await Nimvello.testBoot(media: picker);

    expect(Nimvello.media, same(picker));
    final picked = await Nimvello.media.pickFile();
    expect(picked?.name, 'a.pdf');
  });

  test('a later boot replaces the picker', () async {
    await Nimvello.testBoot(media: FakeMediaPicker());
    final next = FakeMediaPicker();

    await Nimvello.boot(
      config: Nimvello.config,
      storage: FakeStorage(),
      media: next,
      deferStartup: false,
    );

    expect(Nimvello.media, same(next));
  });

  test('boot registers the platform pickers by default', () async {
    await Nimvello.testBoot();

    expect(Nimvello.media, isA<MediaService>());
  });
}
