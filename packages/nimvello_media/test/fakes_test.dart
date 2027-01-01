import 'package:flutter_test/flutter_test.dart';
import 'package:nimvello_core/nimvello_core.dart';
import 'package:nimvello_media/nimvello_media.dart';
import 'package:nimvello_media/testing.dart';

void main() {
  final file = MediaAttachment.local(path: '/a.txt', name: 'a.txt');

  test('the picker fake answers, cancels, fails and records', () async {
    final picker = FakeMediaPicker(picks: [file]);

    final image = await picker.pickImage(source: ImageSource.camera);
    expect(image?.localPath, file.localPath);
    final files = await picker.pickFiles(allowedExtensions: ['txt']);
    expect(files.single.localPath, file.localPath);
    picker.picks = [];
    expect(await picker.pickFile(), isNull);
    expect(await picker.pickMultiImage(), isEmpty);
    picker.failure = const MediaPickerException('denied');
    await expectLater(picker.pickFile(), throwsA(picker.failure));

    expect(picker.requests, hasLength(5));
    expect(picker.requests.first.source, ImageSource.camera);
    expect(picker.requests[1].allowedExtensions, ['txt']);
    expect(picker.requests.map((r) => (r.isImage, r.isMultiple)), [
      (true, false),
      (false, true),
      (false, false),
      (true, true),
      (false, false),
    ]);
  });

  test('a failed upload keeps why it failed', () async {
    const offline = _Offline();
    final controller = _Controller(FakeMediaPicker(picks: [file]));
    controller.uploadAdapter.failure = offline;
    await controller.showAttachmentPicker();

    final thrown = await controller.uploadAll().then<Object?>(
      (_) => null,
      onError: (Object error) => error,
    );

    final failure = controller.attachments.single.failure;
    expect(failure, isA<NetworkFailure>());
    expect(failure?.cause, offline);
    expect(failure?.stackTrace, isNotNull);
    expect(NimvelloFailure.from(thrown!), same(failure));

    controller.uploadAdapter.failure = null;
    await controller.retryAttachment(controller.attachments.single.id);
    expect(controller.attachments.single.failure, isNull);
  });

  test('each pick of the fake is its own attachment', () async {
    final controller = _Controller(FakeMediaPicker(picks: [file]));

    await controller.showAttachmentPicker();
    await controller.showAttachmentPicker();
    await controller.uploadAll();

    final [first, second] = controller.attachments;
    expect(first.id, isNot(second.id));
    expect(first.status, AttachmentStatus.done);
    expect(second.status, AttachmentStatus.done);
    controller.removeAttachment(first.id);
    expect(controller.attachments, [second]);
  });

  test('the upload fake records what succeeds', () async {
    final adapter = FakeUploadAdapter(failure: Exception('offline'));
    await expectLater(adapter.upload(file), throwsException);
    expect(adapter.uploaded, isEmpty);

    adapter.failure = null;
    final result = await adapter.upload(file);

    expect(result.url, 'https://fake.invalid/a.txt');
    expect(result.mediaId, '1');
    expect(adapter.uploaded, [file]);
  });
}

class _Offline implements FailureSource {
  const _Offline();

  @override
  NimvelloFailure toFailure([StackTrace? stackTrace]) =>
      NetworkFailure(this, stackTrace);
}

class _Controller with AttachmentsMixin {
  _Controller(this.picker);

  final MediaPicker picker;

  @override
  final FakeUploadAdapter uploadAdapter = FakeUploadAdapter();

  @override
  Future<List<MediaAttachment>?> presentAttachmentPicker(PickerConfig config) =>
      picker.pickFiles();
}
