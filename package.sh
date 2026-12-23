#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p .build dist
work=$(mktemp -d "$PWD/.build/release.XXXXXXXX")
version=$(plutil -extract CFBundleShortVersionString raw -o - Info.plist)
name="Volume-Keys.pkg"
BUILD_DIR="$work/root" UNIVERSAL=1 ./build.sh
pkgbuild --root "$work/root" --component-plist packaging/components.plist \
    --install-location /Applications --identifier local.evan.VolumeKeys.installer \
    --version "$version" --scripts packaging/scripts "$work/VolumeKeys.pkg"
productbuild --distribution packaging/Distribution.xml --resources packaging/resources \
    --package-path "$work" "$work/$name"
./packaging/verify.sh "$work/$name"
(cd "$work" && shasum -a 256 "$name" > SHA256SUMS.txt)
mv "$work/$name" "$work/SHA256SUMS.txt" dist/
echo "Installer ready in dist/$name"
