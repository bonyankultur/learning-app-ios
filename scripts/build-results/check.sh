#!/bin/bash
# check.sh <products folder> [--finished] [--test-menu] : looks at a built app and prints each PROBLEM. One problem makes the run red.
#   --finished    the app that a run gives back: only Swedish, with its dSYM files (iPhone), with a valid local signature (simulator)
#   --test-menu   the app may hold the test menu
set -uo pipefail
here=$(cd "$(dirname "$0")" && pwd); products=$1; shift; finished=; scan=(--before-dressing)
for option in "$@"; do
  case "$option" in --finished) finished=1 ;; --test-menu) scan+=(--owner-test) ;; *) echo "unknown option $option"; exit 2 ;; esac
done
app="$products/Student.app"; work=$(mktemp -d); trap 'rm -rf "$work"' EXIT; bad=0
problem() { echo "::error::PROBLEM $*"; bad=1; }
uuid() { dwarfdump --uuid "$1" 2>/dev/null | awk '{print $2}'; }
kind=${products##*-}
[[ "$kind" == iphoneos || "$kind" == iphonesimulator ]] || { echo "unknown products folder"; exit 2; }
[[ -d "$app" ]] || { problem "no Student.app"; exit 1; }

# iOS 27 stops an app at its start if it was built with Xcode 27 and has no scene.
plutil -extract UIApplicationSceneManifest xml1 -o /dev/null "$app/Info.plist" || problem "no UIApplicationSceneManifest"

for name in Core TeacherKit ParentKit; do
  [[ -f "$app/Frameworks/$name.framework/$name" ]] || problem "no $name"
done

# Each program in the app, also those of the packages: a crash in one without its dSYM file can not be read.
count=0
for part in "$app" "$app"/Frameworks/*.framework "$app"/PlugIns/*.appex; do
  [[ -d "$part" ]] || continue
  count=$((count + 1))
  file=$(basename "$part"); name=${file%.*}; program="$part/$name"
  id=$(uuid "$program")
  echo "UUID $name $id $(wc -c < "$program" | tr -d ' ') bytes"
  if [[ -n $finished && $kind == iphoneos ]]; then
    [[ -n "$id" && "$(uuid "$products/$file.dSYM/Contents/Resources/DWARF/$name")" == "$id" ]] || problem "$file: no dSYM file with the same UUID"
  fi
  [[ "$(lipo -archs "$program" | tr -d ' ')" == arm64 ]] || problem "$file: not only arm64"
  # Into a file first: with a pipe, an early end of grep looks like a fault of the first program.
  otool -l "$program" > "$work/parts" || problem "$file: can not be read"
  if grep -iqE 'name __llvm_(prf|cov)' "$work/parts"; then problem "$file: the counters of the unit tests are in it"; fi
done
all=$(find "$app" -type f -exec file {} + | grep -c 'Mach-O')
[[ "$all" == "$count" ]] || problem "$all programs are in the app, but only $count were looked at"

keys=$(find "$app" \( -name '*.mobileprovision' -o -name '*.p12' -o -name '*.p8' -o -name '*.pem' -o -name '*.key' -o -name '*.cer' \))
[[ -z "$keys" ]] || problem "a profile or a key is inside: $(basename "$(head -1 <<< "$keys")")"

if [[ -n $finished ]]; then
  languages=$(find "$app" -maxdepth 1 -name '*.lproj' ! -name sv.lproj ! -name Base.lproj)
  [[ -d "$app/sv.lproj" && -z "$languages" ]] || problem "not only Swedish: $(wc -l <<< "$languages" | tr -d ' ') other languages"
  [[ "$(plutil -extract CFBundleDevelopmentRegion raw "$app/Info.plist")" == sv ]] || problem "the first language is not Swedish"
fi
if [[ $kind == iphonesimulator ]]; then
  codesign --verify --deep --strict "$app" || problem "the local signature is broken"
fi

# An update from upstream can bring back a link to a foreign company. The test menu may only be in an app that was asked for with it.
python3 -I -B "$here/../check-independence.py" "$app" "${scan[@]}" || problem "the scan of the app"
if [[ $bad == 0 ]]; then echo "ALL POINTS OK"; fi
exit $bad
