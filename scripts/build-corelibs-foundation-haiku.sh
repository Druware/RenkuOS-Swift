#!/bin/sh
# Cross-compile swift-corelibs-foundation (CoreFoundation and the Foundation module, FoundationXML
# on libxml2, FoundationNetworking on libcurl) for aarch64-unknown-haiku on this Mac with Xcode's
# clang and swiftc-haiku.sh, and install it into the SDK build/haiku-arm64-sdk/usr beside the
# stdlib: lib/swift/haiku/lib{Foundation,FoundationXML,FoundationNetworking}.so and their
# .swiftmodule, the CF headers in lib/swift/CoreFoundation and friends.
# As in the toolchain build, Foundation builds swift-foundation (FoundationEssentials,
# FoundationInternationalization), swift-foundation-icu and swift-collections itself from the
# local clones (FETCHCONTENT_FULLY_DISCONNECTED: nothing is downloaded), so this install replaces
# the same libraries build-foundation-haiku.sh installed. That script still has to run first: it
# builds the FoundationMacros host plugin, which swiftc-haiku.sh loads.
# libdispatch is the one installed in the SDK (DISPATCH_INCLUDE_PATH), not its build tree through
# dispatch_DIR as in build-stdlib-haiku.sh: that package adds the libdispatch sources' module maps,
# which clash with the SDK's lib/swift/dispatch one that swiftc finds in -resource-dir.
# libxml2 and libcurl come from the sysroot (extract-sysroot.sh adds their hpkgs).
# The Haiku port itself is patches/swift-corelibs-foundation.patch, applied in the clone.
# From scratch the order is: extract-sysroot.sh, build-libdispatch-haiku.sh,
# build-stdlib-haiku.sh, build-libdispatch-haiku.sh, build-foundation-haiku.sh, this script.
# Re-running reuses the build tree; delete build/corelibs-foundation-haiku-arm64 for a clean build.
# Tests: tests/corelibs-foundation/run.sh.
set -eu
root=$(cd "$(dirname "$0")/.." && pwd)
. "$root/scripts/haiku-arm64-flags.sh"
sysroot=$root/sysroot/haiku-$haiku_arch
build=$root/build/corelibs-foundation-haiku-$haiku_arch$haiku_variant
prefix=$root/build/haiku-$haiku_arch$haiku_variant-sdk/usr
llvm_bin=$root/build/host-llvm/bin
export PATH="$root/build/host-tools/bin:$llvm_bin:$PATH"

df -h "$root"
[ -x "$prefix/lib/swift/host/plugins/FoundationMacros" ] ||
	{ echo "no FoundationMacros plugin in $prefix: run build-foundation-haiku.sh first" >&2; exit 1; }

if ! mount | grep -q " on $sysroot "; then
	hdiutil attach -quiet -nobrowse -mountpoint "$sysroot" "$root/$haiku_sysroot_image"
fi

# CF includes <stdatomic.h>, so it needs the stdatomic.h wrapper of build-libdispatch-haiku.sh
# (see the shortcut there).
fix=$root/build/libdispatch-haiku-$haiku_arch$haiku_variant/include-fix
[ -f "$fix/stdatomic.h" ] || { echo "no $fix/stdatomic.h: run build-libdispatch-haiku.sh first" >&2; exit 1; }
cflags="$haiku_tls -isystem $fix"
# HAIKU_NATIVE_TLS: the native-TLS variant leaves out swift-foundation-icu.patch's pthread_once
# stand-in for std::call_once, which links there.
[ -z "$haiku_variant" ] || cflags="$cflags -DHAIKU_NATIVE_TLS"

# Linker flags go in through the custom HAIKU linker type, as in build-libdispatch-haiku.sh.
# plutil (FOUNDATION_BUILD_TOOLS) is a host tool nobody runs on RenkuOS yet, so it is not built.
cmake -G Ninja -S "$root/swift-corelibs-foundation" -B "$build" \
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
	-DDISPATCH_INCLUDE_PATH="$prefix/lib/swift" \
	-D_SwiftFoundation_SourceDIR="$root/swift-foundation" \
	-D_SwiftFoundationICU_SourceDIR="$root/swift-foundation-icu" \
	-D_SwiftCollections_SourceDIR="$root/swift-collections" \
	-DFETCHCONTENT_FULLY_DISCONNECTED=ON \
	-DSwiftFoundation_MACRO="$prefix/lib/swift/host/plugins" \
	-DFOUNDATION_BUILD_TOOLS=NO
ninja -C "$build" install
"$llvm_bin/llvm-readelf" -d "$prefix"/lib/swift/haiku/libFoundation.so \
	"$prefix"/lib/swift/haiku/libFoundationXML.so "$prefix"/lib/swift/haiku/libFoundationNetworking.so |
	grep -E 'File:|NEEDED|SONAME|RUNPATH'
ls -l "$prefix"/lib/swift/haiku/libFoundation*.so
du -sh "$build" "$prefix"
