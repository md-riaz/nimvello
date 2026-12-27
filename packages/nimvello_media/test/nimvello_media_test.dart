import 'package:flutter_test/flutter_test.dart';
import 'package:nimvello_media/nimvello_media.dart';
import 'package:nimvello_media/testing.dart';

class _Attachments with AttachmentsMixin {
  @override
  final UploadAdapter uploadAdapter = FakeUploadAdapter();

  @override
  Future<List<MediaAttachment>?> presentAttachmentPicker(
    PickerConfig config,
  ) async => [
    MediaAttachment.local(path: '/tmp/example.pdf', name: 'example.pdf'),
  ];
}

void main() {
  test('barrel exports the picker option types', () {
    final Future<MediaAttachment?> Function({ImageSource source}) pickImage =
        MediaService().pickImage;
    final Future<MediaAttachment?> Function({FileType type}) pickFile =
        MediaService().pickFile;
    expect(pickImage, isNotNull);
    expect(pickFile, isNotNull);
  });

  test(
    'standalone media can pick and upload through app-provided hooks',
    () async {
      final controller = _Attachments();
      await controller.showAttachmentPicker(
        const PickerConfig(uploadImmediately: true),
      );

      final attachment = controller.attachments.single;
      expect(attachment.isPdf, isTrue);
      expect(attachment.status, AttachmentStatus.done);
      expect(attachment.progress, 1);
      expect(controller.uploadedUrls.single, endsWith('/example.pdf'));
      expect(controller.mediaIds, hasLength(1));
    },
  );
}
