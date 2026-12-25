import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:get/get.dart';
import 'package:image_picker/image_picker.dart';

import 'attachment.dart';

/// GetxService that wraps platform file and image pickers.
///
/// Construct this service directly or access it through `Nimvello.media` after
/// booting the Nimvello umbrella.
///
/// Usage:
/// ```dart
/// final photo  = await Nimvello.media.pickImage();
/// final shot   = await Nimvello.media.pickImage(source: ImageSource.camera);
/// final photos = await Nimvello.media.pickMultiImage();
/// final doc    = await Nimvello.media.pickFile(allowedExtensions: ['pdf','docx']);
/// final files  = await Nimvello.media.pickFiles();
/// ```
///
/// Use `AttachmentsMixin` in your controller for reactive attachment
/// state and upload progress. The app presents the picker UI.
class MediaService extends GetxService {
  /// When `true`, platform errors (permission denied, channel failure) are
  /// rethrown so callers can react, while a user cancel still returns `null`/`[]`
  /// (the pickers return null on cancel rather than throwing). Off by default to
  /// preserve the fire-and-forget picking flow.
  final bool rethrowErrors;

  MediaService({this.rethrowErrors = false});

  final _img = ImagePicker();

  /// Pick a single image from [source].
  ///
  /// Returns `null` if the user cancels or a platform error occurs.
  Future<MediaAttachment?> pickImage({
    ImageSource source = ImageSource.gallery,
    int imageQuality = 85,
    double? maxWidth,
    double? maxHeight,
  }) async {
    try {
      final file = await _img.pickImage(
        source: source,
        imageQuality: imageQuality,
        maxWidth: maxWidth,
        maxHeight: maxHeight,
      );
      if (file == null) return null;
      return await _image(file);
    } catch (_) {
      if (rethrowErrors) rethrow;
      return null;
    }
  }

  /// Pick multiple images from the gallery.
  Future<List<MediaAttachment>> pickMultiImage({
    int imageQuality = 85,
    double? maxWidth,
    double? maxHeight,
  }) async {
    try {
      final files = await _img.pickMultiImage(
        imageQuality: imageQuality,
        maxWidth: maxWidth,
        maxHeight: maxHeight,
      );
      return await Future.wait(files.map(_image));
    } catch (_) {
      if (rethrowErrors) rethrow;
      return [];
    }
  }

  /// Pick a single arbitrary file.
  ///
  /// Pass [allowedExtensions] (without leading dot, e.g. `['pdf','docx']`)
  /// to restrict file types.
  Future<MediaAttachment?> pickFile({
    List<String>? allowedExtensions,
    FileType type = FileType.any,
  }) async {
    try {
      final f = await FilePicker.pickFile(
        type: allowedExtensions != null ? FileType.custom : type,
        allowedExtensions: allowedExtensions,
      );
      if (f == null) return null;
      return await _file(f);
    } catch (_) {
      if (rethrowErrors) rethrow;
      return null;
    }
  }

  /// Pick multiple arbitrary files.
  Future<List<MediaAttachment>> pickFiles({
    List<String>? allowedExtensions,
    FileType type = FileType.any,
  }) async {
    try {
      final files = await FilePicker.pickFiles(
        type: allowedExtensions != null ? FileType.custom : type,
        allowedExtensions: allowedExtensions,
      );
      return await Future.wait(files.map(_file));
    } catch (_) {
      if (rethrowErrors) rethrow;
      return [];
    }
  }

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
