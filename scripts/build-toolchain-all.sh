#!/bin/sh
# Build the RenkuOS-hosted Swift toolchain (build/haiku-arm64-toolchain/usr) and its binary package
# (build/swift-6.4.3-aarch64-unknown-haiku.tar.xz) from scratch, running the scripts in order and
# stopping at the first one that fails: LLVM, clang and lld; swift-frontend with swift-syntax and the
# macro plugins (it copies the SDK into lib/swift/haiku); the FoundationMacros plugin; swift-driver
# (it must run after the compiler, whose install points swiftc and swift at swift-frontend); SwiftPM
# (it reuses swift-driver's build tree); then scripts/package-toolchain-haiku.sh. Each script reuses
# what an earlier run left in build/.
# The scripts run through sh, so a missing executable bit does not matter.
# Needs: the SDK (scripts/build-all.sh) and whatever each script's header lists.
# Test: tests/native-swift/run.sh.
set -eu
root=$(cd "$(dirname "$0")/.." && pwd)
sdk=$root/build/haiku-arm64-sdk/usr

[ -f "$sdk/lib/swift/haiku/libswiftCore.so" ] ||
	{ echo "no SDK in $sdk: run scripts/build-all.sh first" >&2; exit 1; }

for s in build-llvm-haiku build-swift-compiler-haiku build-foundation-macros-haiku \
	build-swift-driver-haiku build-swiftpm-haiku package-toolchain-haiku; do
	echo "==== $s.sh ($(date +%T))"
	sh "$root/scripts/$s.sh"
done
echo "==== build-toolchain-all.sh: done ($(date +%T))"
