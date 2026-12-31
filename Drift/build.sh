#!/bin/bash
set -eu
export SDKROOT="$(xcode-select -p)/SDKs/MacOSX26.sdk"
cd "$(dirname "$0")"
export MACOSX_DEPLOYMENT_TARGET=14.0
export CLANG_MODULE_CACHE_PATH="$PWD/.build/modules"
app="$PWD/${DRIFT_OUT:-.}/Drift.app"
mkdir -p .build "$app"/Contents/{MacOS,Resources}
resources="$app/Contents/Resources"
framework="$app/Contents/Frameworks/MediaRemoteAdapter.framework"
mkdir -p "$framework/Versions/A/Resources"
cp Vendor/adapter/{bin/mediaremote-adapter.pl,LICENSE} "$resources/"
(
cd Vendor/adapter
clang -O2 -dynamiclib -fobjc-arc -Iinclude -Isrc src/{adapter,utility,private}/*.m -framework Foundation -framework AppKit -framework UniformTypeIdentifiers -install_name @rpath/MediaRemoteAdapter.framework/Versions/A/MediaRemoteAdapter -o "$framework/Versions/A/MediaRemoteAdapter"
)
(
cd "$framework"
ln -sfn A Versions/Current
ln -sfn Versions/Current/MediaRemoteAdapter MediaRemoteAdapter
ln -sfn Versions/Current/Resources Resources
echo '{ CFBundleExecutable = MediaRemoteAdapter; CFBundleIdentifier = "com.vandenbe.MediaRemoteAdapter"; CFBundleVersion = "1"; CFBundlePackageType = FMWK; }' > Resources/Info.plist
plutil -convert xml1 Resources/Info.plist
codesign --force -s - .
)
swiftc Icon.swift -o .build/Icon
.build/Icon "$app"/Contents/Resources/Drift.icns
swiftc ${DRIFT_FLAGS:-} -swift-version 5 -O -strict-concurrency=complete -warnings-as-errors Sources/*.swift -o .build/Drift
cp Info.plist "$app"/Contents/
cp .build/Drift "$app"/Contents/MacOS/
codesign --force -s - "$app"
codesign --verify --strict "$app"
