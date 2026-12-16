#!/usr/bin/env bash
# App Review screen recording on one iOS simulator (Guideline 2.1). See
# docs/app_review_reply.md.
#
# Before running (from the project root):
#   1. Local Firebase copy WITH functions (Node 22). Hide the computer's
#      Google credentials so nothing can reach live services:
#        GOOGLE_APPLICATION_CREDENTIALS=/nonexistent \
#          firebase emulators:start --only auth,firestore,storage,functions \
#          --project balajipoints
#   2. Fictional demo data (run again right before recording, so today's
#      draw winner is today):
#        cd functions && FIRESTORE_EMULATOR_HOST=127.0.0.1:8080 \
#          FIREBASE_AUTH_EMULATOR_HOST=127.0.0.1:9099 \
#          FIREBASE_STORAGE_EMULATOR_HOST=127.0.0.1:9199 \
#          node scripts/appstore_screenshot_seed.js && cd ..
#
# Usage:
#   tool/appstore_review_video.sh "iPhone 16 Pro Max (iOS 26)" build/review_video
#
# The app is uninstalled first, so the video shows a real first launch.
# Output: <out>/balaji_points_app_review.mp4 (and the raw .mov).
set -uo pipefail
export LANG=en_US.UTF-8 LC_ALL=en_US.UTF-8

NAME="${1:?simulator name, e.g. \"iPhone 17 Pro\"}"
OUT="${2:?output folder}"
BUNDLE=com.balaji.points

UDID=$(xcrun simctl list devices available | grep -F "    $NAME (" | tail -1 |
  sed -E 's/.*\(([0-9A-F-]{36})\).*/\1/')
if [[ -z "$UDID" ]]; then
  echo "No available simulator named \"$NAME\"" >&2
  exit 1
fi

xcrun simctl boot "$UDID" 2>/dev/null || true
xcrun simctl bootstatus "$UDID" -b >/dev/null
open -a Simulator --args -CurrentDeviceUDID "$UDID"
xcrun simctl ui "$UDID" appearance light
xcrun simctl status_bar "$UDID" override --time "9:41" \
  --dataNetwork wifi --wifiMode active --wifiBars 3 \
  --cellularMode active --cellularBars 4 \
  --batteryState charged --batteryLevel 100
xcrun simctl uninstall "$UDID" "$BUNDLE" 2>/dev/null || true
# iOS keeps the Firebase sign-in in the keychain after an uninstall: an old
# admin session would skip sign-up and, after an emulator reset, leave
# Firestore "offline" (no branches to pick).
xcrun simctl keychain "$UDID" reset

mkdir -p "$OUT"
RAW="$OUT/raw.mov"
rm -f "$RAW"
: > "$OUT/run.log"
echo "$NAME ($UDID) -> $OUT"

# The read loop below runs in a subshell, so the recorder's pid is kept in a
# file: a failed test must still stop the recording.
PID_FILE="$OUT/record.pid"
rm -f "$PID_FILE"
start_recording() {
  [[ -s "$PID_FILE" ]] && return
  # The app was uninstalled above, so the Home Screen is showing: the video
  # starts there and then the app opens. (Do not bring up the Home Screen
  # here: if the app is already open, that sends it to the background.)
  xcrun simctl io "$UDID" recordVideo --codec=h264 --force "$RAW" \
    >> "$OUT/record.log" 2>&1 &
  echo $! > "$PID_FILE"
  echo "  recording (pid $!)"
}
stop_recording() {
  [[ -s "$PID_FILE" ]] || return 0
  local pid
  pid=$(cat "$PID_FILE")
  rm -f "$PID_FILE"
  kill -INT "$pid" 2>/dev/null
  # Let the recorder finish writing the file.
  for _ in $(seq 1 20); do kill -0 "$pid" 2>/dev/null || break; sleep 0.5; done
  echo "  recording stopped"
}
trap stop_recording EXIT

flutter test integration_test/appstore_review_video_test.dart -d "$UDID" \
  --ignore-timeouts \
  --dart-define=USE_FIREBASE_EMULATORS=true --dart-define=SCREENSHOTS=true 2>&1 |
  while IFS= read -r line; do
    printf '%s\n' "$line" >> "$OUT/run.log"
    case "$line" in
      # Built: start recording just before the app is installed and opened.
      *"Xcode build done"*) start_recording ;;
      *REVIEW_VIDEO_STEP:*|*REVIEW_VIDEO_MISS:*) echo "  ${line##*REVIEW_VIDEO_}" ;;
      *REVIEW_VIDEO_DONE*) sleep 2; stop_recording ;;
      *"Some tests failed"*|*"[E]"*) echo "  $line" ;;
    esac
  done
stop_recording

if [[ -s "$RAW" ]]; then
  # Smaller file for App Store Connect, with macOS's own converter (no
  # Homebrew needed): H.264 MP4, at most 1920 px on the long side.
  avconvert --source "$RAW" --preset Preset1920x1080 \
    --output "$OUT/balaji_points_app_review.mp4" --replace >/dev/null 2>&1 &&
    echo "  saved $OUT/balaji_points_app_review.mp4"
fi
xcrun simctl status_bar "$UDID" clear
