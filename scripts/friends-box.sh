#!/usr/bin/env bash
# "Two phones in a box": two simulators run the real app with friends on,
# against backend/scripts/serve-friends.ts on this Mac (in memory; no
# deployment, no real project). DEBUG builds only.
#
#   scripts/friends-box.sh up                 # server, build, install, launch
#   scripts/friends-box.sh code <email>       # the newest code "mailed" there
#   scripts/friends-box.sh relaunch alice|ben [extra launch args]
#   scripts/friends-box.sh state
#   scripts/friends-box.sh down               # stops the server only
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
BOX="$ROOT/build/friends-box"
PORT="${FRIENDS_BOX_PORT:-8787}"
URL="http://127.0.0.1:$PORT"
DENO="${DENO:-$HOME/.deno/bin/deno}"
BUNDLE="com.lhf.lowhangingfruit"
ALICE="68458DD1-F655-4000-A83D-F1F6EF517987"   # iPhone Air
BEN="E796D183-EEE0-4769-B1F0-427B29829E8A"     # iPhone 17
ALICE_PHONE="+1 215 555 0101"
BEN_PHONE="+1 215 555 0102"
CODES="$BOX/friends-box-codes.jsonl"
PIDFILE="$BOX/server.pid"
LOG="$BOX/server.log"

udid_for() {
  case "$1" in
    alice) echo "$ALICE" ;;
    ben) echo "$BEN" ;;
    *) echo "use alice or ben" >&2; exit 2 ;;
  esac
}

stop_server() {
  [ -f "$PIDFILE" ] || return 0
  local pid; pid="$(cat "$PIDFILE")"
  # Only the process this script started, and only if it is still that one.
  if ps -p "$pid" -o command= 2>/dev/null | grep -q "serve-friends.ts"; then kill "$pid"; fi
  rm -f "$PIDFILE"
}

start_server() {
  stop_server
  sleep 1
  if curl -s -o /dev/null "$URL/_box/state"; then
    echo "port $PORT is already answering and it is not this script's server" >&2; exit 1
  fi
  : > "$CODES"
  ( cd "$ROOT/backend" && exec env -u SUPABASE_URL -u SUPABASE_SERVICE_ROLE_KEY nohup "$DENO" run --no-lock \
      --allow-net=127.0.0.1 --allow-env --allow-read --allow-write="$BOX" \
      scripts/serve-friends.ts --port "$PORT" --codes-file "$CODES" \
      --fixtures "$ROOT/backend/test/fixtures/friends-box" ) >> "$LOG" 2>&1 < /dev/null &
  echo $! > "$PIDFILE"
  for _ in $(seq 1 60); do
    curl -s -o /dev/null "$URL/_box/state" && return 0
    sleep 0.5
  done
  echo "the server did not start; see $LOG" >&2; exit 1
}

card() { # first last phone
  printf 'BEGIN:VCARD\r\nVERSION:3.0\r\nN:%s;%s;;;\r\nFN:%s %s\r\nTEL;TYPE=CELL:%s\r\nEND:VCARD\r\n' "$2" "$1" "$1" "$2" "$3"
}

launch() { # alice|ben [extra args]
  local who="$1"; shift
  local udid name past
  udid="$(udid_for "$who")"
  if [ "$who" = alice ]; then name="Alice Nguyen"; past=""; else name="Ben Carter"; past="CIS 1210-001 2025C"; fi
  xcrun simctl launch --terminate-running-process "$udid" "$BUNDLE" \
    -LHFDemoData -LHFFriendsBox "$URL/functions/v1" -LHFFriendsBoxUser "$who" \
    -LHFFriendsBoxName "$name" -LHFFriendsBoxPast "$past" "$@"
}

enroll() { # user json-courses
  curl -sf -X POST "$URL/_box/enroll" -H 'content-type: application/json' -d "{\"user\":\"$1\",\"courses\":$2}" > /dev/null
}

up() {
  mkdir -p "$BOX"
  start_server
  # Current classes come from the server's enrollments, which the real app
  # fills through `sync`; the box has no sync, so they are seeded here.
  enroll alice '[{"code":"CIS 1210","section":"001"},{"code":"ECON 0100","section":"001"}]'
  enroll ben '[{"code":"CIS 1210","section":"001"}]'

  for udid in "$ALICE" "$BEN"; do
    xcrun simctl boot "$udid" 2>/dev/null || true
    xcrun simctl bootstatus "$udid" -b > /dev/null
  done
  # Xcode 27 shows simulators in DeviceHub; older Xcodes in Simulator.
  open "$(xcode-select -p)/../Applications/DeviceHub.app" 2>/dev/null || open -a Simulator 2>/dev/null || echo "open DeviceHub or Simulator by hand to see the phones"

  echo "building (log: $BOX/build.log)"
  if ! xcodebuild -project "$ROOT/LowHangingFruit.xcodeproj" -scheme LowHangingFruit -configuration Debug \
      -destination 'generic/platform=iOS Simulator' -derivedDataPath "$BOX/dd" build > "$BOX/build.log" 2>&1; then
    grep -E "error:" "$BOX/build.log" | head -20 >&2; exit 1
  fi
  local app="$BOX/dd/Build/Products/Debug-iphonesimulator/Smooth.app"

  { card Ben Carter "$BEN_PHONE"; card Casey Placeholder "+1 215 555 0150"; card Jordan Invented "+1 215 555 0151"; } > "$BOX/alice.vcf"
  { card Alice Nguyen "$ALICE_PHONE"; card Alicia N "+1 215 555 0199"; } > "$BOX/ben.vcf"
  local photo
  photo="$(find "$ROOT/LowHangingFruitKit/Sources/LowHangingFruitUI/Resources" "$ROOT/App" -name '*.png' | head -1)"

  local who udid
  for who in alice ben; do
    udid="$(udid_for "$who")"
    xcrun simctl uninstall "$udid" "$BUNDLE" 2>/dev/null || true
    xcrun simctl install "$udid" "$app"
    # addmedia appends every time, so cards and the photo go in once per
    # simulator. Delete the marker after erasing a simulator.
    if [ ! -f "$BOX/seeded-$udid" ]; then
      xcrun simctl addmedia "$udid" "$BOX/$who.vcf"
      [ -n "$photo" ] && xcrun simctl addmedia "$udid" "$photo"
      touch "$BOX/seeded-$udid"
    fi
    xcrun simctl privacy "$udid" grant contacts "$BUNDLE"
    launch "$who"
  done

  cat <<MSG

alice (iPhone Air): phone $ALICE_PHONE, email alice@seas.upenn.edu
ben   (iPhone 17):  phone $BEN_PHONE, email ben@seas.upenn.edu
code:  scripts/friends-box.sh code <email>
log:   $LOG
MSG
}

code() {
  [ $# -eq 1 ] || { echo "usage: friends-box.sh code <email>" >&2; exit 2; }
  local found
  found="$(grep -F "\"email\":\"$(echo "$1" | tr '[:upper:]' '[:lower:]')\"" "$CODES" | tail -1 | sed -E 's/.*"code":"([0-9]{6})".*/\1/' || true)"
  [ -n "$found" ] || { echo "no code for $1" >&2; exit 1; }
  echo "$found"
}

cmd="${1:-}"; [ $# -gt 0 ] && shift
case "$cmd" in
  up) up ;;
  code) code "$@" ;;
  relaunch) [ $# -ge 1 ] || { echo "usage: friends-box.sh relaunch alice|ben [args]" >&2; exit 2; }; launch "$@" ;;
  state) curl -sf "$URL/_box/state"; echo ;;
  down) stop_server ;;
  *) echo "usage: friends-box.sh up|code <email>|relaunch alice|ben|state|down" >&2; exit 2 ;;
esac
