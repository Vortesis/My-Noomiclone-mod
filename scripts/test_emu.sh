#!/usr/bin/env bash
set -euo pipefail

echo "=== ADB devices before start ==="
adb devices || true

echo "=== Waiting for emulator device (max 180s) ==="
if ! timeout 180 adb wait-for-device; then
  echo "ERROR: adb wait-for-device timed out"
  adb devices || true
  ps aux | grep -i qemu || true
  exit 1
fi

echo "=== Waiting for boot_completed (max 240s) ==="
BOOTED=0
for i in $(seq 1 120); do
  STATUS=$(adb shell getprop sys.boot_completed 2>/dev/null | tr -d '\r' || true)
  if [ "$STATUS" = "1" ]; then
    echo "Boot completed in $((i*2))s"
    BOOTED=1
    break
  fi
  sleep 2
done

if [ "$BOOTED" -ne 1 ]; then
  echo "ERROR: Emulator did not finish booting"
  adb devices || true
  exit 1
fi

adb shell input keyevent 82 || true
adb shell wm dismiss-keyguard || true

echo "=== Installing APK ==="
adb install -r -t -g "$OUTPUT_APK"

echo "=== Launching app ==="
LAUNCH=$(aapt dump badging "$OUTPUT_APK" | grep -m1 launchable-activity | awk '{print $2}' | cut -d= -f2 | tr -d "'\"")
echo "Launch activity: $LAUNCH"

if [ -n "$LAUNCH" ]; then
  adb shell am start -W -n "$PACKAGE_NAME/$LAUNCH" || adb shell monkey -p "$PACKAGE_NAME" -c android.intent.category.LAUNCHER 1
else
  adb shell monkey -p "$PACKAGE_NAME" -c android.intent.category.LAUNCHER 1
fi

echo "=== Waiting 15s for render ==="
sleep 15

echo "=== Taking screenshot ==="
adb exec-out screencap -p > screenshot.png
ls -lh screenshot.png

echo "=== Saving logcat ==="
adb logcat -d -t 1000 > full_logcat.txt || true
grep -iE "pairip|license|play|fatal|androidruntime|noomi" full_logcat.txt | tail -n 100 || true

echo "=== Test finished ==="
