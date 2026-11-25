#!/bin/sh
# Cross-build the Swift 6.4.3 compiler from swift/ to run on RenkuOS (aarch64-unknown-haiku) on this
# Mac with Xcode's clang, against the cross-built LLVM and clang of scripts/build-llvm-haiku.sh,
# and install it into build/haiku-arm64-toolchain/usr beside clang and lld, laid out like a
# Linux toolchain:
#   bin/swift-frontend, with swiftc, swift and swift-autolink-extract as symlinks to it
#     (swiftc and swift run the legacy C++ driver, which warns that there is no swift-driver);
#   bin/swift-plugin-server, lib/swift/host/{libSwift*.so,libSwiftInProcPluginServer.so} and
#     lib/swift/host/compiler/lib_CompilerSwift*.so (swift-syntax, built for Haiku), and the
#     stdlib's macro plugins lib/swift/host/plugins/{libSwiftMacros,libObservationMacros}.so;
#   lib/swift/clang, a symlink to clang's resource dir lib/clang/<version>;
#   lib/swift/haiku/... and the C module dirs of lib/swift, copied from the SDK
#     (build/haiku-arm64-sdk/usr: stdlib, Dispatch, Foundation, swiftrt.o, glibc.modulemap).
# The compiler finds lib/swift through its own path (<bin>/../lib/swift), so the toolchain can
# be copied anywhere on RenkuOS. This is the full frontend (notes/04-native-compiler-plan.md
# section 7, step 4): SwiftCompilerSources (the SIL passes written in Swift), swift-syntax, ASTGen
# and the macro plugins are compiled for Haiku by Xcode's swiftc through scripts/swiftc-haiku.sh
# (BOOTSTRAPPING_MODE=HOSTTOOLS), and swift-frontend links the SDK's libswiftCore and the
# swift-syntax libraries, which it finds at run time through its RUNPATH
# ($ORIGIN/../lib/swift/haiku, $ORIGIN/../lib/swift/host/compiler).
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
# The static LLVM libraries need haiku-emutls-once.o in every C++ link (see its header). The
# linker flags go in through the custom HAIKU linker type, as in build-foundation-haiku.sh, so
# that CMake's Swift language (the compiler sources) does not get them.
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
		-DCMAKE_LINKER_TYPE=HAIKU \
		-DCMAKE_C_USING_LINKER_HAIKU="$ldflags" -DCMAKE_CXX_USING_LINKER_HAIKU="$ldflags" \
		-DCMAKE_Swift_USING_LINKER_HAIKU= \
		"$@"
}

start=$(date +%s)
haiku_cmake "$root/cmark" "$cmark_build" -DBUILD_SHARED_LIBS=OFF -DBUILD_TESTING=OFF
ninja -C "$cmark_build" libcmark-gfm

mkdir -p "$build"
# shortcut: SwiftCompilerSources import LLVM, clang and Swift headers as clang modules through C++
# interop, and libstdc++ needs a module map for that, or its headers are pulled textually into
# each of those modules and clash ("'std::align' has different definitions in different modules").
# Xcode's swift-frontend injects one only for Linux (getLibStdCxxFileMapping in
# lib/ClangImporter/ClangIncludePaths.cpp). This clang VFS overlay does what that function does:
# the SDK's libstdcxx.modulemap with the libstdc++ headers from the function's list that exist
# filled in at its "/// additional headers" line, and libstdcxx.h, both mapped into the libstdc++
# include directory clang finds. It goes to SwiftCompilerSources through
# SWIFT_COMPILER_SOURCES_SDK_FLAGS and to the CMake Swift targets (ASTGen) through
# CMAKE_Swift_FLAGS. Drop it (and both -ivfsoverlay) once
# the compiler that builds the compiler is one built from swift/, whose patch injects it for Haiku.
# libstdcxx_vfs <output dir>: writes libstdcxx.modulemap and libstdcxx-vfs.yaml there.
libstdcxx_vfs() {
	cxx_dir=$(xcrun clang++ --target=aarch64-unknown-haiku --sysroot="$sysroot" -E -x c++ -v - \
		< /dev/null 2>&1 | awk '/^ .*\/include\/c\+\+$/ { print substr($0, 2); exit }')
	[ -d "$cxx_dir" ] || { echo "no libstdc++ include directory found" >&2; exit 1; }
	map=$sdk/lib/swift/haiku/libstdcxx.modulemap
	grep -q '/// additional headers' "$map" || { echo "no injection point in $map" >&2; exit 1; }
	{
		sed '/\/\/\/ additional headers/,$d' "$map"
		sed -n '/additionalFiles\[\] = {/,/};/p' "$root/swift/lib/ClangImporter/ClangIncludePaths.cpp" |
			grep -o '"[^"]*"' | tr -d '"' | while read -r h; do
				[ ! -e "$cxx_dir/$h" ] || printf '  header "%s"\n' "$h"
			done
		sed -n '/\/\/\/ additional headers/,$p' "$map"
	} > "$1/libstdcxx.modulemap"
	cat > "$1/libstdcxx-vfs.yaml" <<-EOF
	{ "version": 0, "roots": [ { "name": "$cxx_dir", "type": "directory", "contents": [
	  { "name": "module.modulemap", "type": "file", "external-contents": "$1/libstdcxx.modulemap" },
	  { "name": "libstdcxx.h", "type": "file", "external-contents": "$sdk/lib/swift/haiku/libstdcxx.h" } ] } ] }
	EOF
}
libstdcxx_vfs "$build"

# shortcut: with Swift in the compiler, the build runs swift-def-to-strings-converter,
# swift-serialize-diagnostics and swift-compatibility-symbols from SWIFT_NATIVE_SWIFT_TOOLS_PATH
# (default: its own bin, Haiku binaries). There are no macOS builds of them, so these stubs stand
# in: the localized diagnostics database (only read with -localization-path) and the
# compatibility-symbols list (read by nothing in the compiler) are not built. Drop them once
# there is a macOS build of swift/ (route B) to take the tools from.
stubs=$build/native-tool-stubs
mkdir -p "$stubs"
for t in swift-def-to-strings-converter swift-serialize-diagnostics; do
	printf '#!/bin/sh\nexit 0\n' > "$stubs/$t"
done
printf '#!/bin/sh\n[ "$1" = --output-filename ] && : > "$2"\n' > "$stubs/swift-compatibility-symbols"
chmod +x "$stubs"/*

# Tools only: the stdlib and overlays come from the SDK. The tblgens are the Mac's.
# Swift in the compiler (HOSTTOOLS): CMake's Swift language is swiftc-haiku.sh, which compiles
# SwiftCompilerSources for Haiku against the SDK; SWIFT_PATH_TO_SWIFT_SDK makes swift-frontend
# link the SDK's swiftrt.o and libswiftCore (lib/swift/haiku) and gives it the RUNPATH
# $ORIGIN/../lib/swift/haiku. swift-syntax comes from ../swift-syntax and the compiler's regex
# parser from ../swift-experimental-string-processing. The clang module cache is
# private to this build: clang's module hash leaves out VFS overlays, so the shared default cache
# can hold std and LLVM modules built without the libstdc++ overlay, and those clash again.
# SWIFT_INSTALL_COMPONENTS: the compiler (swift-frontend and its symlinks, swift-plugin-server,
# the in-process plugin server and the macro plugins), the swift-syntax libraries for the compiler
# (compiler-swift-syntax-lib) and for plugins (swift-syntax-lib), autolink-driver
# (swift-autolink-extract) and the lib/swift/clang symlink; not the default set, which would
# install a stdlib this build does not have. The symlink must be relative (the default for a
# prebuilt clang is the build tree's absolute path).
haiku_cmake "$root/swift" "$build" \
	-DCMAKE_INSTALL_PREFIX="$prefix" \
	-DCMAKE_Swift_COMPILER="$root/scripts/swiftc-haiku.sh" \
	-DCMAKE_Swift_COMPILER_TARGET=aarch64-unknown-haiku \
	-DSWIFT_ENABLE_SWIFT_IN_SWIFT=YES -DBOOTSTRAPPING_MODE=HOSTTOOLS -DSWIFT_BUILD_SWIFT_SYNTAX=YES \
	-DSWIFT_PATH_TO_SWIFT_SYNTAX_SOURCE="$root/swift-syntax" \
	-DSWIFT_PATH_TO_STRING_PROCESSING_SOURCE="$root/swift-experimental-string-processing" \
	-DSWIFT_PATH_TO_SWIFT_SDK="$root/build/haiku-arm64-sdk" \
	-DCMAKE_Swift_FLAGS="-Xcc -ivfsoverlay -Xcc $build/libstdcxx-vfs.yaml -module-cache-path $build/module-cache" \
	-DSWIFT_COMPILER_SOURCES_SDK_FLAGS="-I;$sdk/lib;-Xcc;-ivfsoverlay;-Xcc;$build/libstdcxx-vfs.yaml;-module-cache-path;$build/module-cache" \
	-DSWIFT_NATIVE_SWIFT_TOOLS_PATH="$stubs" \
	-DLLVM_DIR="$llvm_build/lib/cmake/llvm" -DClang_DIR="$llvm_build/lib/cmake/clang" \
	-DLLVM_TABLEGEN="$llvm_bin/llvm-tblgen" \
	-DSWIFT_NATIVE_LLVM_TOOLS_PATH="$llvm_bin" -DSWIFT_NATIVE_CLANG_TOOLS_PATH="$xcode_bin" \
	-DSWIFT_PATH_TO_CMARK_SOURCE="$root/cmark" -DSWIFT_PATH_TO_CMARK_BUILD="$cmark_build" \
	-DSWIFT_CMARK_LIBRARY_DIR="$cmark_build/src" \
	-DSWIFT_HOST_VARIANT_SDK=HAIKU -DSWIFT_HOST_VARIANT_ARCH=aarch64 \
	-DSWIFT_SDKS=HAIKU -DSWIFT_PRIMARY_VARIANT_SDK=HAIKU -DSWIFT_PRIMARY_VARIANT_ARCH=aarch64 \
	-DSWIFT_SDK_HAIKU_ARCH_aarch64_PATH="$sysroot" \
	-DSWIFT_USE_LINKER=lld \
	-DSWIFT_INCLUDE_TOOLS=YES \
	-DSWIFT_BUILD_DYNAMIC_STDLIB=NO -DSWIFT_BUILD_STATIC_STDLIB=NO \
	-DSWIFT_BUILD_DYNAMIC_SDK_OVERLAY=NO -DSWIFT_BUILD_STATIC_SDK_OVERLAY=NO \
	-DSWIFT_BUILD_STDLIB_CXX_MODULE=NO -DSWIFT_BUILD_STDLIB_EXTRA_TOOLCHAIN_CONTENT=NO \
	-DSWIFT_BUILD_REMOTE_MIRROR=NO -DSWIFT_BUILD_LIBEXEC=NO -DSWIFT_BUILD_SOURCEKIT=NO \
	-DSWIFT_ENABLE_DISPATCH=NO -DSWIFT_ENABLE_LIBXML2=NO \
	-DSWIFT_INCLUDE_TESTS=NO -DSWIFT_INCLUDE_DOCS=NO \
	-DSWIFT_INSTALL_COMPONENTS="compiler;compiler-swift-syntax-lib;swift-syntax-lib;autolink-driver;clang-resource-dir-symlink" \
	-DSWIFT_CLANG_RESOURCE_DIR_SYMLINK_INSTALL_TARGET="../clang/$(ls "$prefix/lib/clang")"
ninja -C "$build" install-compiler install-compiler-swift-syntax-lib install-swift-syntax-lib \
	install-autolink-driver install-clang-resource-dir-symlink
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
