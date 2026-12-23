#!/usr/bin/env bash
# The commands a new developer runs, in the order the docs give them.
set -uo pipefail
export PATH="$PATH:$HOME/.pub-cache/bin"
mkdir -p "$RUNNER_TEMP/dev"; cd "$RUNNER_TEMP/dev"
step() { echo; echo "### $*"; "$@"; echo "### exit $?"; }
save() { git add -A && git -c user.name=lab -c user.email=lab@example.com commit -qm "$1"; }
step dart pub global activate --source git https://github.com/md-riaz/nimvello.git --git-path packages/nimvello_cli
step nimvello new expense_book
cd expense_book
git init -q; save "nimvello new"
step nimvello make:auth; save "make:auth"
step nimvello make:module expenses --crud; save "make:module expenses --crud"
step nimvello make:lang bn; save "make:lang bn"
step nimvello install nimvello_db; save "install nimvello_db"
step nimvello install nimvello_offline; save "install nimvello_offline"
step nimvello make:migration create_expenses; save "make:migration create_expenses"
step nimvello doctor
step flutter analyze
step flutter test
