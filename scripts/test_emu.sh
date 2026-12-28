#!/usr/bin/env bash
set -e

adb wait-for-device shell 'while [[ -z $(getprop sys.boot_completed) ]]; do sleep 2; done'

adb install -r "$OUTPUT_APK"

LAUNCH=$(aapt dump badging "$OUTPUT_APK" | grep launchable-activity | head -n1 | awk '{print $2}' | cut -d= -f2 | tr -d "'\"")
echo "Launch: $LAUNCH"
adb shell am start -n "$PACKAGE_NAME/$LAUNCH" || adb shell monkey -p "$PACKAGE_NAME" 1

sleep 10
adb exec-out screencap -p > screenshot.png
adb logcat -d -t 300 | grep -iE "pairip|play|fatal" || true
