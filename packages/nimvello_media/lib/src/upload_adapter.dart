import 'attachment.dart';

/// The result returned by [UploadAdapter.upload].
///
/// Carries the display URL plus the server-assigned identifiers your backend
/// returns — numeric [mediaId] and [mediaUuid] from Laravel Media Library,
/// or just [url] for S3 / flat-file endpoints.
///
/// All fields from the raw server response are available in [meta] for
/// backends that return extra data (e.g. conversions, responsive images).
class UploadResult {
  final String url;
  final String? mediaId;
  final String? mediaUuid;
  final Map<String, dynamic> meta;

  const UploadResult({
    required this.url,
    this.mediaId,
    this.mediaUuid,
    this.meta = const {},
  });
}

/// Implement this interface to wire your server's file upload endpoint.
///
/// Return [UploadResult] on success; throw [Exception] on failure so
/// `AttachmentsMixin` can transition the attachment to the error state.
abstract class UploadAdapter {
  Future<UploadResult> upload(
    MediaAttachment attachment, {
    void Function(double progress)? onProgress,
  });
}

/// Development stub — simulates upload latency and progress callbacks.
///
/// Returns a mock URL plus a fake [UploadResult.mediaId] so you can
/// exercise the full pick → upload → submit flow without a real backend.
///
/// Supply a production adapter when wiring the app's upload endpoint.
class MockUploadAdapter implements UploadAdapter {
  final int totalDelayMs;

  const MockUploadAdapter({this.totalDelayMs = 1500});

  @override
  Future<UploadResult> upload(
    MediaAttachment attachment, {
    void Function(double progress)? onProgress,
  }) async {
    const steps = 10;
    final stepDelay = Duration(milliseconds: totalDelayMs ~/ steps);
    for (var i = 1; i <= steps; i++) {
      await Future<void>.delayed(stepDelay);
      onProgress?.call(i / steps);
    }
    return UploadResult(
      url:
          'https://mock.nimvello.dev/uploads/${attachment.id}/${attachment.name}',
      mediaId: _fakeId(),
      mediaUuid: attachment.id,
    );
  }

  static int _counter = 1000;
  static String _fakeId() => (++_counter).toString();
}

typedef NimvelloUploadResult = UploadResult;
typedef NimvelloUploadAdapter = UploadAdapter;
typedef NimvelloMockUploadAdapter = MockUploadAdapter;
