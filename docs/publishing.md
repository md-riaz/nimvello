# Prepare a pub.dev release

Run the release staging tool from the Nimvello checkout with Python 3.9 or later and the [required Dart and Flutter SDKs](toolchain.md).

```sh
python tool/stage_pub_release.py ../nimvello-pub-release
```

Give the tool a new directory. It assembles the tracked library, executable, native platform files, and component registry. It bundles the guides with the CLI for version-specific lookup, copies or supplies a license and changelog for each package, and converts sibling dependencies to hosted constraints using their checked-out versions. The checkout keeps its local dependencies for development and CI.

All packages share one version, `nimvelloCliVersion` in `packages/nimvello_cli/lib/nimvello_cli.dart`. To change it, change it there and in every `packages/*/pubspec.yaml`; the tool stops when they differ. The tool leaves out the packages in `nimvelloUnpublishedPackages` in the same file. Remove a package from that list when it is ready for pub.dev.

The SQLite packages use the standard native SQLite build hook in the staged packages. The checkout's SQLite source override is for monorepo tests and depends on files outside the package.

## Check the staged packages

A dry run needs the sibling packages, which pub.dev doesn't have before the release. Serve the staged packages on your computer (this needs PyYAML), and pub takes them from there and all others from pub.dev:

```sh
python tool/serve_release.py ../nimvello-pub-release
```

In another terminal, set `PUB_HOSTED_URL=http://localhost:8090`. Then run the commands from `publish-order.txt` with `--dry-run`, or create an app with `dart pub global activate nimvello_cli`. The CI job *pub.dev release* does both. Unset the variable before you publish.

## Review and submit

1. Review the staged files, version numbers, changelogs, and package names. Our UI package is `nimvello_flutter_ui`.
2. Follow the order in `publish-order.txt`. For each row, enter the named directory inside the staging root and append `--dry-run` to the listed command. A dependent package can pass pub.dev resolution after its prerequisite versions are available there.
3. From the same directory, run the listed publish command when ready to submit that package. Authenticate with the intended pub.dev publisher account and wait for the version to resolve before proceeding to the packages that depend on it. Publish the CLI last so its generated app and installers can resolve their dependencies.
4. After publishing, activate the CLI from pub.dev in a separate environment and smoke-test the first-app flow.

```sh
dart pub global activate nimvello_cli
nimvello new users_demo --platforms=web --with-users
cd users_demo
flutter pub get
flutter test
```

Update the public installation guide and landing-page command when the hosted packages are available.
