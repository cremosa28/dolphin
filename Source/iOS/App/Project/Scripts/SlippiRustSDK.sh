#!/bin/bash
set -e
# Cargo passes the real rustc executable followed by its arguments.
rustc="$1"
shift
target=""
compile=0
next_target=0
for arg in "$@"; do
    if [ "$next_target" = 1 ]; then
        target="$arg"
        next_target=0
        continue
    fi
    case "$arg" in
        --target) next_target=1 ;;
        --target=*) target="${arg#--target=}" ;;
        --crate-name|--crate-name=*) compile=1 ;;
    esac
done
case "$target" in
    ""|*-apple-darwin)
        export SDKROOT="$SLIPPI_MACOS_SDK"
        unset IPHONEOS_DEPLOYMENT_TARGET TVOS_DEPLOYMENT_TARGET WATCHOS_DEPLOYMENT_TARGET
        linker="$SLIPPI_MACOS_CLANG"
        ;;
    aarch64-apple-ios)
        export SDKROOT="$SLIPPI_IOS_SDK"
        unset MACOSX_DEPLOYMENT_TARGET
        linker="$SLIPPI_IOS_CLANG"
        ;;
    *) exec "$rustc" "$@" ;;
esac
if [ "$compile" = 1 ]; then
    exec "$rustc" "$@" -C "linker=$linker" -C "link-arg=-isysroot" -C "link-arg=$SDKROOT"
fi
exec "$rustc" "$@"
