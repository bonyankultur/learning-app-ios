#!/bin/bash
# keep-swedish.sh <app> : leaves only the Swedish texts in a built app.
# iOS then starts the app in Swedish on every phone. Before this, the app started in the phone's language, read the
# account's language after the login, and asked the person to close and open it again. The frameworks follow the app.
set -euo pipefail
app=$1
[[ -d "$app/sv.lproj" ]]
find "$app" -maxdepth 1 -name '*.lproj' ! -name sv.lproj ! -name Base.lproj -exec rm -r {} +
/usr/libexec/PlistBuddy -c 'Set CFBundleDevelopmentRegion sv' "$app/Info.plist" || /usr/libexec/PlistBuddy -c 'Add CFBundleDevelopmentRegion string sv' "$app/Info.plist"
/usr/libexec/PlistBuddy -c 'Delete CFBundleLocalizations' "$app/Info.plist" 2>/dev/null || true
