#!/usr/bin/env bash
# Test DB app tests on one iOS simulator, against the LIVE project, in the
# "Test DB - for testing" branch only (the tests stop if the signed-in admin
# belongs to any other branch).
#
# Usage:
#   tool/testdb_ui.sh integration_test/testdb_explore_test.dart build/testdb/explore ["iPhone 16 Pro Max"]
#
# Writes to <out>:
#   run.log    the whole log (checks, screen texts, UI errors)
#   NNN_*.png  the simulator screen each time the test prints TESTDB_SHOT:<name>
#   run.mp4    a video of the simulator for the whole run (TESTDB_RECORD=0 to skip)
#   marks.txt  "<seconds into run.mp4> <name>" for each TESTDB_MARK:<name>
#   push.log   functions/scripts/testdb_push.js output, run on TESTDB_PUSH:<userId>
set -uo pipefail
export LANG=en_US.UTF-8 LC_ALL=en_US.UTF-8

TEST="${1:?test file}"
OUT="${2:?output folder}"
NAME="${3:-iPhone 16 Pro Max}"
RECORD="${TESTDB_RECORD:-1}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"

UDID=$(xcrun simctl list devices available | grep -F "    $NAME (" | head -1 |
  sed -E 's/.*\(([0-9A-F-]{36})\).*/\1/')
if [[ -z "$UDID" ]]; then
  echo "No available simulator named \"$NAME\"" >&2
  exit 1
fi
xcrun simctl boot "$UDID" 2>/dev/null || true
xcrun simctl bootstatus "$UDID" -b >/dev/null
xcrun simctl ui "$UDID" appearance light

mkdir -p "$OUT"
OUT="$(cd "$OUT" && pwd)"
: > "$OUT/run.log"
: > "$OUT/marks.txt"
: > "$OUT/push.log"
echo "$NAME ($UDID) -> $OUT"
now() { perl -MTime::HiRes=time -e 'printf "%.3f\n", time'; }
printf 'TESTDB_SIM:{"name":"%s","udid":"%s"}\n' "$NAME" "$UDID" >> "$OUT/run.log"

REC_PID=""
START=""
if [[ "$RECORD" == "1" ]]; then
  xcrun simctl io "$UDID" recordVideo --codec=h264 --force "$OUT/run.mp4" \
    > "$OUT/record.log" 2>&1 &
  REC_PID=$!
  for _ in $(seq 1 50); do
    grep -q "Recording started" "$OUT/record.log" 2>/dev/null && break
    sleep 0.1
  done
  START=$(now)
  echo "  recording $OUT/run.mp4"
fi
stop_recording() {
  if [[ -n "$REC_PID" ]] && kill -0 "$REC_PID" 2>/dev/null; then
    kill -INT "$REC_PID"
    wait "$REC_PID" 2>/dev/null
    echo "Video: $OUT/run.mp4"
  fi
  REC_PID=""
}
trap stop_recording EXIT

# The Test DB admin's sign-in, kept out of git (see testdb_login.example.json).
LOGIN="$ROOT/integration_test/testdb/testdb_login.json"
DEFINES=(--dart-define=TESTDB_LIVE=true)
if [[ -f "$LOGIN" ]]; then
  DEFINES+=(--dart-define-from-file="$LOGIN")
else
  echo "  no $LOGIN: admin sign-in steps will fail" >&2
fi

flutter test "$TEST" -d "$UDID" --ignore-timeouts "${DEFINES[@]}" 2>&1 |
  while IFS= read -r line; do
    printf '%s\n' "$line" >> "$OUT/run.log"
    case "$line" in
      *TESTDB_SHOT:*)
        shot="${line##*TESTDB_SHOT:}"
        shot="${shot%%[!a-z0-9_]*}"
        if xcrun simctl io "$UDID" screenshot --type=png --mask=ignored \
          "$OUT/$shot.png" >/dev/null 2>&1; then
          echo "  shot $shot"
        fi
        ;;
      *TESTDB_MARK:*)
        mark="${line##*TESTDB_MARK:}"
        mark="${mark%%[!A-Za-z0-9_]*}"
        if [[ -n "$START" ]]; then
          t=$(now)
          awk -v a="$t" -v b="$START" -v m="$mark" \
            'BEGIN { printf "%.2f %s\n", a - b, m }' >> "$OUT/marks.txt"
        fi
        ;;
      *TESTDB_PUSH:*)
        user="${line##*TESTDB_PUSH:}"
        user="${user%%[!A-Za-z0-9_]*}"
        echo "  push to $user"
        (cd "$ROOT/functions" && node scripts/testdb_push.js "$user") \
          >> "$OUT/push.log" 2>&1 &
        ;;
      *TESTDB_CHECK:FAIL*|*TESTDB_UIERROR*|*TESTDB_SUMMARY*|*TESTDB_DONE*|*TESTDB_DEVICE*|*TESTDB_PUSHGOT*)
        echo "  ${line##*TESTDB_}" | cut -c1-200
        ;;
      *"Some tests failed"*|*"All tests passed"*|*"Error:"*)
        echo "$line"
        ;;
    esac
  done
stop_recording
# Push sends still running finish within about a minute.
for _ in $(seq 1 90); do
  pgrep -f "scripts/testdb_push.js" >/dev/null || break
  sleep 1
done
if [[ -s "$OUT/push.log" ]]; then
  sed 's/^/PUSHLOG: /' "$OUT/push.log" >> "$OUT/run.log"
fi
echo "Log: $OUT/run.log"
