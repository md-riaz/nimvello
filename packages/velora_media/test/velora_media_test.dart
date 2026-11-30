import 'package:flutter_test/flutter_test.dart';
import 'package:velora_media/velora_media.dart';

class _Attachments with VeloraAttachmentsMixin {
  @override
  VeloraUploadAdapter get uploadAdapter =>
      const VeloraMockUploadAdapter(totalDelayMs: 0);

  @override
  Future<List<VeloraAttachment>?> presentAttachmentPicker(
    VeloraPickerConfig config,
  ) async => [
    VeloraAttachment.local(path: '/tmp/example.pdf', name: 'example.pdf'),
  ];
}

void main() {
  test('barrel exports the picker option types', () {
    final Future<VeloraAttachment?> Function({ImageSource source}) pickImage =
        VeloraMediaService().pickImage;
    final Future<VeloraAttachment?> Function({FileType type}) pickFile =
        VeloraMediaService().pickFile;
    expect(pickImage, isNotNull);
    expect(pickFile, isNotNull);
  });

  test(
    'standalone media can pick and upload through app-provided hooks',
    () async {
      final controller = _Attachments();
      await controller.showAttachmentPicker(
        const VeloraPickerConfig(uploadImmediately: true),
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
