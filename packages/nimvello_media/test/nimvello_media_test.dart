import 'package:flutter_test/flutter_test.dart';
import 'package:nimvello_media/nimvello_media.dart';

class _Attachments with NimvelloAttachmentsMixin {
  @override
  NimvelloUploadAdapter get uploadAdapter =>
      const NimvelloMockUploadAdapter(totalDelayMs: 0);

  @override
  Future<List<NimvelloAttachment>?> presentAttachmentPicker(
    NimvelloPickerConfig config,
  ) async => [
    NimvelloAttachment.local(path: '/tmp/example.pdf', name: 'example.pdf'),
  ];
}

void main() {
  test('barrel exports the picker option types', () {
    final Future<NimvelloAttachment?> Function({ImageSource source}) pickImage =
        NimvelloMediaService().pickImage;
    final Future<NimvelloAttachment?> Function({FileType type}) pickFile =
        NimvelloMediaService().pickFile;
    expect(pickImage, isNotNull);
    expect(pickFile, isNotNull);
  });

  test(
    'standalone media can pick and upload through app-provided hooks',
    () async {
      final controller = _Attachments();
      await controller.showAttachmentPicker(
        const NimvelloPickerConfig(uploadImmediately: true),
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
