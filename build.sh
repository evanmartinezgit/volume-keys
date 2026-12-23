#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
out="${BUILD_DIR:-.build}/Volume Keys.app"
arch_args=()
if [[ "${UNIVERSAL:-0}" == 1 ]]; then
    arch_args=(-arch arm64 -arch x86_64)
fi
mkdir -p "$out/Contents/MacOS"
plutil -lint Info.plist
cp Info.plist "$out/Contents/"
xcrun clang ${arch_args[@]+"${arch_args[@]}"} -Wall -Werror -O2 -fobjc-arc -mmacosx-version-min=14.4 \
    -framework AppKit -framework QuartzCore -framework CoreAudio \
    -framework ApplicationServices -framework IOKit Sources/*.m -o "$out/Contents/MacOS/VolumeKeys"
codesign --force --options runtime --sign "${SIGN_IDENTITY:--}" "$out"
codesign --verify --strict --verbose=2 "$out"
