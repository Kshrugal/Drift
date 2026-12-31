set -eu
export SDKROOT="$(xcode-select -p)/SDKs/MacOSX26.sdk"
export MACOSX_DEPLOYMENT_TARGET=14.0 CLANG_MODULE_CACHE_PATH="$PWD/.build/modules"
mkdir -p .build
