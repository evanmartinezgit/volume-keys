#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p .build
flags=(-ISources -Wall -Werror -fobjc-arc -mmacosx-version-min=14.4 -framework CoreAudio -framework AppKit -framework IOKit)
xcrun clang "${flags[@]}" Sources/Device.m Sources/Gain.m Tests/LogicTests.m -o .build/logic-test
.build/logic-test
if [[ "${1:-}" == "--monitor" ]];then
    xcrun clang "${flags[@]}" Sources/Device.m Tests/MonitorTest.m -o .build/monitor-test
    .build/monitor-test "${2:-}"
fi
