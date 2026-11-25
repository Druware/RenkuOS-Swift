#!/bin/sh
## @file build-xctest-haiku.sh
## @brief Cross-compile swift-corelibs-xctest for aarch64-unknown-haiku and install it.
##
## Builds XCTest on this Mac with swiftc-haiku.sh against the SDK build/haiku-arm64-sdk/usr and
## installs lib/swift/haiku/libXCTest.so and XCTest.swiftmodule/aarch64-unknown-haiku.{swiftmodule,
## swiftdoc} into it (upstream installs no .swiftinterface), where swiftc and SwiftPM find them with
## no flags. dispatch and Foundation come from their SDK build trees through dispatch_DIR and
## Foundation_DIR. If the RenkuOS-hosted toolchain build/haiku-arm64-toolchain/usr exists, the same
## files are copied into its lib/swift/haiku too (modules go there as in the SDK, not in aarch64/);
## build-swift-compiler-haiku.sh also copies them from the SDK when it rebuilds the toolchain.
## XCTest needs no Haiku patch: its sources have no OS conditional that leaves Haiku out.
## HAIKU_TLS=native builds against the native-TLS SDK instead (scripts/haiku-arm64-flags.sh) and
## leaves the toolchain alone, since the toolchain is built with emulated TLS.
## Needs: scripts/build-all.sh done (build-libdispatch-haiku.sh, build-corelibs-foundation-haiku.sh).
## Re-running reuses the build tree; delete build/xctest-haiku-arm64 for a clean build.
## Tests: tests/xctest/run.sh.
set -eu
root=$(cd "$(dirname "$0")/.." && pwd)
sysroot=$root/sysroot/haiku-arm64
. "$root/scripts/haiku-arm64-flags.sh"
build=$root/build/xctest-haiku-arm64$haiku_variant
prefix=$root/build/haiku-arm64$haiku_variant-sdk/usr
toolchain=$root/build/haiku-arm64-toolchain/usr
llvm_bin=$root/build/host-llvm/bin
export PATH="$root/build/host-tools/bin:$llvm_bin:$PATH"

df -h "$root"
[ -f "$prefix/lib/swift/haiku/libFoundation.so" ] ||
	{ echo "no Foundation in $prefix: run build-corelibs-foundation-haiku.sh first" >&2; exit 1; }

if ! mount | grep -q " on $sysroot "; then
	hdiutil attach -quiet -nobrowse -mountpoint "$sysroot" "$root/sysroot.sparseimage"
fi

# Linker flags go in through the custom HAIKU linker type, as in build-libdispatch-haiku.sh; Swift
# links get theirs from swiftc-haiku.sh. XCTest enables C only for a linker flag check.
cmake -G Ninja -S "$root/swift-corelibs-xctest" -B "$build" \
	-DCMAKE_BUILD_TYPE=Release -DBUILD_SHARED_LIBS=YES \
	-DCMAKE_SYSTEM_NAME=Haiku -DCMAKE_SYSTEM_PROCESSOR=aarch64 \
	-DCMAKE_SYSROOT="$sysroot" \
	-DCMAKE_C_COMPILER="$(xcrun -f clang)" -DCMAKE_C_COMPILER_TARGET=aarch64-unknown-haiku \
	-DCMAKE_C_FLAGS="$haiku_tls" \
	-DCMAKE_LINKER_TYPE=HAIKU \
	-DCMAKE_C_USING_LINKER_HAIKU="--ld-path=$llvm_bin/ld.lld $haiku_ldflags" \
	-DCMAKE_Swift_USING_LINKER_HAIKU= \
	-DCMAKE_Swift_COMPILER="$root/scripts/swiftc-haiku.sh" \
	-DCMAKE_Swift_COMPILER_TARGET=aarch64-unknown-haiku \
	-DCMAKE_INSTALL_PREFIX="$prefix" \
	-Ddispatch_DIR="$root/build/libdispatch-haiku-arm64$haiku_variant/build/cmake/modules" \
	-DFoundation_DIR="$root/build/corelibs-foundation-haiku-arm64$haiku_variant/cmake/modules" \
	-DENABLE_TESTING=NO
ninja -C "$build" install

lib=lib/swift/haiku
if [ -z "$haiku_variant" ] && [ -d "$toolchain/$lib" ]; then
	rm -rf "$toolchain/$lib/XCTest.swiftmodule"
	cp -R "$prefix/$lib/XCTest.swiftmodule" "$prefix/$lib/libXCTest.so" "$toolchain/$lib/"
	ls -l "$toolchain/$lib/libXCTest.so" "$toolchain/$lib/XCTest.swiftmodule"
fi
"$llvm_bin/llvm-readelf" -d "$prefix/$lib/libXCTest.so" | grep -E 'File:|NEEDED|SONAME|RUNPATH'
ls -l "$prefix/$lib/libXCTest.so" "$prefix/$lib/XCTest.swiftmodule"
du -sh "$build"
