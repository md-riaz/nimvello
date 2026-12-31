# nimvello_media

`nimvello_media` provides file and image pickers, attachment models, reactive
attachment state, and upload contracts. Use the package on its own in a Flutter
app, or continue importing `package:nimvello/nimvello.dart` to use it through the
Nimvello umbrella.

## Standalone use

Add `nimvello_media` as a Git or path dependency. Create a picker service where
you wire the feature and pass it to the code that presents the picker.

```dart
import 'package:nimvello_media/nimvello_media.dart';

final MediaPicker media = MediaService();
final document = await media.pickFile(allowedExtensions: ['pdf']);
final photo = await media.pickImage(source: ImageSource.camera);
```

`MediaPicker` is the contract and `MediaService` the implementation over the
platform's pickers. Single-item picks return `null` when cancelled, and
multiple-item picks return an empty list. A failed pick, such as denied access or
a platform without a camera, throws a `MediaPickerException`, whose `cause` is
what the platform threw.

```dart
try {
  final photo = await media.pickImage(source: ImageSource.camera);
  if (photo != null) addAttachment(photo);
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

Umbrella apps can use `Nimvello.media`, a `MediaPicker`, after `Nimvello.boot()`.
`boot(media: ...)` replaces it. They can use
`LaravelMediaAdapter` for a multipart endpoint that returns a Laravel Media
Library response. The record is the response body when that has a URL, else what
it holds under `data`. The Laravel adapter lives in the umbrella because its
default upload path uses `Nimvello.api`. Picker sheets, attachment rows,
and previews belong to the app.

## Testing

`package:nimvello_media/testing.dart`, also exported by
`package:nimvello/testing.dart`, has `FakeMediaPicker` and `FakeUploadAdapter`.

```dart
final media = FakeMediaPicker(
  picks: [MediaAttachment.local(path: '/a.pdf', name: 'a.pdf')],
);
await Nimvello.testBoot(media: media);
```

A pick returns copies of `picks` with new ids, as each real pick does, and an
empty list means that the user cancels. Set
`failure` to make picks throw, and read `requests` to check what was asked. Give
`FakeUploadAdapter` to the class under test; it records `uploaded` and throws its
`failure` when set.
