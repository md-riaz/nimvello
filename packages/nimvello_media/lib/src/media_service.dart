import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show PlatformException;
import 'package:get/get.dart';
import 'package:image_picker/image_picker.dart';

import 'attachment.dart';
import 'media_exceptions.dart';
import 'media_picker.dart';

/// The [MediaPicker] of the platform's file and image pickers.
///
/// Construct this service directly, or access it through `NimvelloMedia.picker`
/// in an app that boots with `NimvelloMediaPlugin`.
///
/// Usage:
/// ```dart
/// final photo  = await NimvelloMedia.picker.pickImage();
/// final shot   = await NimvelloMedia.picker.pickImage(source: ImageSource.camera);
/// final photos = await NimvelloMedia.picker.pickMultiImage();
/// final doc    = await NimvelloMedia.picker.pickFile(allowedExtensions: ['pdf','docx']);
/// final files  = await NimvelloMedia.picker.pickFiles();
/// ```
///
/// Use `AttachmentsMixin` in your controller for reactive attachment
/// state and upload progress. The app presents the picker UI.
class MediaService extends GetxService implements MediaPicker {
  final _img = ImagePicker();

  // Owned by the window in front, normally the app window, so the dialog opens
  // above it even when it is kept on top. Without this it has no owner.
  static const _windowsOptions = WindowsOptions(lockParentWindow: true);

  @override
  Future<MediaAttachment?> pickImage({
    ImageSource source = ImageSource.gallery,
    int imageQuality = 85,
    double? maxWidth,
    double? maxHeight,
  }) => _guard(() async {
    final file = await _img.pickImage(
      source: source,
      imageQuality: imageQuality,
      maxWidth: maxWidth,
      maxHeight: maxHeight,
    );
    if (file == null) return null;
    return await _image(file);
  });

  @override
  Future<List<MediaAttachment>> pickMultiImage({
    int imageQuality = 85,
    double? maxWidth,
    double? maxHeight,
  }) => _guard(() async {
    final files = await _img.pickMultiImage(
      imageQuality: imageQuality,
      maxWidth: maxWidth,
      maxHeight: maxHeight,
    );
    return await Future.wait(files.map(_image));
  });

  @override
  Future<MediaAttachment?> pickFile({
    List<String>? allowedExtensions,
    FileType type = FileType.any,
  }) => _guard(() async {
    final f = await FilePicker.pickFile(
      type: allowedExtensions != null ? FileType.custom : type,
      allowedExtensions: allowedExtensions,
      windowsOptions: _windowsOptions,
    );
    if (f == null) return null;
    return await _file(f);
  });

  @override
  Future<List<MediaAttachment>> pickFiles({
    List<String>? allowedExtensions,
    FileType type = FileType.any,
  }) => _guard(() async {
    final files = await FilePicker.pickFiles(
      type: allowedExtensions != null ? FileType.custom : type,
      allowedExtensions: allowedExtensions,
      windowsOptions: _windowsOptions,
    );
    return await Future.wait(files.map(_file));
  });

  Future<T> _guard<T>(Future<T> Function() pick) async {
    try {
      return await pick();
    } catch (error, stackTrace) {
      final denied =
          error is PlatformException && _deniedCodes.contains(error.code);
      Error.throwWithStackTrace(
        denied
            ? MediaPermissionDeniedException(error)
            : MediaPickerException(error),
        stackTrace,
      );
    }
  }

  // The codes of image_picker. The file pickers ask for no permission.
  static const _deniedCodes = {
    'camera_access_denied',
    'camera_access_restricted',
    'photo_access_denied',
    'photo_access_restricted',
  };

  // A web "path" is a blob URL that cannot be read as a file.
  Future<MediaAttachment> _image(XFile file) async => kIsWeb
      ? MediaAttachment.memory(
          bytes: await file.readAsBytes(),
          name: file.name,
          mimeType: file.mimeType,
        )
      : MediaAttachment.local(
          path: file.path,
          name: file.name,
          mimeType: file.mimeType,
          sizeBytes: await file.length(),
        );

  Future<MediaAttachment> _file(PlatformFile file) async {
    final path = kIsWeb ? null : file.path;
    return path == null
        ? MediaAttachment.memory(
            bytes: await file.readAsBytes(),
            name: file.name,
          )
        : MediaAttachment.local(
            path: path,
            name: file.name,
            sizeBytes: await file.length(),
          );
  }
}
