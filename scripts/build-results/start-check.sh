#!/bin/bash
# start-check.sh <Student.app for a simulator> : starts the app two times in the newest iPhone simulator of this Mac. Red if it ends by itself,
# if it leaves a crash report, or if its screen is empty. A test of the code does not see such faults: iOS can stop an app before its first line.
# Nobody logs in here, so this says nothing about the pages after the login. No picture leaves the Mac.
set -uo pipefail
app=$1; work=$(mktemp -d); trap 'rm -rf "$work"' EXIT; bad=0
problem() { echo "::error::PROBLEM $*"; bad=1; }
bundle=$(plutil -extract CFBundleIdentifier raw "$app/Info.plist") || exit 2
chosen=$(xcrun simctl list devices available -j | jq -r '
  [.devices | to_entries[] | select(.key | test("SimRuntime\\.iOS-"))
    | (.key | capture("iOS-(?<system>[0-9-]+)$").system | split("-") | map(tonumber)) as $system
    | .value[] | select(.name | startswith("iPhone")) | {$system, udid, name}]
  | sort_by(.system) | last // empty | "\(.udid) iOS \(.system | map(tostring) | join(".")), \(.name)"')
[[ -n "$chosen" ]] || { problem "no iPhone simulator on this Mac"; exit 1; }
id=${chosen%% *}; echo "SIMULATOR ${chosen#* }"
touch "$work/begin"
xcrun simctl bootstatus "$id" -b > "$work/boot" 2>&1 || { tail -3 "$work/boot"; problem "the simulator does not start"; exit 1; }
xcrun simctl install "$id" "$app" || { problem "the app can not be installed"; exit 1; }

for start in 1 2; do
  answer=$(xcrun simctl launch "$id" "$bundle") || { problem "start $start: refused"; continue; }
  process=${answer##*: }
  sleep 30
  kill -0 "$process" 2>/dev/null || { problem "start $start: the app has ended by itself"; continue; }
  xcrun simctl io "$id" screenshot --type=bmp "$work/$start.bmp" > /dev/null 2>&1 || { problem "start $start: no picture of the screen"; continue; }
  # The bars of the system at the top and the bottom do not count.
  colors=$(python3 -I - "$work/$start.bmp" <<'PYTHON'
import struct, sys
data = open(sys.argv[1], 'rb').read()
begin, = struct.unpack_from('<I', data, 10)
width, height, _, bits = struct.unpack_from('<iiHH', data, 18)
size = bits // 8
line = (width * size + 3) // 4 * 4
rows = range(abs(height) // 8, abs(height) * 7 // 8)
print(len({data[i:i + 3] for y in rows for i in range(begin + y * line, begin + y * line + width * size, size)}))
PYTHON
  )
  echo "START $start: runs after 30 seconds, $colors colors on the screen"
  [[ "${colors:-0}" -ge 10 ]] || problem "start $start: the screen is empty"
  xcrun simctl terminate "$id" "$bundle"
done

# The system writes a report some seconds after the crash.
sleep 10
while IFS= read -r report; do
  problem "a crash report: $(basename "$report")"
  python3 -I - "$report" <<'PYTHON'
import json, sys
body = json.loads(open(sys.argv[1], encoding='utf-8').read().split('\n', 1)[1])
print('EXCEPTION', body.get('exception'), body.get('termination', {}).get('indicator'))
print('WORDS', body.get('asi'))
images = body.get('usedImages', [])
for frame in (body.get('lastExceptionBacktrace') or body['threads'][body.get('faultingThread', 0)]['frames'])[:25]:
    print(' ', images[frame['imageIndex']].get('name'), frame.get('symbol', frame.get('imageOffset')))
PYTHON
done < <(find "$HOME/Library/Logs/DiagnosticReports" -name 'Student*.ips' -newer "$work/begin" 2>/dev/null)
xcrun simctl shutdown "$id" 2>/dev/null
if [[ $bad == 0 ]]; then echo "BOTH STARTS OK"; fi
exit $bad
