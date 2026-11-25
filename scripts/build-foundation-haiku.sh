#!/bin/sh
# Cross-compile swift-foundation (FoundationEssentials, FoundationInternationalization,
# _FoundationCShims) with its dependencies _FoundationICU (swift-foundation-icu, ICU data compiled
# into lib_FoundationICU.so) and _FoundationCollections (swift-collections) for
# aarch64-unknown-haiku on this Mac with Xcode's clang and swiftc-haiku.sh, and install them into
# the SDK build/haiku-arm64-sdk/usr beside the stdlib: lib/swift/haiku/lib*.so and *.swiftmodule,
# the C module headers in lib/swift/{_foundation_unicode,_FoundationCShims}.
# The Foundation macro plugin (#Predicate, #Expression, #bundle) runs in the compiler, so it is
# built for macOS against the local swift-syntax clone with Xcode's Swift, as the executable
# plugin lib/swift/host/plugins/FoundationMacros, which swiftc-haiku.sh passes with
# -load-plugin-executable. An executable, because a library plugin is loaded by Xcode's
# swift-plugin-server, whose own swift-syntax rejects macro types from another swift-syntax copy
# ("not a valid macro implementation type"); an executable talks to the compiler over a pipe.
# All three dependencies come from the local clones; FETCHCONTENT_FULLY_DISCONNECTED makes CMake
# fail rather than clone anything.
# The Haiku port itself is patches/swift-foundation.patch, applied in the clone.
# Needs: scripts/build-stdlib-haiku.sh and scripts/build-libdispatch-haiku.sh done (see the
# latter's header for the order), sysroot/haiku-arm64, build/host-tools, build/host-llvm, Xcode.
# Re-running reuses the build trees; delete build/foundation-* for a clean build.
# Tests: tests/foundation/run.sh.
set -eu
root=$(cd "$(dirname "$0")/.." && pwd)
macros=$root/build/foundation-macros
. "$root/scripts/haiku-arm64-flags.sh"
sysroot=$root/sysroot/haiku-$haiku_arch
build=$root/build/foundation-haiku-$haiku_arch$haiku_variant
prefix=$root/build/haiku-$haiku_arch$haiku_variant-sdk/usr
llvm_bin=$root/build/host-llvm/bin
export PATH="$root/build/host-tools/bin:$llvm_bin:$PATH"

df -h "$root"
[ -f "$prefix/lib/swift/haiku/libswiftDispatch.so" ] ||
	{ echo "no stdlib and Dispatch in $prefix: run build-stdlib-haiku.sh first" >&2; exit 1; }

if ! mount | grep -q " on $sysroot "; then
	hdiutil attach -quiet -nobrowse -mountpoint "$sysroot" "$root/$haiku_sysroot_image"
fi

echo "== FoundationMacros for macOS"
# FETCHCONTENT_SOURCE_DIR_SWIFTSYNTAX replaces the GIT_REPOSITORY of FoundationMacros'
# FetchContent_Declare(SwiftSyntax) with the local clone.
cmake -G Ninja -S "$root/swift-foundation/Sources/FoundationMacros" -B "$macros" \
	-DCMAKE_BUILD_TYPE=Release \
	-DCMAKE_Swift_COMPILER="$(xcrun -f swiftc)" \
	-DFoundationMacros_BuildLocalExecutable=YES \
	-DFETCHCONTENT_SOURCE_DIR_SWIFTSYNTAX="$root/swift-syntax" \
	-DFETCHCONTENT_FULLY_DISCONNECTED=ON
ninja -C "$macros" FoundationMacros
mkdir -p "$prefix/lib/swift/host/plugins"
cp "$macros/bin/FoundationMacros" "$prefix/lib/swift/host/plugins/"

echo "== swift-foundation for Haiku"
# HAIKU_NATIVE_TLS: the native-TLS variant leaves out swift-foundation-icu.patch's pthread_once
# stand-in for std::call_once, which links there.
cflags=$haiku_tls
[ -z "$haiku_variant" ] || cflags="$cflags -DHAIKU_NATIVE_TLS"
# Linker flags go in through the custom HAIKU linker type, as in build-libdispatch-haiku.sh.
# SwiftFoundation_MACRO only has to be set so that Foundation does not build the plugin with the
# Haiku compiler: Foundation's own sources expand none of its macros, and clients get the plugin
# from swiftc-haiku.sh. The library -plugin-path it adds finds no library plugin there.
cmake -G Ninja -S "$root/swift-foundation" -B "$build" \
	-DCMAKE_BUILD_TYPE=Release -DBUILD_SHARED_LIBS=YES \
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
	-DCMAKE_Swift_COMPILER_TARGET=$haiku_cpu-unknown-haiku \
	-DCMAKE_INSTALL_PREFIX="$prefix" \
	-D_SwiftFoundationICU_SourceDIR="$root/swift-foundation-icu" \
	-D_SwiftCollections_SourceDIR="$root/swift-collections" \
	-DFETCHCONTENT_FULLY_DISCONNECTED=ON \
	-DSwiftFoundation_MACRO="$prefix/lib/swift/host/plugins"
ninja -C "$build" install
"$llvm_bin/llvm-readelf" -d "$prefix"/lib/swift/haiku/libFoundation*.so "$prefix"/lib/swift/haiku/lib_Foundation*.so |
	grep -E 'File:|NEEDED|SONAME|RUNPATH'
ls -l "$prefix"/lib/swift/haiku/libFoundation*.so "$prefix"/lib/swift/haiku/lib_Foundation*.so
du -sh "$macros" "$build" "$prefix"
