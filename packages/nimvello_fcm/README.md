# nimvello_fcm

Firebase Cloud Messaging `PushAdapter` for Nimvello apps.

`nimvello install nimvello_fcm` adds the dependency, wires `Nimvello.boot(plugins: [FcmAdapter()])`, and prints the Firebase steps that are left. It installs [`nimvello_notifications`](../nimvello_notifications/README.md) first, whose plugin uses the adapter.

Requires Flutter >=3.50.0 / Dart >=3.14.0. Not published to pub.dev yet; use a git or path dependency.

Full guide: [`docs/packages/fcm.md`](../../docs/packages/fcm.md).
