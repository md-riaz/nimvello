import 'package:file_picker/file_picker.dart';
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
      return MediaAttachment.local(
        path: file.path,
        name: file.name,
        mimeType: file.mimeType,
        sizeBytes: await file.length(),
      );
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
      return await Future.wait(
        files.map(
          (f) async => MediaAttachment.local(
            path: f.path,
            name: f.name,
            mimeType: f.mimeType,
            sizeBytes: await f.length(),
          ),
        ),
      );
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
      final path = f?.path;
      if (f == null || path == null) return null;
      return MediaAttachment.local(
        path: path,
        name: f.name,
        sizeBytes: await f.length(),
      );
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
      return await Future.wait(
        files
            .where((f) => f.path != null)
            .map(
              (f) async => MediaAttachment.local(
                path: f.path!,
                name: f.name,
                sizeBytes: await f.length(),
              ),
            ),
      );
    } catch (_) {
      if (rethrowErrors) rethrow;
      return [];
    }
  }
}

typedef NimvelloMediaService = MediaService;
