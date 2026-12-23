#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
out=".build/Volume Keys.app"
mkdir -p "$out/Contents/MacOS"
plutil -lint Info.plist
cp Info.plist "$out/Contents/"
xcrun clang -Wall -Werror -O2 -fobjc-arc -mmacosx-version-min=14.4 \
    -framework AppKit -framework QuartzCore -framework CoreAudio \
    -framework ApplicationServices -framework IOKit Sources/*.m -o "$out/Contents/MacOS/VolumeKeys"
codesign --force --options runtime --sign "${SIGN_IDENTITY:--}" "$out"
codesign --verify --strict --verbose=2 "$out"
