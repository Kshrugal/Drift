#!/bin/bash
cd "$(dirname "$0")/.."
source Tests/env.sh
swiftc -O Sources/Playback.swift Tests/Stream.swift -o .build/stream
.build/stream
swiftc -O Sources/Playback.swift Tests/Churn.swift -o .build/churn
.build/churn
swiftc -swift-version 5 -typecheck -strict-concurrency=complete -warnings-as-errors Sources/*.swift
dir=.build/check
mkdir -p "$dir"/{.build,Drift.app/Contents/MacOS}
echo "Drift test document" > "$dir/.build/fixture.txt"
sed 's/local.drift.desktop/local.drift.debug/' Info.plist > "$dir/Drift.app/Contents/Info.plist"
swiftc -DDEBUG Sources/*.swift -o "$dir/Drift.app/Contents/MacOS/Drift"
codesign -fs - "$dir/Drift.app"
if [[ "${1:-}" == "--gui" ]]; then
  for mode in --island-test --palette-test --general; do
    "$dir/Drift.app/Contents/MacOS/Drift" --smoke "$mode"
  done
fi
