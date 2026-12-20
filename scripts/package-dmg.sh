#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
tag="${1:?Usage: scripts/package-dmg.sh vMAJOR.MINOR.PATCH}"
[[ "$tag" =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]] || { echo "Invalid release tag" >&2; exit 1; }
export MENUGROVE_VERSION="${tag#v}"
out="$PWD/.build/dist"
mkdir -p "$out"
log="$(mktemp "$PWD/.build/package.XXXXXX")"
./scripts/build.sh --universal | tee "$log"
app="$(tail -1 "$log")"
work="$(dirname "$app")"
mkdir "$work/image" "$work/mount"
ditto "$app" "$work/image/MenuGrove.app"
ln -s /Applications "$work/image/Applications"
dmg="$out/MenuGrove.dmg"
hdiutil create -ov -fs HFS+ -volname MenuGrove -srcfolder "$work/image" -format UDZO "$dmg"
hdiutil verify "$dmg"
hdiutil attach -readonly -nobrowse -mountpoint "$work/mount" "$dmg"
trap 'hdiutil detach "$work/mount"' EXIT
bundle="$work/mount/MenuGrove.app"
binary="$bundle/Contents/MacOS/MenuGrove"
test "$(readlink "$work/mount/Applications")" = /Applications
test -x "$binary"
test -s "$bundle/Contents/Resources/AppIcon.icns"
test "$(plutil -extract CFBundleShortVersionString raw "$bundle/Contents/Info.plist")" = "$MENUGROVE_VERSION"
archs="$(lipo -archs "$binary")"
echo "$archs"
[[ "$archs" == "arm64 x86_64" || "$archs" == "x86_64 arm64" ]]
test -x "$bundle/Contents/Frameworks/Sparkle.framework/Sparkle"
test "$(plutil -extract SUPublicEDKey raw "$bundle/Contents/Info.plist")" = "$(cat scripts/update-public-key.txt)"
codesign --verify --deep --all-architectures --strict --verbose "$bundle"
cmp "$app/Contents/MacOS/MenuGrove" "$binary"
(cd "$out" && shasum -a 256 MenuGrove.dmg > MenuGrove.dmg.sha256 && shasum -a 256 -c MenuGrove.dmg.sha256)
