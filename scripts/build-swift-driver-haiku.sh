#!/bin/sh
# Cross-build swift-driver (../swift-driver) to run on RenkuOS (aarch64-unknown-haiku) on this Mac
# with Xcode's clang and scripts/swiftc-haiku.sh against the SDK, and install it into the toolchain
# of scripts/build-swift-compiler-haiku.sh, laid out as on Linux:
#   bin/swift-driver and bin/swift-help (new);
#   bin/swiftc and bin/swift, symlinks to swift-driver (they were symlinks to swift-frontend);
#   bin/swiftc-legacy-driver and bin/swift-legacy-driver, symlinks to swift-frontend, so the
#     legacy C++ driver stays reachable (swift-driver also execs it for -disallow-use-new-driver).
# swift-driver's dependencies are built in the same CMake tree from the local clones through its
# FetchContent fallback (FETCHCONTENT_FULLY_DISCONNECTED: nothing is downloaded):
#   swift-tools-support-core (TSCBasic, TSCUtility: paths, processes, file system, terminal),
#   llbuild (libllbuild and its llbuildSwift bindings: SwiftDriverExecution's job scheduler,
#     which runs the frontend jobs in parallel for -j),
#   swift-toolchain-sqlite (llbuild's build database; the sysroot has no SQLite),
#   swift-argument-parser (swift-help's command line).
# swift-driver does not use Yams or swift-system (SwiftPM does), so they are not built.
# Everything is static (BUILD_SHARED_LIBS=NO): swift-driver and swift-help are the only files
# installed, and at run time they need only the SDK's libraries in lib/swift/haiku (stdlib,
# Foundation, Dispatch), which they find through RUNPATH $ORIGIN/../lib/swift/haiku, so the
# toolchain stays relocatable. swift-driver looks for lib/swift/host/lib_InternalSwiftScan.so (from
# the compiler build) for in-process queries, and runs swift-frontend for them without it.
# The Haiku port of the clones is patches/{llbuild,swift-tools-support-core,swift-driver}.patch,
# applied in the clones (scripts/apply-patches.sh).
# Needs: scripts/build-swift-compiler-haiku.sh done (run this script again after it: its install
# points swiftc and swift back at swift-frontend), the clones patched, Xcode, 5 GiB free.
# Re-running reuses the build tree; delete build/swift-driver-haiku-arm64 for a clean build.
# Test: tests/native-swift/run.sh.
set -eu
root=$(cd "$(dirname "$0")/.." && pwd)
sysroot=$root/sysroot/haiku-arm64
build=$root/build/swift-driver-haiku-arm64
prefix=$root/build/haiku-arm64-toolchain/usr
llvm_bin=$root/build/host-llvm/bin
export PATH="$root/build/host-tools/bin:$llvm_bin:$PATH"

df -h "$root"
[ -x "$prefix/bin/swift-frontend" ] ||
	{ echo "no $prefix/bin/swift-frontend: run scripts/build-swift-compiler-haiku.sh first" >&2; exit 1; }

if ! mount | grep -q " on $sysroot "; then
	hdiutil attach -quiet -nobrowse -mountpoint "$sysroot" "$root/sysroot.sparseimage"
fi

. "$root/scripts/haiku-arm64-flags.sh"
# C and C++ links go through the custom HAIKU linker type, as in build-swift-compiler-haiku.sh.
# The executables are Swift links (swiftc-haiku.sh), which get llbuild's C++ runtime needs from
# CMAKE_Swift_STANDARD_LIBRARIES: libstdc++, and haiku-emutls-once.o for std::call_once (see its
# header).
cmake -G Ninja -S "$root/swift-driver" -B "$build" \
	-DCMAKE_BUILD_TYPE=Release -DBUILD_SHARED_LIBS=NO \
	-DCMAKE_SYSTEM_NAME=Haiku -DCMAKE_SYSTEM_PROCESSOR=aarch64 \
	-DCMAKE_SYSROOT="$sysroot" \
	-DCMAKE_C_COMPILER="$(xcrun -f clang)" -DCMAKE_CXX_COMPILER="$(xcrun -f clang++)" \
	-DCMAKE_C_COMPILER_TARGET=aarch64-unknown-haiku -DCMAKE_CXX_COMPILER_TARGET=aarch64-unknown-haiku \
	-DCMAKE_AR="$llvm_bin/llvm-ar" -DCMAKE_RANLIB="$llvm_bin/llvm-ranlib" \
	-DCMAKE_C_FLAGS="$haiku_tls" -DCMAKE_CXX_FLAGS="$haiku_tls" \
	-DCMAKE_LINKER_TYPE=HAIKU \
	-DCMAKE_C_USING_LINKER_HAIKU="--ld-path=$llvm_bin/ld.lld $haiku_ldflags" \
	-DCMAKE_CXX_USING_LINKER_HAIKU="--ld-path=$llvm_bin/ld.lld $haiku_ldflags" \
	-DCMAKE_Swift_USING_LINKER_HAIKU= \
	-DCMAKE_Swift_COMPILER="$root/scripts/swiftc-haiku.sh" \
	-DCMAKE_Swift_COMPILER_TARGET=aarch64-unknown-haiku \
	-DCMAKE_Swift_STANDARD_LIBRARIES="$prefix/lib/haiku-emutls-once.o -lstdc++" \
	-DCMAKE_BUILD_WITH_INSTALL_RPATH=YES -DCMAKE_INSTALL_RPATH='$ORIGIN/../lib/swift/haiku' \
	-DCMAKE_DISABLE_FIND_PACKAGE_ArgumentParser=YES -DCMAKE_DISABLE_FIND_PACKAGE_LLBuild=YES \
	-DCMAKE_DISABLE_FIND_PACKAGE_TSC=YES -DCMAKE_DISABLE_FIND_PACKAGE_SQLite3=YES \
	-DFETCHCONTENT_FULLY_DISCONNECTED=ON \
	-DFETCHCONTENT_SOURCE_DIR_ARGUMENTPARSER="$root/swift-argument-parser" \
	-DFETCHCONTENT_SOURCE_DIR_LLBUILD="$root/llbuild" \
	-DFETCHCONTENT_SOURCE_DIR_TOOLSSUPPORTCORE="$root/swift-tools-support-core" \
	-DFETCHCONTENT_SOURCE_DIR_SQLITE="$root/swift-toolchain-sqlite" \
	-DLLBUILD_SUPPORT_BINDINGS=Swift
start=$(date +%s)
ninja -C "$build" swift-driver swift-help
echo "build: $(( $(date +%s) - start )) s"

cp "$build/bin/swift-driver" "$build/bin/swift-help" "$prefix/bin/"
for name in swift swiftc; do
	ln -sf swift-driver "$prefix/bin/$name"
	ln -sf swift-frontend "$prefix/bin/$name-legacy-driver"
done

"$llvm_bin/llvm-readelf" -d "$prefix/bin/swift-driver" "$prefix/bin/swift-help" |
	grep -E 'File:|NEEDED|RUNPATH'
ls -l "$prefix/bin" | grep swift
du -sh "$build" "$prefix/bin/swift-driver" "$prefix/bin/swift-help"
