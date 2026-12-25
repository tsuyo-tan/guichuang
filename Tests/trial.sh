#!/bin/bash
# Run against the installed build, after it has Accessibility permission.
set -euo pipefail
cd "$(dirname "$0")"
mode=--full
names=(DockWitness DockCheck)
case "${1:-}" in
    --single) mode=--single; names=(DockCheck); shift ;;
    --pair) mode=--pair; shift ;;
esac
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
for name in "${names[@]}"; do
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
    open --stdout "$work/$name.log" "$app" --args "$mode" "$work/stop"
    for i in {1..80}; do
        if grep -q '^ready$' "$work/$name.log" 2>/dev/null; then break; fi
        sleep 0.1
    done
    grep -q '^ready$' "$work/$name.log"
done
sleep 1
open -n -g --stdout "$work/trial.log" "$target" --args --check-test-windows "$mode"
for i in {1..112}; do
    if grep -Eq '(PASS|FAIL) fixtures' "$work/trial.log" 2>/dev/null; then break; fi
    sleep 0.25
done
for name in trial "${names[@]}"; do echo "$name"; cat "$work/$name.log"; done
grep -q 'PASS fixtures' "$work/trial.log"
if [[ "$mode" == --single ]]; then
    [[ $(grep -c '^min 1$' "$work/DockCheck.log") == 3 ]]
    [[ $(grep -c '^restore 1$' "$work/DockCheck.log") == 3 ]]
    grep -q '^delayed focus while key$' "$work/DockCheck.log"
    if grep -Eq '^(hidden|.* write)$' "$work/DockCheck.log"; then exit 1; fi
    echo "PASS three single-window cycles without redundant focus, main or raise operations"
    exit 0
fi
expected=$(awk '/^expected first / {print $3}' "$work/trial.log")
# AX completion times alone do not describe the animation's stacking order.
grep -Eq "^PASS window order .*original $expected$" "$work/DockCheck.log"
echo "PASS the original window stayed above the other windows during restore"
if [[ "$mode" == --pair ]]; then
    for name in "${names[@]}"; do
        [[ $(grep -c '^min 1$' "$work/$name.log") == 1 ]]
        [[ $(grep -c '^restore 1$' "$work/$name.log") == 1 ]]
        if grep -q '^hidden$' "$work/$name.log"; then exit 1; fi
    done
    echo "PASS one window per application"
    exit 0
fi
# The final round leaves both unrelated windows in the Dock until fixture exit.
[[ $(grep -c '^min 1$' "$work/DockWitness.log") == 2 ]]
[[ $(grep -c '^restore 1$' "$work/DockWitness.log") == 1 ]]
first=$(grep -c '^min 1$' "$work/DockCheck.log")
second=$(grep -c '^min 2$' "$work/DockCheck.log")
[[ "$first $second" == "6 3" || "$first $second" == "3 6" ]]
for number in 1 2; do
    min=$(grep -c "^min $number$" "$work/DockCheck.log")
    restored=$(grep -c "^restore $number$" "$work/DockCheck.log")
    [[ "$min $restored" == "6 6" || "$min $restored" == "3 2" ]]
done
[[ $(grep -c '^min 3$' "$work/DockCheck.log") == 1 ]]
if grep -Eq '^(hidden|restore 3)$' "$work/DockCheck.log" "$work/DockWitness.log"; then exit 1; fi
echo "PASS independent AppKit event counts"
