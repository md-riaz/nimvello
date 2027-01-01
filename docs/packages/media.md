# nimvello_media

`nimvello_media` provides file and image pickers, attachment models, reactive
attachment state, and upload contracts. It is an optional package: `nimvello`
does not depend on it.

## Install

```sh
nimvello install nimvello_media
```

This adds the dependency and passes `NimvelloMediaPlugin()` to `Nimvello.boot()`:

```dart
import 'package:nimvello_media/nimvello_media.dart';

await Nimvello.boot(config: config, plugins: [NimvelloMediaPlugin()]);

final document = await NimvelloMedia.picker.pickFile(allowedExtensions: ['pdf']);
final photo = await NimvelloMedia.picker.pickImage(source: ImageSource.camera);
```

`NimvelloMedia.picker` returns the `MediaPicker` that the plugin registered. A
file that uses these types imports `package:nimvello_media/nimvello_media.dart`,
also for `FileType` and `ImageSource`. Pass
`NimvelloMediaPlugin(picker: ...)` to replace the platform's pickers. Without
`Nimvello.boot()`, construct a `MediaService` and pass it to the code that
picks.

iOS needs the `NSPhotoLibraryUsageDescription` and `NSCameraUsageDescription`
keys for the sources you use, and macOS the
`com.apple.security.files.user-selected.read-only` entitlement.

`MediaPicker` is the contract and `MediaService` the implementation over the
platform's pickers. Single-item picks return `null` when cancelled, and
multiple-item picks return an empty list. A failed pick, such as on a platform
without a camera, throws a `MediaPickerException`, whose `cause` is what the
platform threw. Denied or restricted access to the camera or the photos throws
`MediaPermissionDeniedException`, a subclass of it, so catch it first.

```dart
try {
  final photo = await media.pickImage(source: ImageSource.camera);
  if (photo != null) addAttachment(photo);
} on MediaPermissionDeniedException {
  Nimvello.feedback.error('Allow access to the camera in the settings');
} on MediaPickerException {
  Nimvello.feedback.error('The camera could not be opened');
}
```

On the web a picked file has no readable path, so its content is in
`MediaAttachment.bytes` and `localPath` is `null`. A custom `UploadAdapter`
should handle both, for example with `Nimvello.api.upload(bytes: ...)` or
`filePath:`. A file picked on another platform without a local path is read
into `bytes` too. Build one yourself with `MediaAttachment.memory`.

On Windows, the dialog of `pickFile` and `pickFiles` is owned by the window in
front when it opens. After a click in the app that is the app window, so the
dialog opens above it, also when it is
[always on top](desktop.md#always-on-top). A pick started while another app is
in front can open behind a pinned window. So can a dialog on Linux, which has no
owner.

## Attachments and uploads

Use `AttachmentsMixin` in your controller to track attachment status,
progress, retry, and removal. Implement `presentAttachmentPicker` to open
your app's picker UI, and `uploadAdapter` to return your `UploadAdapter`.

`uploadAll()` completes when every upload has finished, including ones started
earlier by `uploadAttachment` or `retryAttachment`. If an attachment is in the
error state it throws a `MediaUploadException`, which lists them in `failed`.

Each of those has a `failure`, the
[`NimvelloFailure`](core.md#failures-and-results) of what its upload threw. The
`MediaUploadException` takes the failure of the first, so a
`run(uploadAll)` in a controller reports a lost connection as a
`NetworkFailure`. A pick error in `run` is an `UnexpectedFailure`; catch the
exceptions above to say more. With `dio:`, what that client throws is an
`UnexpectedFailure` too.

### Laravel Media Library

`LaravelMediaAdapter` uploads to a multipart endpoint that returns a Laravel
Media Library response. The record is the response body when that has a URL,
else what it holds under `data`. It uploads through the app's authenticated
`ApiClient`, the one `Nimvello.api` returns. Pass `api:` to use another client,
which an app without `Nimvello.boot()` has to, or `dio:` for a separate Dio.

Picker sheets, attachment rows, and previews belong to the app.

## Testing

`package:nimvello_media/testing.dart` has `FakeMediaPicker` and
`FakeUploadAdapter`.

```dart
final media = FakeMediaPicker(
  picks: [MediaAttachment.local(path: '/a.pdf', name: 'a.pdf')],
);
await Nimvello.testBoot(plugins: [media]);
```

`FakeMediaPicker` is also a plugin, so `NimvelloMedia.picker` returns it. A test
that passes the app's own plugin list replaces `NimvelloMediaPlugin()` with
`NimvelloMediaPlugin(picker: media)`.

A pick returns copies of `picks` with new ids, as each real pick does, and an
empty list means that the user cancels. Set
`failure` to make picks throw (a `MediaPermissionDeniedException` for denied
access), and read `requests` to check what was asked. Give
`FakeUploadAdapter` to the class under test; it records `uploaded` and throws its
`failure` when set.
