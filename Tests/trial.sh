#!/bin/bash
# Run against the installed build, after it has Accessibility permission.
set -euo pipefail
cd "$(dirname "$0")"
target="${1:-$HOME/Applications/归窗.app}"
if [[ $# -eq 0 && ! -d "$target" ]]; then target="/Applications/归窗.app"; fi
[[ -x "$target/Contents/MacOS/Guichuang" ]]
[[ "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$target/Contents/Info.plist")" == org.guichuang.mac ]]
work="$(mktemp -d "${TMPDIR:-/tmp}/DockTrial.XXXXXX")"
trap 'touch "$work/stop"' EXIT
if pgrep -x DockCheck >/dev/null || pgrep -x DockWitness >/dev/null; then
    echo "A fixture is already running. Close it before retrying."
    exit 1
fi
xcrun swiftc -warnings-as-errors Fixtures.swift -o "$work/Fixture"
for name in DockWitness DockCheck; do
    app="$work/$name.app"
    mkdir -p "$app/Contents/MacOS"
    cp "$work/Fixture" "$app/Contents/MacOS/$name"
    cat > "$app/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>org.guichuang.test.$name</string>
<key>CFBundleName</key><string>$name</string>
<key>CFBundleExecutable</key><string>$name</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>NSPrincipalClass</key><string>NSApplication</string>
</dict></plist>
PLIST
    codesign --force --sign - --timestamp=none "$app"
    open --stdout "$work/$name.log" "$app" --args "$work/stop"
    sleep 0.8
done
sleep 1
open -n -g --stdout "$work/trial.log" "$target" --args --check-test-windows
for i in {1..80}; do
    if grep -Eq '(PASS|FAIL) fixtures' "$work/trial.log" 2>/dev/null; then break; fi
    sleep 0.25
done
for name in trial DockCheck DockWitness; do echo "$name"; cat "$work/$name.log"; done
grep -q 'PASS fixtures' "$work/trial.log"
for order in min restore; do
    [[ $(grep -c "^$order 1$" "$work/DockWitness.log") == 1 ]]
    first=$(grep -c "^$order 1$" "$work/DockCheck.log")
    second=$(grep -c "^$order 2$" "$work/DockCheck.log")
    [[ "$first $second" == "4 2" || "$first $second" == "2 4" ]]
done
[[ $(grep -c '^min 1$' "$work/DockCheck.log") == $(grep -c '^restore 1$' "$work/DockCheck.log") ]]
[[ $(grep -c '^min 3$' "$work/DockCheck.log") == 1 ]]
if grep -Eq '^(hidden|restore 3)$' "$work/DockCheck.log" "$work/DockWitness.log"; then exit 1; fi
echo "PASS independent AppKit event counts"
