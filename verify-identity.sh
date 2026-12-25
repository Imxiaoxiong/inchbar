#!/bin/bash
set -euo pipefail
app="${1:?InchBar.app path required}"
id="${INCHBAR_BUNDLE_ID:-io.github.imxiaoxiong.inchbar}"
test "$(plutil -extract CFBundleIdentifier raw "$app/Contents/Info.plist")" = "$id"
requirement="identifier \"$id\""
if [[ ${INCHBAR_SIGN_IDENTITY:-} =~ ^[[:xdigit:]]{40}$ ]]; then
  requirement="$requirement and certificate leaf = H\"$INCHBAR_SIGN_IDENTITY\""
fi
codesign --verify --strict --deep -R="$requirement" "$app"
