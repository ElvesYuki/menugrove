#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
if [[ -z "${DEVELOPER_DIR:-}" && -d /Applications/Xcode.app ]]; then
    export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
fi
version="${MENUGROVE_VERSION:-0.9.0}"
[[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || { echo "Invalid version" >&2; exit 1; }
# Preserve old tags. The 0.9.0 preview used build 9.9.0.
[[ "$version" =~ ^(0|[1-9][0-9]{0,2})\.(0|[1-9][0-9]?)\.(0|[1-9][0-9]?)$ ]] || exit 1
offset=10
if [[ "$version" =~ ^0\.8\. ]]; then offset=9; fi
if [[ "$version" =~ ^0\.7\. ]]; then offset=8; fi
if [[ "$version" =~ ^0\.6\. ]]; then offset=7; fi
if [[ "$version" =~ ^0\.5\. ]]; then offset=6; fi
if [[ "$version" =~ ^0\.4\. ]]; then offset=5; fi
if [[ "$version" =~ ^0\.[0-3]\. ]]; then offset=4; fi
build_version="$((offset + ${version%%.*})).${version#*.}"
public_key="$(cat scripts/update-public-key.txt)"
[[ "$public_key" =~ ^[A-Za-z0-9+/]{43}=$ ]] || exit 1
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
        scratch="$PWD/.build"
        swift build -c release -j 3
        bin="$(swift build -c release --show-bin-path)"
        app="$PWD/.build/MenuGrove.app"
        mkdir -p "$app/Contents/MacOS"
        install -m 755 "$bin/MenuGrove" "$app/Contents/MacOS/MenuGrove"
        ;;
    *) echo "Usage: $0 [--universal]" >&2; exit 1 ;;
esac
mkdir -p "$app/Contents/Resources" "$app/Contents/Frameworks"
xcrun xcstringstool compile Resources/Localizable.xcstrings --output-directory "$app/Contents/Resources" --serialization-format binary
for language in zh-Hans zh-Hant en ja; do
    test -s "$app/Contents/Resources/$language.lproj/Localizable.strings"
done
sdk="$scratch/artifacts/menugrove/Sparkle"
framework="$sdk/Sparkle.xcframework/macos-arm64_x86_64/Sparkle.framework"
ditto "$framework" "$app/Contents/Frameworks/Sparkle.framework"
cp "$sdk/LICENSE" "$app/Contents/Resources/Sparkle-LICENSE.txt"
iconset="$PWD/.build/AppIcon.iconset"
swiftc scripts/AppIcon.swift Sources/MenuGrove/GroveMark.swift -o "$PWD/.build/render-icon"
"$PWD/.build/render-icon" "$iconset"
iconutil -c icns "$iconset" -o "$app/Contents/Resources/AppIcon.icns"
cat > "$app/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleDevelopmentRegion</key><string>zh-Hans</string>
<key>CFBundleIdentifier</key><string>io.github.elvesyuki.MenuGrove</string>
<key>CFBundleName</key><string>MenuGrove</string>
<key>CFBundleExecutable</key><string>MenuGrove</string>
<key>CFBundleIconFile</key><string>AppIcon.icns</string>
<key>CFBundleVersion</key><string>$build_version</string>
<key>CFBundleShortVersionString</key><string>$version</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>LSMinimumSystemVersion</key><string>15.0</string>
<key>SUFeedURL</key><string>https://github.com/ElvesYuki/menugrove/releases/latest/download/appcast.xml</string>
<key>SUPublicEDKey</key><string>$public_key</string>
<key>SUEnableAutomaticChecks</key><true/>
<key>SUScheduledCheckInterval</key><integer>86400</integer>
<key>SUAllowsAutomaticUpdates</key><false/>
<key>SUVerifyUpdateBeforeExtraction</key><true/>
<key>SURequireSignedFeed</key><true/>
<key>SURequireFeedBundleIdentifier</key><true/>
<key>SUSignedFeedFailureExpirationInterval</key><integer>0</integer>
<key>SUAllowsKeyRotationBeforeExtraction</key><false/>
<key>SUAllowsPackageUpdates</key><false/>
<key>LSUIElement</key><true/>
</dict></plist>
PLIST
plutil -lint "$app/Contents/Info.plist"
codesign --force --sign - "$app"
codesign --verify --deep --strict "$app"
echo "$app"
