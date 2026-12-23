#!/bin/bash
set -euo pipefail
pkg=${1:?Expected installer package}
check=$(mktemp -d "${TMPDIR:-/tmp}/volume-keys-verification.XXXXXXXX")
pkgutil --expand-full "$pkg" "$check/expanded"
root="$check/expanded"
component="$root/VolumeKeys.pkg"
app="$component/Payload/Volume Keys.app"
bin="$app/Contents/MacOS/VolumeKeys"
test -x "$bin"
codesign --verify --strict --verbose=2 "$app"
lipo "$bin" -verify_arch arm64 x86_64
[[ "$(plutil -extract CFBundleIdentifier raw -o - "$app/Contents/Info.plist")" == local.evan.VolumeKeys ]]
[[ "$(plutil -extract LSMinimumSystemVersion raw -o - "$app/Contents/Info.plist")" == 14.4 ]]
grep -q 'install-location="/Applications"' "$component/PackageInfo"
grep -q 'enable_currentUserHome="true"' "$root/Distribution"
grep -q 'enable_localSystem="false"' "$root/Distribution"
grep -q 'enable_anywhere="false"' "$root/Distribution"
for script in preinstall postinstall; do
    test -x "$component/Scripts/$script"
    bash -n "$component/Scripts/$script"
    cmp "$component/Scripts/$script" "$(dirname "$0")/scripts/$script"
done
for page in Welcome Finish; do
    test -s "$root/Resources/$page.rtf"
    textutil -convert txt -stdout "$root/Resources/$page.rtf" | grep -q 'Volume Keys'
done
echo "Verified app, architectures, scripts, installer screens and per-user destination."
