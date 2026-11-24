#!/bin/sh
# Cross-compile swift-corelibs-libdispatch (C library plus its bundled BlocksRuntime, no Swift
# overlay) for aarch64-unknown-haiku on this Mac with Xcode's clang, and install it into
# build/libdispatch-haiku-arm64/install ({include,lib}: libdispatch.so, libBlocksRuntime.so).
# The Haiku port itself is patches/swift-corelibs-libdispatch.patch, applied in the clone.
# Needs: sysroot/haiku-arm64 (scripts/extract-sysroot.sh; attached here if it is not),
# build/host-tools and build/host-llvm (scripts/build-host-tools.sh), Xcode.
# Re-running reuses the build tree; delete build/libdispatch-haiku-arm64 for a clean build.
# Tests: tests/dispatch/run.sh.
set -eu
root=$(cd "$(dirname "$0")/.." && pwd)
sysroot=$root/sysroot/haiku-arm64
build=$root/build/libdispatch-haiku-arm64/build
prefix=$root/build/libdispatch-haiku-arm64/install
llvm_bin=$root/build/host-llvm/bin
export PATH="$root/build/host-tools/bin:$llvm_bin:$PATH"

df -h "$root"

if ! mount | grep -q " on $sysroot "; then
	hdiutil attach -quiet -nobrowse -mountpoint "$sysroot" "$root/sysroot.sparseimage"
fi

. "$root/scripts/haiku-arm64-flags.sh"

# shortcut: clang's Haiku driver puts GCC's own builtin headers (develop/headers/gcc/include) on
# the search path, and clang's stdatomic.h include_next's GCC's, whose macros reject the _Atomic
# pointers libdispatch uses. This wrapper makes clang's stdatomic.h use its own definitions.
# Drop once the driver (clang/lib/Driver/ToolChains/Haiku.cpp) stops adding gcc/include for clang.
fix=$root/build/libdispatch-haiku-arm64/include-fix
mkdir -p "$fix"
cat > "$fix/stdatomic.h" <<-'EOF'
	#pragma push_macro("__STDC_HOSTED__")
	#undef __STDC_HOSTED__
	#define __STDC_HOSTED__ 0
	#include_next <stdatomic.h>
	#pragma pop_macro("__STDC_HOSTED__")
	EOF
cflags="$haiku_tls -isystem $fix"

cmake -G Ninja -S "$root/swift-corelibs-libdispatch" -B "$build" \
	-DCMAKE_BUILD_TYPE=Release \
	-DCMAKE_SYSTEM_NAME=Haiku -DCMAKE_SYSTEM_PROCESSOR=aarch64 \
	-DCMAKE_SYSROOT="$sysroot" \
	-DCMAKE_C_COMPILER="$(xcrun -f clang)" -DCMAKE_CXX_COMPILER="$(xcrun -f clang++)" \
	-DCMAKE_C_COMPILER_TARGET=aarch64-unknown-haiku -DCMAKE_CXX_COMPILER_TARGET=aarch64-unknown-haiku \
	-DCMAKE_AR="$llvm_bin/llvm-ar" -DCMAKE_RANLIB="$llvm_bin/llvm-ranlib" \
	-DCMAKE_C_FLAGS="$cflags" -DCMAKE_CXX_FLAGS="$cflags" \
	-DCMAKE_EXE_LINKER_FLAGS="--ld-path=$llvm_bin/ld.lld $haiku_ldflags" \
	-DCMAKE_SHARED_LINKER_FLAGS="--ld-path=$llvm_bin/ld.lld $haiku_ldflags" \
	-DCMAKE_INSTALL_PREFIX="$prefix" \
	-DENABLE_SWIFT=NO -DBUILD_TESTING=NO -DENABLE_DTRACE=NO

ninja -C "$build" install
"$llvm_bin/llvm-readelf" -d "$prefix/lib/libdispatch.so" | grep -E 'NEEDED|SONAME'
du -sh "$build" "$prefix"
