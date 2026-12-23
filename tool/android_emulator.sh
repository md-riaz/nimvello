#!/usr/bin/env bash
# Starts an Android emulator without a window on a GitHub Linux runner and
# waits until it is ready.
set -euo pipefail

image='system-images;android-34;default;x86_64'
tools="$ANDROID_HOME/cmdline-tools/latest/bin"
log="$RUNNER_TEMP/emulator.log"
export ANDROID_AVD_HOME="$RUNNER_TEMP/avd"
mkdir -p "$ANDROID_AVD_HOME"

# The emulator needs hardware acceleration to be usable.
echo 'KERNEL=="kvm", GROUP="kvm", MODE="0666", OPTIONS+="static_node=kvm"' |
  sudo tee /etc/udev/rules.d/99-kvm4all.rules > /dev/null
sudo udevadm control --reload-rules
sudo udevadm trigger --name-match=kvm

"$tools/sdkmanager" emulator "$image" < /dev/null > /dev/null
echo no | "$tools/avdmanager" create avd --name phone --package "$image" --device pixel_6 > /dev/null
nohup "$ANDROID_HOME/emulator/emulator" -avd phone \
  -no-window -no-audio -no-boot-anim -no-snapshot -gpu swiftshader_indirect \
  > "$log" 2>&1 &

adb="$ANDROID_HOME/platform-tools/adb"
echo "$ANDROID_HOME/platform-tools" >> "$GITHUB_PATH"
if ! timeout 180 "$adb" wait-for-device; then
  cat "$log"
  exit 1
fi
for _ in $(seq 120); do
  if [ "$("$adb" shell getprop sys.boot_completed 2> /dev/null | tr -d '\r')" = 1 ]; then
    "$adb" shell input keyevent 82
    echo 'The emulator is ready.'
    exit 0
  fi
  sleep 2
done
cat "$log"
exit 1
