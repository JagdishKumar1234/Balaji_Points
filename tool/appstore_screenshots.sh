#!/usr/bin/env bash
# App Store screenshots on one iOS simulator. See
# docs/ios_app_store_release_plan.md, section 6.
#
# Before running (from the project root):
#   1. Start the local Firebase copy (Node 22):
#        firebase emulators:start --only auth,firestore,storage --project balajipoints
#   2. Fill it with the demo branch (fictional members):
#        cd functions && FIRESTORE_EMULATOR_HOST=127.0.0.1:8080 \
#          FIREBASE_AUTH_EMULATOR_HOST=127.0.0.1:9099 \
#          FIREBASE_STORAGE_EMULATOR_HOST=127.0.0.1:9199 node scripts/appstore_screenshot_seed.js
#
# Usage:
#   tool/appstore_screenshots.sh "iPhone 17 Pro Max" build/appstore_raw/iphone_6_9
#
# Drives integration_test/appstore_screenshots_test.dart and saves the
# simulator screen each time the test prints APPSTORE_SHOT:<name>.
set -uo pipefail
# CocoaPods fails on this Mac without a UTF-8 locale.
export LANG=en_US.UTF-8 LC_ALL=en_US.UTF-8

NAME="${1:?simulator name, e.g. \"iPhone 17 Pro Max\"}"
OUT="${2:?output folder}"

UDID=$(xcrun simctl list devices available | grep -F "    $NAME (" | tail -1 |
  sed -E 's/.*\(([0-9A-F-]{36})\).*/\1/')
if [[ -z "$UDID" ]]; then
  echo "No available simulator named \"$NAME\"" >&2
  exit 1
fi

xcrun simctl boot "$UDID" 2>/dev/null || true
xcrun simctl bootstatus "$UDID" -b >/dev/null
xcrun simctl ui "$UDID" appearance light
# Apple's classic clean status bar: 9:41, full signal, full battery.
xcrun simctl status_bar "$UDID" override --time "9:41" \
  --dataNetwork wifi --wifiMode active --wifiBars 3 \
  --cellularMode active --cellularBars 4 \
  --batteryState charged --batteryLevel 100

mkdir -p "$OUT"
: > "$OUT/run.log"
echo "$NAME ($UDID) -> $OUT"

# The first simulator build compiles every pod and can take longer than the
# test runner's 12-minute loading limit, so timeouts are off.
flutter test integration_test/appstore_screenshots_test.dart -d "$UDID" \
  --ignore-timeouts \
  --dart-define=USE_FIREBASE_EMULATORS=true --dart-define=SCREENSHOTS=true 2>&1 |
  while IFS= read -r line; do
    printf '%s\n' "$line" >> "$OUT/run.log"
    case "$line" in
      *APPSTORE_SHOT:*)
        shot="${line##*APPSTORE_SHOT:}"
        shot="${shot%%[!a-z0-9_]*}"
        sleep 2
        if xcrun simctl io "$UDID" screenshot --type=png --mask=ignored \
          "$OUT/$shot.png" >/dev/null 2>&1; then
          echo "  saved $shot.png"
        else
          echo "  FAILED $shot.png"
        fi
        ;;
      *APPSTORE_SHOT_DONE*) echo "  all screens done" ;;
      *"Some tests failed"*|*"[E]"*) echo "  $line" ;;
    esac
  done

xcrun simctl status_bar "$UDID" clear
