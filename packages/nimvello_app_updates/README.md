# nimvello_app_updates

Optional Google Play and Microsoft Store update checks, installation, and
listing links. See the [app update guide](../../docs/packages/app-updates.md)
for configuration, foreground prompts, and Android background checks.

Pass `NimvelloAppUpdatesPlugin()` to `Nimvello.boot()` and read
`NimvelloAppUpdates.updates`. `FakeAppUpdates` is in `testing.dart`.
