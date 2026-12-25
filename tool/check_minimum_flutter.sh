#!/usr/bin/env bash
# Checks that the declared minimum Flutter SDK really works: with exactly that
# version on PATH, resolves and analyzes every package, then runs
# tool/generated_app_smoke.sh.
#
# Usage: tool/check_minimum_flutter.sh [<work-directory>]
#
# It works on a copy of the tracked files, because an older Flutter rewrites
# committed lockfiles and analysis options. <work-directory> must be new or
# empty; by default it is a new temporary one.
set -euo pipefail

cd "$(git -C "$(dirname "$0")" rev-parse --show-toplevel)"

# Packages that are known not to work on the minimum. Each needs a reason.
# nimvello_desktop: nativeapi_flutter 0.6.3 requires Dart >=3.14.0.
known_broken=(packages/nimvello_desktop)

minimum="$(sed -n 's/^MIN_FLUTTER="\([0-9.]*\)".*/\1/p' tool/check_baseline.sh)"
actual="$(flutter --version --machine | sed -n 's/.*"frameworkVersion": *"\([^"]*\)".*/\1/p' | head -n1)"
if [ "$actual" != "$minimum" ]; then
  echo "This check needs Flutter $minimum on PATH, not ${actual:-none}." >&2
  exit 1
fi
tool/check_baseline.sh

work="${1:-$(mktemp -d)}"
mkdir -p "$work/repo"
work="$(cd "$work" && pwd)"
git ls-files -z | tar --null -T - -cf - | tar -xf - -C "$work/repo"
cd "$work/repo"

for pubspec in packages/*/pubspec.yaml; do
  dir="$(dirname "$pubspec")"
  if [[ " ${known_broken[*]} " == *" $dir "* ]]; then
    echo "::warning::$dir does not support Flutter $minimum and is not checked"
    continue
  fi
  echo "==> $dir"
  if grep -qE '^\s+sdk: flutter\s*$' "$pubspec"; then
    (cd "$dir" && flutter pub get && flutter analyze --no-fatal-infos)
  else
    (cd "$dir" && dart pub get && dart analyze)
  fi
done

tool/generated_app_smoke.sh "$work"
