#!/usr/bin/env bash
# Starts a built Linux app from `nimvello new` on a session bus without a
# Secret Service, and fails unless it boots and draws its first frame.
#
# Usage: tool/linux_no_keyring_smoke.sh <app-directory>
#
# Needs a debug build (`flutter build linux --debug`), which prints the startup
# timings that this reads, and xvfb and dbus.
set -euo pipefail

app="$(cd "$1" && pwd)"
name="$(sed -n 's/^set(BINARY_NAME "\(.*\)").*$/\1/p' "$app/linux/CMakeLists.txt")"
binary="$(echo "$app"/build/linux/*/debug/bundle)/$name"
[ -x "$binary" ] || {
  echo "No debug build at $binary" >&2
  exit 1
}

work="$(mktemp -d)"
log="$work/app.log"
# No <servicedir>, so that nothing can start a keyring for the app.
cat > "$work/bus.conf" <<'XML'
<busconfig>
  <type>session</type>
  <listen>unix:tmpdir=/tmp</listen>
  <policy context="default">
    <allow send_destination="*" eavesdrop="true"/>
    <allow eavesdrop="true"/>
    <allow own="*"/>
  </policy>
</busconfig>
XML

# A group of its own, so that the X server and the bus end with the app.
HOME="$work" XDG_DATA_HOME="$work/data" XDG_RUNTIME_DIR="$work" setsid \
  xvfb-run -a dbus-run-session --config-file="$work/bus.conf" -- \
  "$binary" > "$log" 2>&1 &
group=$!
trap 'kill -- "-$group" 2>/dev/null || true' EXIT

result="drew no frame in a minute"
for _ in $(seq 60); do
  if grep -qE 'terminate called|Unhandled Exception' "$log"; then
    result="crashed"
    break
  fi
  if grep -q 'first_frame' "$log"; then
    result=started
    break
  fi
  kill -0 "$group" 2>/dev/null || {
    result="exited"
    break
  }
  sleep 1
done

cat "$log"
if [ "$result" != started ]; then
  echo "✗ The app without a keyring $result" >&2
  exit 1
fi
# The check means nothing if a keyring answered after all.
grep -q 'The stored session was not restored' "$log" || {
  echo "✗ A keyring answered: the app did not start without one" >&2
  exit 1
}
echo "✓ The app starts without a keyring"
