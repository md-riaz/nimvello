import 'nimvello_attachment.dart';

/// The result returned by [NimvelloUploadAdapter.upload].
///
/// Carries the display URL plus the server-assigned identifiers your backend
/// returns — numeric [mediaId] and [mediaUuid] from Laravel Media Library,
/// or just [url] for S3 / flat-file endpoints.
///
/// All fields from the raw server response are available in [meta] for
/// backends that return extra data (e.g. conversions, responsive images).
class NimvelloUploadResult {
  final String url;
  final String? mediaId;
  final String? mediaUuid;
  final Map<String, dynamic> meta;

  const NimvelloUploadResult({
    required this.url,
    this.mediaId,
    this.mediaUuid,
    this.meta = const {},
  });
}

/// Implement this interface to wire your server's file upload endpoint.
///
/// Return [NimvelloUploadResult] on success; throw [Exception] on failure so
/// `NimvelloAttachmentsMixin` can transition the attachment to the error state.
abstract class NimvelloUploadAdapter {
  Future<NimvelloUploadResult> upload(
    NimvelloAttachment attachment, {
    void Function(double progress)? onProgress,
  });
}

/// Development stub — simulates upload latency and progress callbacks.
///
/// Returns a mock URL plus a fake [NimvelloUploadResult.mediaId] so you can
/// exercise the full pick → upload → submit flow without a real backend.
///
/// Supply a production adapter when wiring the app's upload endpoint.
class NimvelloMockUploadAdapter implements NimvelloUploadAdapter {
  final int totalDelayMs;

  const NimvelloMockUploadAdapter({this.totalDelayMs = 1500});

  @override
  Future<NimvelloUploadResult> upload(
    NimvelloAttachment attachment, {
    void Function(double progress)? onProgress,
  }) async {
    const steps = 10;
    final stepDelay = Duration(milliseconds: totalDelayMs ~/ steps);
    for (var i = 1; i <= steps; i++) {
      await Future<void>.delayed(stepDelay);
      onProgress?.call(i / steps);
    }
    return NimvelloUploadResult(
      url:
          'https://mock.nimvello.dev/uploads/${attachment.id}/${attachment.name}',
      mediaId: _fakeId(),
      mediaUuid: attachment.id,
    );
  }

  static int _counter = 1000;
  static String _fakeId() => (++_counter).toString();
}
