#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
output="$PWD/build"
mkdir -p "$output"
target="$(uname -m)-apple-macos14.0"
compile() { xcrun swiftc -swift-version 5 -target "$target" -warnings-as-errors "$@"; }
test_pair() {
    compile Sources/AppText.swift "Sources/$1.swift" "Tests/$2.swift" -o "$output/$2"
    "$output/$2"
}
case "${1:-}" in
    --windows)
        compile -D SELF_TEST Sources/WindowSwitch.swift Tests/LocalWindows.swift -o "$output/LocalWindows"
        "$output/LocalWindows"
        exit 0 ;;
    --test)
        test_pair WindowSwitch WindowTests
        test_pair DesktopHotKey HotKeyTests
        test_pair DockClicks DockClickTests
        compile -typecheck Sources/*.swift
        exit 0 ;;
    "") ;;
    *) echo "Usage: build.sh [--test|--windows]" >&2; exit 2 ;;
esac
dir="$(mktemp -d "$output/stage.XXXXXX")"
app="$dir/归窗.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
plutil -lint Info.plist
cp Info.plist "$app/Contents/"
cp LICENSE "$app/Contents/Resources/"
cp -R Resources/*.lproj "$app/Contents/Resources/"
swift Tools/Icon.swift "$dir/AppIcon.iconset"
iconutil -c icns "$dir/AppIcon.iconset" -o "$app/Contents/Resources/AppIcon.icns"
compile -O Sources/*.swift -o "$app/Contents/MacOS/Guichuang"
codesign --force --sign - --timestamp=none --options runtime "$app"
codesign --verify --strict "$app"
if [[ -e "$output/归窗.app" ]]; then mv "$output/归窗.app" "$dir/previous-build"; fi
mv "$app" "$output/"
echo "$output/归窗.app"
