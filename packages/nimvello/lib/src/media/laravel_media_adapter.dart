import 'package:dio/dio.dart';
import 'package:nimvello_http/nimvello_http.dart';
import 'package:nimvello_media/nimvello_media.dart';

import '../core/facade.dart';

/// Ready-to-use adapter for [Spatie Laravel Media Library](https://spatie.be/docs/laravel-medialibrary).
///
/// Uploads via multipart `POST` and maps the standard Laravel Media Library
/// JSON response — `id`, `uuid`, `original_url` — into [UploadResult].
///
/// The record is read from the response body, or from its `data` key, and is
/// preserved in [UploadResult.meta] for accessing custom properties, conversions, or responsive images.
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
/// ## Another client
///
/// By default the adapter uploads through `Nimvello.api` (already authenticated
/// and error-normalized); pass [api] to use another [ApiClient]. Pass your own
/// [Dio] only if you need a separate HTTP client that bypasses both:
/// ```dart
/// LaravelMediaAdapter(dio: myCustomDio, endpoint: '/api/v2/media')
/// ```
class LaravelMediaAdapter implements UploadAdapter {
  final String endpoint;
  final Dio? _customDio;

  final ApiClient? _api;

  LaravelMediaAdapter({this.endpoint = '/api/media', Dio? dio, this._api})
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
      return _result(response.data);
    }

    final response = await (_api ?? Nimvello.api).upload<UploadResult>(
      endpoint,
      filePath: bytes == null ? localPath : null,
      bytes: bytes,
      filename: attachment.name,
      contentType: attachment.mimeType,
      onSendProgress: reportProgress,
      parser: _result,
    );
    return response.data!;
  }

  static UploadResult _result(Object? value) {
    final body = value is Map
        ? Map<String, dynamic>.from(value)
        : <String, dynamic>{};
    final url = _firstNonEmpty(body, const ['original_url', 'url', 'path']);
    if (url.isEmpty) {
      throw ApiException(
        message:
            'LaravelMediaAdapter: upload response contained no usable URL. '
            'Expected one of: original_url, url, path. Response: $value',
      );
    }
    return UploadResult(
      url: url,
      mediaId: body['id']?.toString(),
      mediaUuid: body['uuid'] as String?,
      meta: body,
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
