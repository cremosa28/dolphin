#!/bin/bash

set -e

PATH="$PATH:/opt/homebrew/bin:/usr/local/bin"
if [ -n "${SLIPPI_RUST_BIN:-}" ]; then
    PATH="$SLIPPI_RUST_BIN:$PATH"
fi
export PATH

REPO_ROOT_DIR="$PROJECT_DIR/../../.."
CMAKE_BUILD_DIR="$REPO_ROOT_DIR/build-$PLATFORM_NAME-$DOL_CORE_BUILD_TARGET"

MACHINE_ARCH="$(arch)"

case $PLATFORM_NAME in
    iphoneos)
        PLATFORM=OS64
        PLATFORM_DEPLOYMENT_TARGET=$IPHONEOS_DEPLOYMENT_TARGET
        ;;
    iphonesimulator)
        if [ "$MACHINE_ARCH" = "arm64" ]; then
            PLATFORM=SIMULATORARM64
        else
            PLATFORM=SIMULATOR64
        fi

        PLATFORM_DEPLOYMENT_TARGET=$IPHONEOS_DEPLOYMENT_TARGET
        ;;
    appletvos)
        PLATFORM=TVOS
        PLATFORM_DEPLOYMENT_TARGET=$TVOS_DEPLOYMENT_TARGET
        ;;
    appletvsimulator)
        PLATFORM=SIMULATOR_TVOS
        PLATFORM_DEPLOYMENT_TARGET=$TVOS_DEPLOYMENT_TARGET
        ;;
    *)
        echo "Unknown platform \"$PLATFORM_NAME\""
        exit 1
        ;;
esac

if [ ! -d "$CMAKE_BUILD_DIR" ]; then
    mkdir "$CMAKE_BUILD_DIR"
fi

cd "$CMAKE_BUILD_DIR"

# Preserve upstream desktop cdylib; enable static linkage for the iOS build.
python3 "$REPO_ROOT_DIR/Source/iOS/App/Project/Scripts/PrepareSlippiRust.py" "$REPO_ROOT_DIR"

if [ ! -f "$CMAKE_BUILD_DIR/build.ninja" ]; then
  cmake "$REPO_ROOT_DIR" -G Ninja -DCMAKE_TOOLCHAIN_FILE="$REPO_ROOT_DIR/Externals/ios-cmake/ios.toolchain.cmake" -DPLATFORM=$PLATFORM -DDEPLOYMENT_TARGET=$PLATFORM_DEPLOYMENT_TARGET -DENABLE_VISIBILITY=ON -DENABLE_BITCODE=OFF -DENABLE_ARC=ON -DCMAKE_BUILD_TYPE=$DOL_CORE_BUILD_TARGET -DCMAKE_CXX_FLAGS="-fPIC" -DIOS=ON -DENABLE_ANALYTICS=NO -DUSE_SYSTEM_LIBS=OFF -DENABLE_TESTS=OFF -DCMAKE_POLICY_VERSION_MINIMUM=3.5
fi

# Xcode exports the iPhone SDK globally; Cargo also builds native macOS tools.
# CMake/Ninja C and C++ target commands already specify their iOS sysroot.
unset SDKROOT
if [ "$PLATFORM_NAME" = "iphoneos" ]; then
    # Resolve SDKs independently of the Xcode iPhone build environment.
    SLIPPI_MACOS_SDK="$(xcrun --sdk macosx --show-sdk-path)"
    SLIPPI_IOS_SDK="$(xcrun --sdk iphoneos --show-sdk-path)"
    SLIPPI_MACOS_CLANG="$(xcrun --sdk macosx --find clang)"
    SLIPPI_IOS_CLANG="$(xcrun --sdk iphoneos --find clang)"
    export SLIPPI_MACOS_SDK SLIPPI_IOS_SDK SLIPPI_MACOS_CLANG SLIPPI_IOS_CLANG
    test -d "$SLIPPI_MACOS_SDK/usr/lib"
    test -d "$SLIPPI_IOS_SDK/usr/lib"
    echo "Slippi Rust macOS SDK: $SLIPPI_MACOS_SDK"
    echo "Slippi Rust iOS SDK: $SLIPPI_IOS_SDK"
    export RUSTC_WRAPPER="$REPO_ROOT_DIR/Source/iOS/App/Project/Scripts/SlippiRustSDK.sh"
    chmod +x "$RUSTC_WRAPPER"
    # Test native linking and cross-compilation before building the full core.
    probe="$CMAKE_BUILD_DIR/.slippi-sdk-probe"
    mkdir -p "$probe/src"
    printf '[package]\nname = "slippi_sdk_probe"\nversion = "0.0.0"\nedition = "2021"\n[lib]\ncrate-type = ["staticlib"]\n[workspace]\n' > "$probe/Cargo.toml"
    printf 'fn main() {}\n' > "$probe/build.rs"
    printf 'pub fn sdk_probe() -> u32 { 1 }\n' > "$probe/src/lib.rs"
    cargo build --offline --manifest-path "$probe/Cargo.toml" --target aarch64-apple-ios --target-dir "$probe/target"
    echo "Slippi Rust native/iOS SDK preflight passed"
fi
ninja
