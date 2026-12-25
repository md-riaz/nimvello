import 'dart:async';
import 'dart:typed_data';

import 'package:file_picker_platform_interface/file_picker_platform_interface.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nimvello_media/nimvello_media.dart';

void main() {
  test('uploadAll waits for uploads that are already running', () async {
    final adapter = _HeldAdapter();
    final controller = _Controller(adapter);
    controller.addAttachment(
      MediaAttachment.local(path: '/a.txt', name: 'a.txt'),
    );
    final id = controller.attachments.single.id;
    final single = controller.uploadAttachment(id);
    var finished = false;
    final all = controller.uploadAll().then((_) => finished = true);
    await Future<void>.delayed(Duration.zero);
    expect(finished, isFalse);
    adapter.release.complete();
    await Future.wait([single, all]);
    expect(controller.attachments.single.status, AttachmentStatus.done);
  });

  test('uploadAll reports a running upload that fails', () async {
    final adapter = _HeldAdapter();
    final controller = _Controller(adapter);
    controller.addAttachment(
      MediaAttachment.local(path: '/a.txt', name: 'a.txt'),
    );
    unawaited(
      controller.uploadAttachment(controller.attachments.single.id),
    );
    final expectation = expectLater(controller.uploadAll(), throwsStateError);
    adapter.release.completeError(Exception('no'));
    await expectation;
  });

  test('a picked file without a path keeps its bytes', () async {
    final previous = FilePickerPlatform.instance;
    FilePickerPlatform.instance = _WebPicker();
    addTearDown(() => FilePickerPlatform.instance = previous);
    final service = MediaService(rethrowErrors: true);

    final one = await service.pickFile();
    final many = await service.pickFiles();

    for (final attachment in [one!, ...many]) {
      expect(attachment.name, 'a.txt');
      expect(attachment.localPath, isNull);
      expect(attachment.bytes, [1, 2, 3]);
      expect(attachment.sizeBytes, 3);
      expect(attachment.mimeType, 'text/plain');
    }
    expect(many, hasLength(1));
  });
}

class _Controller with AttachmentsMixin {
  _Controller(this.uploadAdapter);

  @override
  final UploadAdapter uploadAdapter;

  @override
  Future<List<MediaAttachment>?> presentAttachmentPicker(
    PickerConfig config,
  ) async => null;
}

class _HeldAdapter implements UploadAdapter {
  final release = Completer<void>();

  @override
  Future<UploadResult> upload(
    MediaAttachment attachment, {
    void Function(double progress)? onProgress,
  }) async {
    await release.future;
    return const UploadResult(url: 'https://example.invalid/a.txt');
  }
}

base class _BlobFile extends PlatformFile {
  @override
  String get name => 'a.txt';
  @override
  Uri get uri => Uri.parse('blob:https://app.invalid/1');
  @override
  Future<Uint8List> readAsBytes() async => Uint8List.fromList([1, 2, 3]);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _WebPicker extends FilePickerPlatform {
  @override
  Future<PlatformFile?> pickFile({
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Function(FilePickerStatus)? onFileLoading,
    int compressionQuality = 0,
    AndroidOptions androidOptions = const AndroidOptions(),
    DarwinOptions darwinOptions = const DarwinOptions(),
    WindowsOptions windowsOptions = const WindowsOptions(),
    LinuxOptions linuxOptions = const LinuxOptions(),
    WebOptions webOptions = const WebOptions(),
  }) async => _BlobFile();

  @override
  Future<List<PlatformFile>> pickFiles({
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Function(FilePickerStatus)? onFileLoading,
    int compressionQuality = 0,
    AndroidOptions androidOptions = const AndroidOptions(),
    DarwinOptions darwinOptions = const DarwinOptions(),
    WindowsOptions windowsOptions = const WindowsOptions(),
    LinuxOptions linuxOptions = const LinuxOptions(),
    WebOptions webOptions = const WebOptions(),
  }) async => [_BlobFile()];
}
