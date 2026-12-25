#!/bin/bash
set -euo pipefail
app="${1:?InchBar.app path required}"
[[ "$app" = */InchBar.app && ! -L "$app" ]]
test "$(plutil -extract CFBundleIdentifier raw "$app/Contents/Info.plist")" = "${INCHBAR_BUNDLE_ID:-io.github.imxiaoxiong.inchbar}"
test "$(plutil -extract CFBundleExecutable raw "$app/Contents/Info.plist")" = InchBar
codesign --force --timestamp=none --sign "${INCHBAR_SIGN_IDENTITY:--}" "$app"
bash "$(dirname "$0")/verify-identity.sh" "$app"
