#!/bin/sh
# Cross-build swift-foundation's macro plugin FoundationMacros (#Predicate, #Expression, #bundle)
# to run on RenkuOS (aarch64-unknown-haiku), and install it into the RenkuOS-hosted toolchain as
# build/haiku-arm64-toolchain/usr/lib/swift/host/plugins/libFoundationMacros.so, beside the stdlib's
# libSwiftMacros.so, where swift-frontend looks for library plugins by default.
# A library plugin, built like the stdlib's: it links the swift-syntax libraries for plugins that
# scripts/build-swift-compiler-haiku.sh built for Haiku (lib/swift/host/libSwift*.so, imported
# through that build's SwiftSyntaxConfig.cmake), the same copy the compiler's in-process plugin
# server and swift-plugin-server load, so the macro types it hands them are their own swift-syntax's
# (a second, static swift-syntax is what made Xcode's plugin server reject them, see
# build-foundation-haiku.sh). Its RUNPATH ($ORIGIN/../../../swift/haiku:$ORIGIN/..) comes from
# FoundationMacros' own CMakeLists.
# This is separate from the macOS executable plugin of build-foundation-haiku.sh
# (build/haiku-arm64-sdk/usr/lib/swift/host/plugins/FoundationMacros), which swiftc-haiku.sh uses
# for cross builds on this Mac; that one is left alone.
# Needs: scripts/build-swift-compiler-haiku.sh done (its build tree and installed toolchain), Xcode.
# Re-running reuses the build tree; delete build/foundation-macros-haiku-arm64 for a clean build.
# Test: tests/native-swift/run.sh predicate.
set -eu
root=$(cd "$(dirname "$0")/.." && pwd)
sysroot=$root/sysroot/haiku-arm64
build=$root/build/foundation-macros-haiku-arm64
syntax=$root/build/swift-haiku-arm64/cmake/modules
prefix=$root/build/haiku-arm64-toolchain/usr
llvm_bin=$root/build/host-llvm/bin
export PATH="$root/build/host-tools/bin:$llvm_bin:$PATH"

df -h "$root"
[ -f "$syntax/SwiftSyntaxConfig.cmake" ] && [ -x "$prefix/bin/swift-frontend" ] ||
	{ echo "no Haiku swift-syntax in $syntax: run build-swift-compiler-haiku.sh first" >&2; exit 1; }

if ! mount | grep -q " on $sysroot "; then
	hdiutil attach -quiet -nobrowse -mountpoint "$sysroot" "$root/sysroot.sparseimage"
fi

# Not FoundationMacros_BuildLocalExecutable, so the CMakeLists builds the SHARED library with
# FOUNDATION_MACROS_LIBRARY (no @main) and installs it into lib/swift/host/plugins.
cmake -G Ninja -S "$root/swift-foundation/Sources/FoundationMacros" -B "$build" \
	-DCMAKE_BUILD_TYPE=Release \
	-DCMAKE_SYSTEM_NAME=Haiku -DCMAKE_SYSTEM_PROCESSOR=aarch64 \
	-DCMAKE_Swift_COMPILER="$root/scripts/swiftc-haiku.sh" \
	-DCMAKE_Swift_COMPILER_TARGET=aarch64-unknown-haiku \
	-DCMAKE_INSTALL_PREFIX="$prefix" \
	-DSwiftSyntax_DIR="$syntax"
ninja -C "$build" install
"$llvm_bin/llvm-readelf" -d "$prefix/lib/swift/host/plugins/libFoundationMacros.so" |
	grep -E 'NEEDED|SONAME|RUNPATH'
ls -l "$prefix/lib/swift/host/plugins"
