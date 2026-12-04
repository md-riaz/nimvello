# Prepare a pub.dev release

Run the release staging tool from the Velora checkout with Python 3.9 or later and the [required Dart and Flutter SDKs](toolchain.md).

```sh
python tool/stage_pub_release.py ../velora-pub-release
```

Give the tool a new directory. It assembles the tracked library, executable, native platform files, and component registry. It bundles the guides with the CLI for version-specific lookup, copies or supplies a license and changelog for each package, and converts sibling dependencies to hosted constraints using their checked-out versions. The checkout keeps its local dependencies for development and CI.

The SQLite packages use the standard native SQLite build hook in the staged packages. The checkout's SQLite source override is for monorepo tests and depends on files outside the package.

## Review and submit

1. Review the staged files, version numbers, changelogs, and package names. Our UI package is `velora_flutter_ui`. The name `velora_ui` belongs to a separate pub.dev project.
2. Follow the order in `publish-order.txt`. For each row, enter the named directory inside the staging root and append `--dry-run` to the listed command. A dependent package can pass pub.dev resolution after its prerequisite versions are available there.
3. From the same directory, run the listed publish command when ready to submit that package. Authenticate with the intended pub.dev publisher account and wait for the version to resolve before proceeding to the packages that depend on it. Publish the CLI last so its generated app and installers can resolve their dependencies.
4. After publishing, activate the CLI from pub.dev in a separate environment and smoke-test the first-app flow.

```sh
dart pub global activate velora_cli
velora new users_demo --platforms=web --with-users
cd users_demo
flutter pub get
flutter test
```

Update the public installation guide and landing-page command when the hosted packages are available.
