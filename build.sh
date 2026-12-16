#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
export SDKROOT="$(xcode-select -p)/SDKs/MacOSX26.sdk"
export MACOSX_DEPLOYMENT_TARGET=14.0
export CLANG_MODULE_CACHE_PATH="$PWD/build/modules"
app="${CADENCE_APP:-$PWD/Cadence.app}"
resources="$app/Contents/Resources"
framework="$app/Contents/Frameworks/MediaRemoteAdapter.framework"
mkdir -p "$resources" "$framework/Versions/A/Resources" "$app/Contents/MacOS" build
cp Info.plist "$app/Contents/"
cp README.md "$resources/"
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
if [[ "${1:-}" == adapter ]]; then exit 0; fi
swiftc Tools/Icon.swift -o build/Icon
build/Icon "$resources/Cadence.icns"
swiftc -swift-version 5 -O Sources/*.swift -o "$app/Contents/MacOS/Cadence"
codesign --force -s - "$app"
codesign --verify --deep --strict "$app"
