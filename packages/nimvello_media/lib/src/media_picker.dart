import 'package:file_picker/file_picker.dart' show FileType;
import 'package:image_picker/image_picker.dart' show ImageSource;

import 'attachment.dart';

/// Picks images and files from the device.
///
/// A cancelled pick returns `null`, or an empty list for the methods that pick
/// several. A failed one throws a `MediaPickerException`, which is a
/// `MediaPermissionDeniedException` when access was denied.
abstract interface class MediaPicker {
  /// Picks a single image from [source].
  Future<MediaAttachment?> pickImage({
    ImageSource source = ImageSource.gallery,
    int imageQuality = 85,
    double? maxWidth,
    double? maxHeight,
  });

  /// Picks multiple images from the gallery.
  Future<List<MediaAttachment>> pickMultiImage({
    int imageQuality = 85,
    double? maxWidth,
    double? maxHeight,
  });

  /// Picks a single file.
  ///
  /// Pass [allowedExtensions] (without leading dot, e.g. `['pdf','docx']`)
  /// to restrict file types.
  Future<MediaAttachment?> pickFile({
    List<String>? allowedExtensions,
    FileType type = FileType.any,
  });

  /// Picks multiple files.
  Future<List<MediaAttachment>> pickFiles({
    List<String>? allowedExtensions,
    FileType type = FileType.any,
  });
}
