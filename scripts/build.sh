#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
if [[ -z "${DEVELOPER_DIR:-}" && -d /Applications/Xcode.app ]]; then
    export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
fi
version="${MENUGROVE_VERSION:-0.1.0}"
[[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || { echo "Invalid version" >&2; exit 1; }
case "${1:-}" in
    --universal)
        mkdir -p .build/release-package
        app="$(mktemp -d "$PWD/.build/release-package/build.XXXXXX")/MenuGrove.app"
        binaries=()
        for arch in arm64 x86_64; do
            scratch="$PWD/.build/release-package/$arch"
            swift build -c release -j 3 --scratch-path "$scratch" --arch "$arch" --product MenuGrove
            bin="$(swift build -c release --scratch-path "$scratch" --arch "$arch" --show-bin-path)"
            binaries+=("$bin/MenuGrove")
        done
        mkdir -p "$app/Contents/MacOS"
        lipo -create "${binaries[@]}" -output "$app/Contents/MacOS/MenuGrove"
        ;;
    "")
        swift build -c release -j 3
        bin="$(swift build -c release --show-bin-path)"
        app="$PWD/.build/MenuGrove.app"
        mkdir -p "$app/Contents/MacOS"
        install -m 755 "$bin/MenuGrove" "$app/Contents/MacOS/MenuGrove"
        ;;
    *) echo "Usage: $0 [--universal]" >&2; exit 1 ;;
esac
mkdir -p "$app/Contents/Resources"
iconset="$PWD/.build/AppIcon.iconset"
swiftc scripts/AppIcon.swift Sources/MenuGrove/GroveMark.swift -o "$PWD/.build/render-icon"
"$PWD/.build/render-icon" "$iconset"
iconutil -c icns "$iconset" -o "$app/Contents/Resources/AppIcon.icns"
cat > "$app/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>io.github.elvesyuki.MenuGrove</string>
<key>CFBundleName</key><string>MenuGrove</string>
<key>CFBundleExecutable</key><string>MenuGrove</string>
<key>CFBundleIconFile</key><string>AppIcon.icns</string>
<key>CFBundleVersion</key><string>3</string>
<key>CFBundleShortVersionString</key><string>$version</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>LSMinimumSystemVersion</key><string>15.0</string>
<key>LSUIElement</key><true/>
</dict></plist>
PLIST
plutil -lint "$app/Contents/Info.plist"
codesign --force --sign - "$app"
codesign --verify --strict "$app"
echo "$app"
