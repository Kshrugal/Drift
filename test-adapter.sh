#!/bin/bash
set -eu
cd "$(dirname "$0")"
clang -fobjc-arc Vendor/adapter/src/test/*.m -framework Foundation -framework MediaPlayer -o .build/TestClient
/usr/bin/perl Drift.app/Contents/Resources/mediaremote-adapter.pl "$PWD/Drift.app/Contents/Frameworks/MediaRemoteAdapter.framework" "$PWD/.build/TestClient" test
echo "Now Playing test passed"
sed "s/@(TEST_CLIENT_BUNDLE_ID)/@\"local.drift.silentplayer\"/" Vendor/adapter/src/test/NowPlayingTest.m > .build/Player.m
clang -fobjc-arc -IVendor/adapter/src/test Vendor/adapter/src/test/main.m .build/Player.m -framework Foundation -framework MediaPlayer -o .build/SilentPlayer
(sleep 6; echo cleanup) | .build/SilentPlayer &
client=$!
sleep 1
/usr/bin/perl Drift.app/Contents/Resources/mediaremote-adapter.pl "$PWD/Drift.app/Contents/Frameworks/MediaRemoteAdapter.framework" get --no-artwork |
  /usr/bin/perl -MJSON::PP -0777 -e 'my $track = decode_json(<>); die "Unexpected track or duration" unless $track->{title} eq "Is It Broken Yet?" && $track->{duration} == 600; print "Live track and duration matched\n"'
wait "$client"
