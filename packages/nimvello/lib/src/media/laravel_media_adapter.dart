import 'package:dio/dio.dart';
import 'package:get/get.dart' hide MultipartFile, FormData;
import 'package:nimvello_media/nimvello_media.dart';

import '../http/api_service.dart';

/// Ready-to-use adapter for [Spatie Laravel Media Library](https://spatie.be/docs/laravel-medialibrary).
///
/// Uploads via multipart `POST` and maps the standard Laravel Media Library
/// JSON response — `id`, `uuid`, `original_url` — into [UploadResult].
///
/// The full response body is preserved in [UploadResult.meta] for
/// accessing custom properties, conversions, or responsive images.
///
/// ## Setup
///
/// 1. Register a route in `routes/api.php` (or reuse the default media endpoint):
/// ```php
/// Route::post('/media', [MediaController::class, 'store'])->middleware('auth:sanctum');
/// ```
///
/// 2. Wire the adapter in your controller:
/// ```dart
/// class PostController extends NimvelloController with AttachmentsMixin {
///   @override
///   UploadAdapter get uploadAdapter => LaravelMediaAdapter();
///
///   Future<void> submit() async {
///     await uploadAll();
///     // Associate with the model on the server using the server-assigned IDs:
///     await Nimvello.api.post('/posts', data: {
///       'title': title.value,
///       'media_ids': mediaIds,   // e.g. ['42', '43']
///     });
///     attachments.clear();
///   }
/// }
/// ```
///
/// ## Custom Dio instance
///
/// By default the adapter uploads through [NimvelloApiService.uploadFile] (already
/// authenticated via the Bearer token interceptor and error-normalized). Pass
/// your own [Dio] only if you need a separate HTTP client that bypasses the
/// service:
/// ```dart
/// LaravelMediaAdapter(dio: myCustomDio, endpoint: '/api/v2/media')
/// ```
class LaravelMediaAdapter implements UploadAdapter {
  final String endpoint;
  final Dio? _customDio;

  LaravelMediaAdapter({this.endpoint = '/api/media', Dio? dio})
    : _customDio = dio;

  @override
  Future<UploadResult> upload(
    MediaAttachment attachment, {
    void Function(double progress)? onProgress,
  }) async {
    final localPath = attachment.localPath;
    final bytes = attachment.bytes;
    if (bytes == null && (localPath == null || localPath.isEmpty)) {
      throw ArgumentError.value(
        attachment.id,
        'attachment',
        'Cannot upload an attachment without a local path or bytes '
            '(already remote?).',
      );
    }

    void reportProgress(int sent, int total) {
      if (total > 0) onProgress?.call(sent / total);
    }

    final Map<String, dynamic> body;
    final customDio = _customDio;
    if (customDio != null) {
      // Advanced escape hatch: a fully separate client, bypassing the service.
      final contentType = attachment.mimeType != null
          ? DioMediaType.parse(attachment.mimeType!)
          : null;
      final response = await customDio.post<Map<String, dynamic>>(
        endpoint,
        data: FormData.fromMap({
          'file': bytes != null
              ? MultipartFile.fromBytes(
                  bytes,
                  filename: attachment.name,
                  contentType: contentType,
                )
              : await MultipartFile.fromFile(
                  localPath!,
                  filename: attachment.name,
                  contentType: contentType,
                ),
        }),
        onSendProgress: reportProgress,
      );
      body = response.data ?? <String, dynamic>{};
    } else {
      body = await Get.find<NimvelloApiService>().uploadFile(
        endpoint,
        filePath: bytes == null ? localPath : null,
        bytes: bytes,
        filename: attachment.name,
        contentType: attachment.mimeType,
        onSendProgress: reportProgress,
      );
    }

    final url = _firstNonEmpty(body, const ['original_url', 'url', 'path']);
    if (url.isEmpty) {
      throw Exception(
        'LaravelMediaAdapter: upload response contained no usable URL. '
        'Expected one of: original_url, url, path. Response: $body',
      );
    }
    return UploadResult(
      url: url,
      mediaId: body['id']?.toString(),
      mediaUuid: body['uuid'] as String?,
      meta: Map<String, dynamic>.from(body),
    );
  }

  static String _firstNonEmpty(Map<String, dynamic> body, List<String> keys) {
    for (final k in keys) {
      final v = body[k];
      if (v is String && v.isNotEmpty) return v;
    }
    return '';
  }
}
