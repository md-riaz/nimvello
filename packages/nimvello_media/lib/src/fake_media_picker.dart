import 'dart:collection';

import 'package:file_picker/file_picker.dart' show FileType;
import 'package:image_picker/image_picker.dart' show ImageSource;
import 'package:nimvello_core/nimvello_core.dart';

import 'attachment.dart';
import 'media_exceptions.dart';
import 'media_picker.dart';
import 'plugin.dart';

/// One call to a [FakeMediaPicker].
class MediaPickRequest {
  /// `true` for `pickImage` and `pickMultiImage`.
  final bool isImage;

  /// `true` for `pickMultiImage` and `pickFiles`.
  final bool isMultiple;

  /// The source of a `pickImage`.
  final ImageSource? source;

  /// The type of a file pick.
  final FileType? type;
  final List<String>? allowedExtensions;

  const MediaPickRequest({
    required this.isImage,
    required this.isMultiple,
    this.source,
    this.type,
    this.allowedExtensions,
  });
}

/// A [MediaPicker] that answers with [picks] and records what was asked.
///
/// It is also a plugin, so that `NimvelloMedia.picker` returns it:
///
/// ```dart
/// final media = FakeMediaPicker(
///   picks: [MediaAttachment.local(path: '/a.pdf', name: 'a.pdf')],
/// );
/// await Nimvello.testBoot(plugins: [media]);
/// ```
class FakeMediaPicker extends NimvelloPlugin implements MediaPicker {
  FakeMediaPicker({this.picks = const [], this.failure});

  /// What a pick returns, as copies with new ids. A single pick returns the
  /// first one. Empty means the user cancels.
  List<MediaAttachment> picks;

  /// When set, every pick throws it.
  MediaPickerException? failure;

  final _requests = <MediaPickRequest>[];
  late final List<MediaPickRequest> requests = UnmodifiableListView(_requests);

  @override
  String get name => 'fake_media_picker';

  @override
  Future<void> register(NimvelloContext context) =>
      registerMediaPicker(context, this);

  @override
  Future<MediaAttachment?> pickImage({
    ImageSource source = ImageSource.gallery,
    int imageQuality = 85,
    double? maxWidth,
    double? maxHeight,
  }) async =>
      _pick(MediaPickRequest(isImage: true, isMultiple: false, source: source))
          .firstOrNull;

  @override
  Future<List<MediaAttachment>> pickMultiImage({
    int imageQuality = 85,
    double? maxWidth,
    double? maxHeight,
  }) async => _pick(const MediaPickRequest(isImage: true, isMultiple: true));

  @override
  Future<MediaAttachment?> pickFile({
    List<String>? allowedExtensions,
    FileType type = FileType.any,
  }) async => _pick(
    MediaPickRequest(
      isImage: false,
      isMultiple: false,
      type: type,
      allowedExtensions: allowedExtensions,
    ),
  ).firstOrNull;

  @override
  Future<List<MediaAttachment>> pickFiles({
    List<String>? allowedExtensions,
    FileType type = FileType.any,
  }) async => _pick(
    MediaPickRequest(
      isImage: false,
      isMultiple: true,
      type: type,
      allowedExtensions: allowedExtensions,
    ),
  );

  List<MediaAttachment> _pick(MediaPickRequest request) {
    _requests.add(request);
    if (failure case final failure?) throw failure;
    return [for (final pick in picks) pick.withNewId()];
  }
}
