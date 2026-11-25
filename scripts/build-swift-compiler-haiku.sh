#!/bin/sh
# Cross-build the Swift 6.4.3 compiler from swift/ to run on RenkuOS (aarch64-unknown-haiku) on this
# Mac with Xcode's clang, against the cross-built LLVM and clang of scripts/build-llvm-haiku.sh,
# and install it into build/haiku-arm64-toolchain/usr beside clang and lld, laid out like a
# Linux toolchain:
#   bin/swift-frontend, with swiftc, swift and swift-autolink-extract as symlinks to it
#     (swiftc and swift run the legacy C++ driver, which warns that there is no swift-driver);
#   lib/swift/clang, a symlink to clang's resource dir lib/clang/<version>;
#   lib/swift/haiku/... and the C module dirs of lib/swift, copied from the SDK
#     (build/haiku-arm64-sdk/usr: stdlib, Dispatch, Foundation, swiftrt.o, glibc.modulemap).
# The compiler finds lib/swift through its own path (<bin>/../lib/swift), so the toolchain can
# be copied anywhere on RenkuOS. This is the plan's C++-only stage (notes/04-native-compiler-plan.md
# section 7, steps 2-4): SWIFT_ENABLE_SWIFT_IN_SWIFT=NO, so no SwiftCompilerSources, swift-syntax or
# macros, and the Swift-implemented SIL passes are missing. Upstream 6.4 no longer supports this
# mode (patches/swift.patch drops its #error): hello world and simple Foundation code compile and
# run on RenkuOS, but most real code dies in the SIL ownership verifier (tests/native-swift).
# The compiler is untagged (no SWIFT_COMPILER_VERSION), so it reads the SDK's Xcode-built modules
# (note 04 section 5). cmark (../cmark), which lib/Markup links, is cross-built first as a static
# library into build/cmark-haiku-arm64.
# Needs: scripts/build-llvm-haiku.sh and the SDK (scripts/build-all.sh) done, the clones patched
# (scripts/apply-patches.sh), Xcode, at least 60 GiB free.
# Re-running reuses the build trees; delete build/cmark-haiku-arm64 and build/swift-haiku-arm64
# for a clean build.
# Test: tests/native-swift/run.sh.
set -eu
root=$(cd "$(dirname "$0")/.." && pwd)
sysroot=$root/sysroot/haiku-arm64
cmark_build=$root/build/cmark-haiku-arm64
build=$root/build/swift-haiku-arm64
llvm_build=$root/build/llvm-haiku-arm64
sdk=$root/build/haiku-arm64-sdk/usr
prefix=$root/build/haiku-arm64-toolchain/usr
xcode_bin=$(dirname "$(xcrun -f clang)")
llvm_bin=$root/build/host-llvm/bin
export PATH="$root/build/host-tools/bin:$llvm_bin:$PATH"

df -h "$root"
free_gib=$(df -g "$root" | awk 'NR == 2 { print $4 }')
[ "$free_gib" -ge 60 ] || { echo "only $free_gib GiB free, need 60" >&2; exit 1; }
[ -f "$llvm_build/lib/cmake/llvm/LLVMConfig.cmake" ] && [ -x "$prefix/bin/clang" ] ||
	{ echo "no LLVM in $llvm_build: run scripts/build-llvm-haiku.sh first" >&2; exit 1; }
[ -f "$sdk/lib/swift/haiku/libswiftCore.so" ] ||
	{ echo "no SDK in $sdk: run scripts/build-all.sh first" >&2; exit 1; }

if ! mount | grep -q " on $sysroot "; then
	hdiutil attach -quiet -nobrowse -mountpoint "$sysroot" "$root/sysroot.sparseimage"
fi

. "$root/scripts/haiku-arm64-flags.sh"
# The static LLVM libraries need haiku-emutls-once.o in every C++ link (see its header).
ldflags="--ld-path=$llvm_bin/ld.lld $haiku_ldflags $prefix/lib/haiku-emutls-once.o"
# haiku_cmake <source> <build> <cmake args...>: configure for aarch64-unknown-haiku.
haiku_cmake() {
	src=$1 dir=$2
	shift 2
	cmake -G Ninja -S "$src" -B "$dir" \
		-DCMAKE_BUILD_TYPE=Release \
		-DCMAKE_SYSTEM_NAME=Haiku -DCMAKE_SYSTEM_PROCESSOR=aarch64 \
		-DCMAKE_SYSROOT="$sysroot" \
		-DCMAKE_C_COMPILER="$xcode_bin/clang" -DCMAKE_CXX_COMPILER="$xcode_bin/clang++" \
		-DCMAKE_C_COMPILER_TARGET=aarch64-unknown-haiku -DCMAKE_CXX_COMPILER_TARGET=aarch64-unknown-haiku \
		-DCMAKE_ASM_COMPILER_TARGET=aarch64-unknown-haiku \
		-DCMAKE_AR="$llvm_bin/llvm-ar" -DCMAKE_RANLIB="$llvm_bin/llvm-ranlib" \
		-DCMAKE_C_FLAGS="$haiku_tls" -DCMAKE_CXX_FLAGS="$haiku_tls" \
		-DCMAKE_EXE_LINKER_FLAGS="$ldflags" -DCMAKE_SHARED_LINKER_FLAGS="$ldflags" \
		-DCMAKE_MODULE_LINKER_FLAGS="$ldflags" \
		"$@"
}

start=$(date +%s)
haiku_cmake "$root/cmark" "$cmark_build" -DBUILD_SHARED_LIBS=OFF -DBUILD_TESTING=OFF
ninja -C "$cmark_build" libcmark-gfm

# Tools only: the stdlib and overlays come from the SDK. CMake's Swift language is off (as in
# build-stdlib-haiku.sh), since nothing here is written in Swift. The tblgens are the Mac's.
# SWIFT_INSTALL_COMPONENTS: the compiler (swift-frontend and its symlinks), autolink-driver
# (swift-autolink-extract) and the lib/swift/clang symlink; not the default set, which would
# install a stdlib this build does not have. The symlink must be relative (the default for a
# prebuilt clang is the build tree's absolute path).
haiku_cmake "$root/swift" "$build" \
	-DCMAKE_INSTALL_PREFIX="$prefix" \
	-DCMAKE_Swift_COMPILER=CMAKE_Swift_COMPILER-NOTFOUND \
	-DLLVM_DIR="$llvm_build/lib/cmake/llvm" -DClang_DIR="$llvm_build/lib/cmake/clang" \
	-DLLVM_TABLEGEN="$llvm_bin/llvm-tblgen" \
	-DSWIFT_NATIVE_LLVM_TOOLS_PATH="$llvm_bin" -DSWIFT_NATIVE_CLANG_TOOLS_PATH="$xcode_bin" \
	-DSWIFT_PATH_TO_CMARK_SOURCE="$root/cmark" -DSWIFT_PATH_TO_CMARK_BUILD="$cmark_build" \
	-DSWIFT_CMARK_LIBRARY_DIR="$cmark_build/src" \
	-DSWIFT_HOST_VARIANT_SDK=HAIKU -DSWIFT_HOST_VARIANT_ARCH=aarch64 \
	-DSWIFT_SDKS=HAIKU -DSWIFT_PRIMARY_VARIANT_SDK=HAIKU -DSWIFT_PRIMARY_VARIANT_ARCH=aarch64 \
	-DSWIFT_SDK_HAIKU_ARCH_aarch64_PATH="$sysroot" \
	-DSWIFT_USE_LINKER=lld \
	-DSWIFT_INCLUDE_TOOLS=YES -DSWIFT_ENABLE_SWIFT_IN_SWIFT=NO \
	-DSWIFT_BUILD_DYNAMIC_STDLIB=NO -DSWIFT_BUILD_STATIC_STDLIB=NO \
	-DSWIFT_BUILD_DYNAMIC_SDK_OVERLAY=NO -DSWIFT_BUILD_STATIC_SDK_OVERLAY=NO \
	-DSWIFT_BUILD_STDLIB_CXX_MODULE=NO -DSWIFT_BUILD_STDLIB_EXTRA_TOOLCHAIN_CONTENT=NO \
	-DSWIFT_BUILD_REMOTE_MIRROR=NO -DSWIFT_BUILD_LIBEXEC=NO -DSWIFT_BUILD_SOURCEKIT=NO \
	-DSWIFT_ENABLE_DISPATCH=NO -DSWIFT_ENABLE_LIBXML2=NO \
	-DSWIFT_INCLUDE_TESTS=NO -DSWIFT_INCLUDE_DOCS=NO \
	-DSWIFT_INSTALL_COMPONENTS="compiler;autolink-driver;clang-resource-dir-symlink" \
	-DSWIFT_CLANG_RESOURCE_DIR_SYMLINK_INSTALL_TARGET="../clang/$(ls "$prefix/lib/clang")"
ninja -C "$build" install-compiler install-autolink-driver install-clang-resource-dir-symlink
echo "build and install: $(( $(date +%s) - start )) s"

# The SDK's lib/swift, minus what is not for a RenkuOS-hosted compiler: host/ holds the Mac
# FoundationMacros plugin, clang/ the Mac-side copy of clang's headers (the symlink installed
# above points at the Haiku clang's own), glibc-vfs.yaml the Xcode compiler's injection of
# glibc.modulemap (this compiler's ClangImporter does it itself).
for d in "$sdk"/lib/swift/*; do
	case ${d##*/} in host | clang) continue ;; esac
	rm -rf "$prefix/lib/swift/${d##*/}"
	cp -R "$d" "$prefix/lib/swift/"
done
rm -f "$prefix/lib/swift/haiku/aarch64/glibc-vfs.yaml"

"$llvm_bin/llvm-readelf" -d "$prefix/bin/swift-frontend" | grep -E 'NEEDED|RUNPATH'
ls -l "$prefix/bin" | grep swift
du -sh "$cmark_build" "$build" "$prefix"
