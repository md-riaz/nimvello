#!/usr/bin/env bash
# Creates an app with `nimvello new`, runs every make:* command in it (both
# module layouts, offline and notifications), then analyzes, tests and builds
# the app for web. It also runs tool/generated_app_routing_test.dart in it.
#
# Usage: tool/generated_app_smoke.sh [<work-directory>]
#
# The app is made in <work-directory>/smoke_app, which must not exist yet. By
# default the work directory is a new temporary one.
#
# By default the CLI of this checkout is used, so the app takes its packages
# from the checkout. Set NIMVELLO to an installed CLI to check that one instead,
# for example NIMVELLO=nimvello after `dart pub global activate nimvello_cli`.
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
work="${1:-$(mktemp -d)}"
mkdir -p "$work"
cd "$work"
[ ! -e smoke_app ] || {
  echo "$work/smoke_app already exists" >&2
  exit 1
}

if [ -n "${NIMVELLO:-}" ]; then
  cli=("$NIMVELLO")
else
  (cd "$root/packages/nimvello_cli" && dart pub get)
  cli=(dart "$root/packages/nimvello_cli/bin/nimvello_cli.dart")
fi

ran=()
cli_step() {
  echo "==> nimvello $*"
  ran+=("$1")
  "${cli[@]}" "$@"
}

cli_step new smoke_app
cd smoke_app

cli_step make:theme --preset meadow --force
cli_step make:auth
cli_step make:repository audit
cli_step install nimvello_db
cli_step install nimvello_media
cli_step make:migration create_audit_logs

# The small layout.
cli_step make:module tags
cli_step make:module contacts --form
cli_step make:module posts --crud title price:number published_on:date note:text:nullable
# The --full layout.
cli_step make:module drafts --full
cli_step make:module reports --full --form
cli_step make:module articles --full --crud
# Offline; this installs nimvello_offline.
cli_step make:module notes --offline title pages:integer price:number:nullable done:bool due_on:date body:text:nullable

cli_step make:lang bn
cli_step make:notifications
cli_step make:pwa
cli_step install:push --local
# The adapter is not on pub.dev yet, so only an app on the checkout can have it.
if grep -q 'path: .*packages/nimvello' pubspec.yaml; then
  cli_step install nimvello_local_notifications
fi
cli_step make:agents

# A make:* command that this script does not run is a gap in the check.
missed=0
for command in $("${cli[@]}" manifest --json | grep -oE '"name": *"make:[a-z]+"' | cut -d'"' -f4); do
  if [[ " ${ran[*]} " != *" $command "* ]]; then
    echo "Add \`nimvello $command\` to tool/generated_app_smoke.sh" >&2
    missed=1
  fi
done
[ "$missed" = 0 ]

cp "$root/tool/generated_app_routing_test.dart" test/routing_test.dart

echo "==> flutter analyze"
flutter analyze
echo "==> flutter test"
flutter test
echo "==> flutter build web --release"
flutter build web --release
echo "✓ The generated app in $work/smoke_app passed"
