#!/bin/sh
# Cross-compile swift-corelibs-libdispatch (C library, its bundled BlocksRuntime and the Swift
# Dispatch overlay) for aarch64-unknown-haiku on this Mac with Xcode's clang and swiftc, and
# install it into the SDK build/haiku-arm64-sdk/usr in the Swift toolchain layout, beside the
# stdlib: lib/swift/haiku/{libdispatch,libBlocksRuntime,libswiftDispatch}.so and
# Dispatch.swiftmodule, headers and module map in lib/swift/{dispatch,os,Block}.
# This is the only libdispatch build: build-stdlib-haiku.sh links Concurrency against the
# libraries in this build tree (dispatch_DIR) instead of building its own copy. The overlay needs
# the stdlib, so from scratch the order is: this script (builds only the C libraries), then
# build-stdlib-haiku.sh, then this script again (builds the overlay and installs everything).
# The Haiku port itself is patches/swift-corelibs-libdispatch.patch, applied in the clone.
# Needs: sysroot/haiku-arm64 (scripts/extract-sysroot.sh; attached here if it is not),
# build/host-tools and build/host-llvm (scripts/build-host-tools.sh), Xcode.
# Re-running reuses the build tree; delete build/libdispatch-haiku-arm64 for a clean build.
# Tests: tests/dispatch/run.sh (C), tests/concurrency/run.sh (Swift).
set -eu
root=$(cd "$(dirname "$0")/.." && pwd)
. "$root/scripts/haiku-arm64-flags.sh"
sysroot=$root/sysroot/haiku-$haiku_arch
build=$root/build/libdispatch-haiku-$haiku_arch$haiku_variant/build
prefix=$root/build/haiku-$haiku_arch$haiku_variant-sdk/usr
llvm_bin=$root/build/host-llvm/bin
export PATH="$root/build/host-tools/bin:$llvm_bin:$PATH"

df -h "$root"

if ! mount | grep -q " on $sysroot "; then
	hdiutil attach -quiet -nobrowse -mountpoint "$sysroot" "$root/$haiku_sysroot_image"
fi

# shortcut: clang's Haiku driver puts GCC's own builtin headers (develop/headers/gcc/include) on
# the search path, and clang's stdatomic.h include_next's GCC's, whose macros reject the _Atomic
# pointers libdispatch uses. This wrapper makes clang's stdatomic.h use its own definitions.
# Drop once the driver (clang/lib/Driver/ToolChains/Haiku.cpp) stops adding gcc/include for clang.
fix=$root/build/libdispatch-haiku-$haiku_arch$haiku_variant/include-fix
mkdir -p "$fix"
cat > "$fix/stdatomic.h" <<-'EOF'
	#pragma push_macro("__STDC_HOSTED__")
	#undef __STDC_HOSTED__
	#define __STDC_HOSTED__ 0
	#include_next <stdatomic.h>
	#pragma pop_macro("__STDC_HOSTED__")
	EOF
cflags="$haiku_tls -isystem $fix"

# CMake puts CMAKE_*_LINKER_FLAGS on Swift link lines too, where swiftc rejects --ld-path, so the
# Haiku linker flags go in per language through a custom CMake linker type. Swift links get them
# from swiftc-haiku.sh, the Swift compiler here, which holds the Haiku flags for Swift.
# shortcut: CMake's Swift compiler check links a program, which needs the stdlib this script runs
# before on a fresh tree, so it is skipped; the overlay build itself proves the compiler works.
cmake -G Ninja -S "$root/swift-corelibs-libdispatch" -B "$build" \
	-DCMAKE_BUILD_TYPE=Release \
	-DCMAKE_SYSTEM_NAME=Haiku -DCMAKE_SYSTEM_PROCESSOR=$haiku_cpu \
	-DCMAKE_SYSROOT="$sysroot" \
	-DCMAKE_C_COMPILER="$(xcrun -f clang)" -DCMAKE_CXX_COMPILER="$(xcrun -f clang++)" \
	-DCMAKE_C_COMPILER_TARGET=$haiku_cpu-unknown-haiku -DCMAKE_CXX_COMPILER_TARGET=$haiku_cpu-unknown-haiku \
	-DCMAKE_AR="$llvm_bin/llvm-ar" -DCMAKE_RANLIB="$llvm_bin/llvm-ranlib" \
	-DCMAKE_C_FLAGS="$cflags" -DCMAKE_CXX_FLAGS="$cflags" \
	-DCMAKE_LINKER_TYPE=HAIKU \
	-DCMAKE_C_USING_LINKER_HAIKU="--ld-path=$llvm_bin/ld.lld $haiku_ldflags" \
	-DCMAKE_CXX_USING_LINKER_HAIKU="--ld-path=$llvm_bin/ld.lld $haiku_ldflags" \
	-DCMAKE_Swift_USING_LINKER_HAIKU= \
	-DCMAKE_Swift_COMPILER="$root/scripts/swiftc-haiku.sh" \
	-DCMAKE_Swift_COMPILER_TARGET=$haiku_cpu-unknown-haiku -DCMAKE_Swift_COMPILER_WORKS=YES \
	-DCMAKE_INSTALL_PREFIX="$prefix" \
	-DENABLE_SWIFT=YES -DBUILD_TESTING=NO -DENABLE_DTRACE=NO

if [ ! -f "$prefix/lib/swift/haiku/libswiftCore.so" ]; then
	ninja -C "$build" dispatch BlocksRuntime
	echo "No stdlib in $prefix yet: built the C libraries only. Run build-stdlib-haiku.sh, then"
	echo "this script again for the Dispatch overlay and the install."
	exit 0
fi
ninja -C "$build" install
"$llvm_bin/llvm-readelf" -d "$prefix/lib/swift/haiku/libdispatch.so" "$prefix/lib/swift/haiku/libswiftDispatch.so" |
	grep -E 'File:|NEEDED|SONAME|RUNPATH'
du -sh "$build" "$prefix"
