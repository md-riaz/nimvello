import 'package:flutter_test/flutter_test.dart';
import 'package:nimvello_media/nimvello_media.dart';
import 'package:nimvello_media/testing.dart';

void main() {
  final file = MediaAttachment.local(path: '/a.txt', name: 'a.txt');

  test('the picker fake answers, cancels, fails and records', () async {
    final picker = FakeMediaPicker(picks: [file]);

    expect(await picker.pickImage(source: ImageSource.camera), file);
    expect(await picker.pickFiles(allowedExtensions: ['txt']), [file]);
    picker.picks = [];
    expect(await picker.pickFile(), isNull);
    expect(await picker.pickMultiImage(), isEmpty);
    picker.failure = const MediaPickerException('denied');
    await expectLater(picker.pickFile(), throwsA(picker.failure));

    expect(picker.requests, hasLength(5));
    expect(picker.requests.first.source, ImageSource.camera);
    expect(picker.requests[1].allowedExtensions, ['txt']);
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
