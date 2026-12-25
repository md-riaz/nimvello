# nimvello_cli

Scaffolding and lookup CLI for Nimvello apps: creates apps and modules, installs official packages, checks a project's setup, and describes the installed components and docs (`search`, `component`, `docs`, `manifest`, with `--json`).

```sh
dart pub global activate --source git https://github.com/md-riaz/nimvello.git --git-path packages/nimvello_cli
nimvello new blog
```

A new app takes the Nimvello packages from the repository the CLI was activated from. For a hosted release, use `dart pub global activate nimvello_cli`.

Commands and installable packages are defined once, in `nimvelloCommands` and `nimvelloPackageCatalog` (`lib/nimvello_cli.dart`). `nimvello help` and the tables in [`docs/commands.md`](../../docs/commands.md) are both generated from them; run `tool/check_docs.sh --write` from the repository root after changing either.

`test/golden_test.dart` pins the output of every command that writes files. After an intended change, run `UPDATE_GOLDENS=1 dart test test/golden_test.dart` in this package and review the diff of `test/goldens/`.

Requires Dart >=3.14.0. See [`docs/scaffolding.md`](../../docs/scaffolding.md) for what each generator writes and [`docs/agent-tooling.md`](../../docs/agent-tooling.md) for the lookup commands and their JSON contract.
