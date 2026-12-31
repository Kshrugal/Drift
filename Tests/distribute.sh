#!/bin/bash
# Explicit, credentialed release step. No submission during ordinary builds.
set -eu
cd "$(dirname "$0")/.."
: "${DEVELOPER_ID:?Supply a Developer ID Application identity}"
: "${NOTARY_PROFILE:?Supply a notarytool keychain profile}"
DRIFT_OUT=.build/distribution ./build.sh
cd .build/distribution
codesign -f --options runtime --timestamp -s "$DEVELOPER_ID" Drift.app/Contents/Frameworks/MediaRemoteAdapter.framework
codesign -f --options runtime --timestamp -s "$DEVELOPER_ID" Drift.app
codesign --verify --strict --deep Drift.app
ditto -c -k --keepParent Drift.app submission.zip
xcrun notarytool submit submission.zip --keychain-profile "$NOTARY_PROFILE" --wait
xcrun stapler staple Drift.app
xcrun stapler validate Drift.app
spctl -a -t exec -vv Drift.app
ditto -c -k --keepParent Drift.app Drift.zip
