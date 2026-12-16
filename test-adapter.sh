#!/bin/bash
set -eu
cd "$(dirname "$0")"
clang -fobjc-arc Vendor/adapter/src/test/*.m -framework Foundation -framework MediaPlayer -o build/TestClient
/usr/bin/perl Cadence.app/Contents/Resources/mediaremote-adapter.pl "$PWD/Cadence.app/Contents/Frameworks/MediaRemoteAdapter.framework" "$PWD/build/TestClient" test
echo "Now Playing test passed"
sed "s/@(TEST_CLIENT_BUNDLE_ID)/@\"local.cadence.silentplayer\"/" Vendor/adapter/src/test/NowPlayingTest.m > build/Player.m
clang -fobjc-arc -IVendor/adapter/src/test Vendor/adapter/src/test/main.m build/Player.m -framework Foundation -framework MediaPlayer -o build/SilentPlayer
(sleep 6; echo cleanup) | build/SilentPlayer &
client=$!
sleep 1
Cadence.app/Contents/MacOS/Cadence --smoke-test --expect-test
wait "$client"
