#!/bin/bash
# Validate the candidate against the installed application's actual designated requirement.
set -euo pipefail
installed="${1:?missing installed bundle}"
candidate="${2:?missing candidate bundle}"
for bundle in "$installed" "$candidate"; do
  test "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$bundle/Contents/Info.plist")" = "${INCHBAR_BUNDLE_ID:-io.github.imxiaoxiong.inchbar}" || exit 2
  /usr/bin/codesign --verify --strict --deep "$bundle"
done
requirement=$(/usr/bin/codesign -d -r- "$installed" 2>&1 | sed -n 's/^#\{0,1\} *designated => //p')
test -n "$requirement" || exit 2
/usr/bin/codesign --verify -R="$requirement" "$installed"
if ! /usr/bin/codesign --verify -R="$requirement" "$candidate"; then
  echo '方寸签名身份变化，录屏授权可能失效。当前安装未变。请优先使用与已安装版匹配的签名。' >&2
  exit 42
fi
echo '候选程序满足已安装版签名要求。更新后仍须在正式应用中实测 ⌥A。'
