#!/bin/bash
# Build a local drag-install DMG, then verify the embedded application read-only.
set -euo pipefail
cd "$(dirname "$0")/.."
work="${1:?请指定独立的打包目录}"
app="build/InchBar.app"
bash Scripts/verify-identity.sh "$app"
version=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$app/Contents/Info.plist")
[[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]
base="InchBar-$version-arm64"
dest="$PWD/releases/$version"
test ! -e "$dest/$base.dmg"
mkdir -p "$dest"
mkdir "$work" "$work/.payload.noindex" "$work/volume"
codesign --verify --deep --strict "$app"
ditto --noextattr --norsrc "$app" "$work/.payload.noindex/InchBar.app"
codesign --verify --deep --strict "$work/.payload.noindex/InchBar.app"
hdiutil create -quiet -volname "InchBar $version" -fs HFS+ -format UDZO -imagekey zlib-level=7 -srcfolder "$work/.payload.noindex" "$work/$base.dmg"
hdiutil verify "$work/$base.dmg"
hdiutil attach -readonly -nobrowse -noautoopen -mountpoint "$work/volume" "$work/$base.dmg"
trap 'hdiutil detach "$work/volume"' EXIT
embedded="$work/volume/InchBar.app"
codesign --verify --strict --deep "$embedded"
diff -qr "$app" "$embedded"
test "$(lipo -archs "$embedded/Contents/MacOS/InchBar")" = arm64
test "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$embedded/Contents/Info.plist")" = "${INCHBAR_BUNDLE_ID:-io.github.imxiaoxiong.inchbar}"
shasum -a 256 "$embedded/Contents/MacOS/InchBar"
hdiutil detach "$work/volume"
trap - EXIT
cp "$work/$base.dmg" "$dest/"
cmp "$work/$base.dmg" "$dest/$base.dmg"
cd "$dest"
shasum -a 256 "$base.dmg" >"$base.dmg.sha256"
shasum -a 256 -c "$base.dmg.sha256"
du -h "$base.dmg"
