#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
id="${INCHBAR_BUNDLE_ID:-io.github.imxiaoxiong.inchbar}"
[[ "$id" =~ ^[a-zA-Z0-9-]+(\.[a-zA-Z0-9-]+)+$ ]] || { echo "Invalid bundle ID" >&2; exit 2; }
name="InchBar"
flags=()
opt=-O
if [[ ${1:-} == preview ]]; then
  name="InchBar Preview"; id="$id.preview"; flags=(-D PREVIEW Tests/Preview.swift Tests/ScreenTests.swift Tests/SettingsRows.swift Tests/StatusRing.swift)
  opt=-Onone
fi
cache="${INCHBAR_CACHE:-build/cache}"
app="build/$name.app"
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cat > "$app/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>$id</string>
<key>CFBundleName</key><string>$name</string>
<key>CFBundleDisplayName</key><string>$name</string>
<key>CFBundleExecutable</key><string>InchBar</string>
<key>CFBundleVersion</key><string>1</string>
<key>CFBundleShortVersionString</key><string>1.0.0</string>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>LSUIElement</key><true/>
<key>LSMultipleInstancesProhibited</key><true/>
<key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST
helpers="$app/Contents/Helpers"
resources="$app/Contents/Resources"
mkdir -p "$helpers" "build/$name.iconset"
swiftc -module-cache-path "$cache" Sources/Glyph.swift Sources/Icon.swift -o "build/$name-icon"
"build/$name-icon" "build/$name.iconset"
python3 Scripts/pack_icon.py "build/$name.iconset" "$resources/AppIcon.icns"
clang -fmodules -fmodules-cache-path="$cache" -I Vendor/m1ddc/headers Vendor/m1ddc/sources/*.m -framework CoreDisplay -o "$helpers/m1ddc"
codesign --force -s - "$helpers/m1ddc"
cp Vendor/m1ddc/LICENSE "$resources/m1ddc-LICENSE"
quota="${CODEXBAR_CLI_DIR-$HOME/.local/opt/codexbar-cli}"
catalog="build/$name-services.swift"
if [[ -n "$quota" && -x "$quota/CodexBarCLI" ]]; then
  cp Vendor/CodexBar-LICENSE "$resources/"
  test "$(cat "$quota/VERSION")" = 0.85.0 || test "$(cat "$quota/VERSION")" = v0.85.0
  cp "$quota/CodexBarCLI" "$helpers/"
  python3 Scripts/generate_catalog.py "$helpers/CodexBarCLI" "$catalog"
  cp "$quota/THIRD_PARTY_NOTICES" "$resources/"
  ditto "$quota/CodexBar_CodexBarCore.bundle" "$helpers/CodexBar_CodexBarCore.bundle"
  codesign --force -s - "$helpers/CodexBar_CodexBarCore.bundle"
else
  python3 Scripts/generate_catalog.py --empty "$catalog"
fi
clang -O2 -c Sources/Probe.c -o "build/$name.o"
swiftc "$opt" -whole-module-optimization -module-cache-path "$cache" -import-objc-header Sources/Probe.h Sources/Core.swift Sources/Projects.swift Sources/Store.swift Sources/Monitor.swift Sources/Trends.swift Sources/TrendViews.swift Sources/Home.swift Sources/Layout.swift Sources/Shots.swift Sources/Region.swift Sources/SelectionText.swift Sources/Capture.swift Sources/Panel.swift Sources/Controls.swift Sources/Console.swift Sources/Glyph.swift Sources/Personal.swift Sources/QuickTools.swift Sources/Dimming.swift Sources/NativeDisplay.swift Sources/Brightness.swift Sources/Resources.swift Sources/Quota.swift "build/$name-services.swift" Sources/ServiceManagementView.swift Sources/ServiceStatus.swift Sources/QuotaPanel.swift Sources/App.swift ${flags[@]+"${flags[@]}"} "build/$name.o" -framework IOKit -lsqlite3 -lz -o "$app/Contents/MacOS/InchBar"
if [[ "$name" = "InchBar" ]]; then
  bash Scripts/sign-release.sh "$app"
else
  codesign --force --timestamp=none --sign - "$app"
  codesign --verify --strict --deep "$app"
fi
