#!/bin/sh
# Builds the Rust core as build/lib/liba2.a (and macapple2-cli).
#   scripts/build-core.sh              this Mac's architecture
#   PROFILE=quick scripts/build-core.sh  the same, in seconds, and a little slower to run
#   UNIVERSAL=1 scripts/build-core.sh  Apple silicon and Intel
set -e
cd "$(dirname "$0")/.."
export MACOSX_DEPLOYMENT_TARGET=26.0
mkdir -p build/lib build/bin
if [ -n "$UNIVERSAL" ]; then
    for t in aarch64-apple-darwin x86_64-apple-darwin; do cargo build --release --target $t -p a2-ffi -p macapple2-cli; done
    lipo -create target/aarch64-apple-darwin/release/liba2.a target/x86_64-apple-darwin/release/liba2.a -output build/lib/liba2.new
    lipo -create target/aarch64-apple-darwin/release/macapple2-cli target/x86_64-apple-darwin/release/macapple2-cli -output build/bin/macapple2-cli
else
    PROFILE=${PROFILE:-release}
    cargo build --profile "$PROFILE" -p a2-ffi -p macapple2-cli
    cp "target/$PROFILE/liba2.a" build/lib/liba2.new
    cp "target/$PROFILE/macapple2-cli" build/bin/
fi
# SwiftPM doesn't notice when a library it links changes, so make it link again.
if cmp -s build/lib/liba2.new build/lib/liba2.a; then
    rm build/lib/liba2.new
else
    mv build/lib/liba2.new build/lib/liba2.a
    rm -f .build/out/Products/*/MacApple2 .build/out/Products/*/macapple2-mcp
    rm -rf .build/out/Products/*/*.xctest
fi
