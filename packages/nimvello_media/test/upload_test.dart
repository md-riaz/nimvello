import 'dart:async';

import 'package:file_picker_platform_interface/file_picker_platform_interface.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker_platform_interface/image_picker_platform_interface.dart';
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
    unawaited(controller.uploadAttachment(controller.attachments.single.id));
    final expectation = expectLater(
      controller.uploadAll(),
      throwsA(
        isA<MediaUploadException>().having(
          (e) => e.failed,
          'failed',
          hasLength(1),
        ),
      ),
    );
    adapter.release.completeError(Exception('no'));
    await expectation;
  });

  test('a picked file without a path keeps its bytes', () async {
    final previous = FilePickerPlatform.instance;
    FilePickerPlatform.instance = _WebPicker();
    addTearDown(() => FilePickerPlatform.instance = previous);
    final service = MediaService();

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

  test('file dialogs lock their parent window on Windows', () async {
    final previous = FilePickerPlatform.instance;
    final picker = _WebPicker();
    FilePickerPlatform.instance = picker;
    addTearDown(() => FilePickerPlatform.instance = previous);

    await MediaService().pickFile();
    await MediaService().pickFiles();

    expect(picker.windowsLocks, [true, true]);
  });

  test('a failed pick throws and a cancelled one does not', () async {
    final previous = FilePickerPlatform.instance;
    addTearDown(() => FilePickerPlatform.instance = previous);
    final MediaPicker picker = MediaService();

    FilePickerPlatform.instance = _WebPicker(cancels: true);
    expect(await picker.pickFile(), isNull);
    expect(await picker.pickFiles(), isEmpty);

    FilePickerPlatform.instance = _WebPicker(
      error: PlatformException(code: 'unknown_activity'),
    );
    final failed = throwsA(
      isA<MediaPickerException>().having(
        (e) => e.cause,
        'cause',
        isA<PlatformException>(),
      ),
    );
    await expectLater(picker.pickFile(), failed);
    await expectLater(picker.pickFiles(), failed);
  });

  test('a failed image pick throws and a cancelled one does not', () async {
    final previous = ImagePickerPlatform.instance;
    addTearDown(() => ImagePickerPlatform.instance = previous);
    final MediaPicker picker = MediaService();

    ImagePickerPlatform.instance = _NoImages();
    expect(await picker.pickImage(), isNull);
    expect(await picker.pickMultiImage(), isEmpty);

    ImagePickerPlatform.instance = _NoImages(
      error: PlatformException(code: 'no_available_camera'),
    );
    final failed = throwsA(
      allOf(
        isA<MediaPickerException>().having(
          (e) => e.cause,
          'cause',
          isA<PlatformException>(),
        ),
        isNot(isA<MediaPermissionDeniedException>()),
      ),
    );
    await expectLater(picker.pickImage(source: ImageSource.camera), failed);
    await expectLater(picker.pickMultiImage(), failed);
  });

  test('denied access to the camera or the photos has its own case', () async {
    final previous = ImagePickerPlatform.instance;
    addTearDown(() => ImagePickerPlatform.instance = previous);
    final MediaPicker picker = MediaService();

    for (final code in [
      'camera_access_denied',
      'camera_access_restricted',
      'photo_access_denied',
      'photo_access_restricted',
    ]) {
      ImagePickerPlatform.instance = _NoImages(
        error: PlatformException(code: code),
      );
      final denied = throwsA(
        isA<MediaPermissionDeniedException>().having(
          (e) => (e.cause as PlatformException).code,
          'code',
          code,
        ),
      );
      await expectLater(picker.pickImage(), denied);
      await expectLater(picker.pickMultiImage(), denied);
    }
  });
}

class _NoImages extends ImagePickerPlatform {
  _NoImages({this.error});

  final Exception? error;

  @override
  Future<XFile?> getImageFromSource({
    required ImageSource source,
    ImagePickerOptions options = const ImagePickerOptions(),
  }) async {
    if (error case final error?) throw error;
    return null;
  }

  @override
  Future<List<XFile>> getMultiImageWithOptions({
    MultiImagePickerOptions options = const MultiImagePickerOptions(),
  }) async {
    if (error case final error?) throw error;
    return [];
  }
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
  _WebPicker({this.cancels = false, this.error});

  final bool cancels;
  final Exception? error;

  /// `lockParentWindow` of every pick, oldest first.
  final windowsLocks = <bool>[];

  T _answer<T>(T value) {
    if (error case final error?) throw error;
    return value;
  }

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
  }) async {
    windowsLocks.add(windowsOptions.lockParentWindow);
    return _answer(cancels ? null : _BlobFile());
  }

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
  }) async {
    windowsLocks.add(windowsOptions.lockParentWindow);
    return _answer([if (!cancels) _BlobFile()]);
  }
}
