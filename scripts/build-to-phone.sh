#!/usr/bin/env bash
# Builds the Debug app from this checkout and puts it on the iPhone that is
# plugged into this Mac:   bash scripts/build-to-phone.sh
#
# It exists because the three steps in CLAUDE.md -> Commands need two different
# ids for the same phone (xcodebuild wants the hardware UDID, devicectl wants the
# CoreDevice identifier), and copying them by hand out of two listings is where a
# build session usually goes wrong. On 2026-11-11 a pasted block of those commands
# also hung at zsh's `quote>` prompt: an interactive zsh does not treat `#` as a
# comment, so an apostrophe inside one opened a string. A script has neither
# problem. It changes nothing in git and writes only under build/, which is ignored.
#
# Installing a Debug build over the App Store copy keeps the student's data (same
# team, same App Group and Keychain); going back to the store copy means deleting
# the app. CLAUDE.md -> Commands says the same.
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.."
mkdir -p build
devices_json="build/devices.json"
log="build/phone-build.log"

if ! xcrun devicectl list devices --json-output "$devices_json" >/dev/null 2>&1; then
  echo "Could not list devices. Is Xcode installed and opened once on this Mac?" >&2
  exit 1
fi

# One line: UDID, CoreDevice identifier, name. A cabled iPhone is preferred to one
# seen over Wi-Fi, and an iPhone to an iPad, so the phone in your hand wins.
picked=$(/usr/bin/python3 - "$devices_json" <<'PY'
import json, sys

devices = json.load(open(sys.argv[1])).get("result", {}).get("devices", [])


def rank(d):
    hw = d.get("hardwareProperties", {})
    conn = d.get("connectionProperties", {})
    return (
        0 if conn.get("transportType") == "wired" else 1,
        0 if conn.get("tunnelState") == "connected" else 1,
        0 if hw.get("deviceType") == "iPhone" else 1,
    )


def is_simulator(d):
    # Since Xcode 27 devicectl lists Simulators beside real devices, with
    # platform "iOS", tunnelState "connected" and transportType "sameMachine".
    # On 2026-11-29 a Simulator named "iPhone 17" outranked the cabled iPhone 17
    # and the phone build was installed into it ("does not contain code for any
    # platform ... runnable on this device"). A Simulator is never the target.
    hw = d.get("hardwareProperties", {})
    conn = d.get("connectionProperties", {})
    return (
        hw.get("reality") == "virtual"
        or conn.get("transportType") == "sameMachine"
        or "simulator" in str(hw.get("platform", "")).lower()
    )


ios = [
    d
    for d in devices
    if d.get("hardwareProperties", {}).get("platform") == "iOS"
    and d.get("hardwareProperties", {}).get("udid")
    and d.get("identifier")
    and not is_simulator(d)
]
ios.sort(key=rank)
if ios:
    d = ios[0]
    name = d.get("deviceProperties", {}).get("name", "iPhone")
    conn = d.get("connectionProperties", {})
    state = conn.get("tunnelState") or "unknown"
    link = conn.get("transportType") or "none"
    print(d["hardwareProperties"]["udid"], d["identifier"], state, link, name, sep="\t")
PY
)

if [ -z "$picked" ]; then
  echo "No iPhone found. Plug it in, unlock it, tap Trust if it asks, then run this again." >&2
  echo "If it has never been used with Xcode on this Mac, open Xcode -> Window -> Devices and Simulators once." >&2
  exit 1
fi

IFS=$'\t' read -r udid device state link name <<<"$picked"
echo "Phone: $name (connection: $state, link: $link)"
echo "Building: $(git rev-parse --abbrev-ref HEAD) at $(git log -1 --format='%h %s')"

# The tunnel state of the chosen phone, asked again. devicectl remembers a phone
# it has paired with, so a phone that is unplugged or asleep is still listed
# (2026-11-12: "connection: unavailable, link: none", a full build, and then an
# install that could only fail).
phone_state() {
  xcrun devicectl list devices --json-output "$devices_json" >/dev/null 2>&1 || { echo unknown; return; }
  /usr/bin/python3 - "$devices_json" "$device" <<'PY'
import json, sys

devices = json.load(open(sys.argv[1])).get("result", {}).get("devices", [])
for d in devices:
    if d.get("identifier") == sys.argv[2]:
        print(d.get("connectionProperties", {}).get("tunnelState") or "unknown")
        break
else:
    print("unknown")
PY
}

if [ "$state" != "connected" ]; then
  echo "The phone is not connected right now. Plug it in and unlock it; the build starts anyway and the install waits for it."
fi
echo "Building (a first build takes several minutes; the full log is $log)..."

build_for() {
  xcodebuild -project LowHangingFruit.xcodeproj -scheme LowHangingFruit -configuration Debug \
    -destination "$1" -derivedDataPath build/dd -allowProvisioningUpdates build >"$log" 2>&1
}

# devicectl and xcodebuild find devices through different services, and they do
# not always agree: on 2026-11-11 devicectl listed the phone while xcodebuild's
# destination list held only the Mac and the simulators, not even the phone as
# "ineligible". A build for "any iPhone" needs no device at all and produces the
# same Debug-iphoneos/Smooth.app, so when xcodebuild cannot find the phone the
# build is tried that way and devicectl does the install. The by-id build is
# still tried first because it is the one that registers a phone this Mac has
# never built for.
set +e
build_for "id=$udid"
status=$?
if [ "$status" -ne 0 ] && grep -q "Unable to find a destination" "$log"; then
  cp "$log" build/phone-build-first-try.log
  echo "xcodebuild cannot see the phone itself. Building for any iPhone and installing after..."
  build_for "generic/platform=iOS"
  status=$?
fi
set -e
if [ "$status" -ne 0 ] || ! grep -q "BUILD SUCCEEDED" "$log"; then
  echo "The build failed. The errors:" >&2
  grep -E "error:|BUILD FAILED" "$log" | sort -u | tail -30 >&2
  # "Unable to find a destination" is not a compile error, and what xcodebuild
  # could build for is on the lines after it. The grep above drops those lines,
  # which on 2026-11-11 left the error ending at its colon with nothing after it.
  if grep -q "Unable to find a destination" "$log"; then
    echo "xcodebuild found no destination to build for. What it said:" >&2
    grep -A 25 "Unable to find a destination" "$log" | sed -n '2,26p' >&2
  fi
  exit 1
fi
echo "Built."

app="build/dd/Build/Products/Debug-iphoneos/Smooth.app"
install_log="build/phone-install.log"

# Up to two minutes for a phone that was unplugged or locked during the build.
waited=0
while [ "$(phone_state)" != "connected" ] && [ "$waited" -lt 120 ]; do
  if [ "$waited" -eq 0 ]; then
    echo "Waiting for the phone: plug it in, unlock it, tap Trust if it asks..."
  fi
  sleep 5
  waited=$((waited + 5))
done

# Never put an older build over a newer one (Marco's rule, 2026-10-30, after a
# 3.0.0 (11) debug build from a stale folder replaced his 3.4.0 (17)). The
# installed version is read off the phone; if it is newer than what was just
# built, stop. FORCE=1 overrides it on purpose. A phone that cannot be asked
# (locked, or an older devicectl) is reported and the install goes ahead, since
# the newest-build check is a guard against stale folders, not a lock.
built_version=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$app/Info.plist")
built_build=$(/usr/libexec/PlistBuddy -c "Print :CFBundleVersion" "$app/Info.plist")
apps_json="build/phone-apps.json"
installed=""
if xcrun devicectl device info apps --device "$device" --bundle-id com.lhf.lowhangingfruit \
     --json-output "$apps_json" >/dev/null 2>&1; then
  installed=$(/usr/bin/python3 - "$apps_json" <<'PY'
import json, sys
apps = json.load(open(sys.argv[1])).get("result", {}).get("apps", [])
for a in apps:
    if a.get("bundleIdentifier") == "com.lhf.lowhangingfruit":
        print(a.get("version") or "", a.get("bundleVersion") or "", sep="\t")
        break
PY
)
fi
if [ -n "$installed" ]; then
  IFS=$'\t' read -r on_version on_build <<<"$installed"
  echo "On the phone: $on_version ($on_build). Built: $built_version ($built_build)."
  older=$(/usr/bin/python3 - "$on_version" "$on_build" "$built_version" "$built_build" <<'PY'
import sys
def key(version, build):
    parts = [int(p) if p.isdigit() else 0 for p in version.split(".")]
    return parts + [0] * (4 - len(parts)) + [int(build) if build.isdigit() else 0]
print("yes" if key(sys.argv[3], sys.argv[4]) < key(sys.argv[1], sys.argv[2]) else "no")
PY
)
  if [ "$older" = "yes" ] && [ "${FORCE:-0}" != "1" ]; then
    echo "Stopped: this build is older than the one on the phone. Build the newer line, or run with FORCE=1 to replace it anyway." >&2
    exit 1
  fi
else
  echo "Built: $built_version ($built_build). Could not read the version on the phone; installing anyway."
fi

# The install's output has a log of its own. It used to be appended to the build
# log and the failure message grepped that whole file for "error", which printed
# compiler notes about NSError parameters above devicectl's one real line.
echo "Installing..."
xcrun devicectl device install app --device "$device" "$app" >"$install_log" 2>&1 || {
  echo "The install failed. What devicectl said:" >&2
  grep -iE "error|not connected|unavailable|unlock|trust" "$install_log" | tail -8 >&2
  echo "The app is built, so the next run is quick. Plug the phone in, unlock it, tap Trust if it asks, then run this again." >&2
  exit 1
}
echo "Installed."

# A locked phone refuses the launch but keeps the install, so this is not an error.
if xcrun devicectl device process launch --device "$device" com.lhf.lowhangingfruit >>"$install_log" 2>&1; then
  echo "Launched on $name."
else
  echo "Installed, but the phone would not launch it (usually because it is locked). Open Smooth on the phone."
fi
