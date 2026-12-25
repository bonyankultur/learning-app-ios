#!/bin/bash
# prove.sh <Student.app> <simulator id> <new folder> : shows what the app sends to the crash service, and proves that no private
# word and no typing field is in it. For a Debug build and a started simulator. Everything stays on this Mac.
#
# The app makes errors, log lines, numbers, pictures of the screen and one crash, with invented private texts in them. A receiver on
# this Mac takes the place of the service. GitHub runs it too, see "crash report" in ios-simulator-run.yml. A new iOS may only stand
# on the list in TelemetryScrubber after this script was green on it and a person has looked at each picture in <folder>/replay/frames.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd); simulator=$2; out=$3
mkdir "$out"; out=$(cd "$out" && pwd); work=$(mktemp -d); app="$work/Student.app"
cp -R "$1" "$app"
receiver=
trap 'kill $receiver 2>/dev/null || true; rm -rf "$work"' EXIT

plist() { /usr/libexec/PlistBuddy -c "$1" "$app/Info.plist"; }
for key in SentryDSN SentryEnvironment SentryReplayHost NSAppTransportSecurity:NSAllowsLocalNetworking NSAppTransportSecurity:NSAllowsArbitraryLoads; do
  plist "Delete $key" 2>/dev/null || true
done
plist 'Add SentryDSN string http://test@127.0.0.1:9009/1'
# The only environment that may send pictures of the screen, and the only school.
plist 'Add SentryEnvironment string owner-test'
plist 'Add SentryReplayHost string test.school'
plist 'Add NSAppTransportSecurity:NSAllowsLocalNetworking bool true'
plist 'Add NSAppTransportSecurity:NSAllowsArbitraryLoads bool true'
codesign --force --sign - --preserve-metadata=identifier,entitlements,flags "$app"
bundle_id=$(/usr/libexec/PlistBuddy -c 'Print CFBundleIdentifier' "$app/Info.plist")

python3 "$here/receiver.py" "$out/reports" & receiver=$!
# Nothing of an earlier start may be in the proof.
xcrun simctl uninstall "$simulator" "$bundle_id" 2>/dev/null || true
xcrun simctl install "$simulator" "$app"
pid=$(SIMCTL_CHILD_SCHOOL_TELEMETRY_TEST=1 xcrun simctl launch "$simulator" "$bundle_id" | awk '{print $NF}')
# The first start is slow on a standard Mac, so wait until the app really stops.
for _ in $(seq 1 90); do kill -0 "$pid" 2>/dev/null || break; sleep 3; done
if kill -0 "$pid" 2>/dev/null; then echo "::error::The app did not crash"; exit 1; fi
# The app's own uncovered pictures prove that the words and colours were there, which the replay must not show.
# All words are invented, so everybody may see both, and a person can lay them side by side.
cp -R "$(xcrun simctl get_app_container "$simulator" "$bundle_id" data)/tmp/proof-screens" "$out/screens" || mkdir "$out/screens"
# A crash is sent at the next start.
xcrun simctl launch "$simulator" "$bundle_id"
sleep 40

result=0
python3 "$here/receiver.py" --check "$out/reports" || result=1
xcrun swiftc "$here/read-pictures/main.swift" -o "$work/read-pictures"
echo "THE SCREENS AS THEY WERE"
"$work/read-pictures" "$out/screens" screens || { echo "::error::Not all proof screens could be read, so the proof says nothing"; result=1; }
echo "VIEWS THAT ARE COVERED WHOLE"
cat "$out/screens/covered.txt" || true
echo "THE REPLAY"
"$work/read-pictures" "$out/replay" replay || { echo "::error::The replay shows what it must not, or not what it must"; result=1; }
if [[ $result == 0 ]]; then echo "PROVEN. Now look at each picture in $out/replay/frames"; fi
exit "$result"
