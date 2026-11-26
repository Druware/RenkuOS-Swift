#!/bin/sh
# Cross-compile the Swift 6.4.3 stdlib and runtime for aarch64-unknown-haiku on this Mac with
# Xcode's Swift and clang (no Swift compiler is built), and install it into
# build/haiku-arm64-sdk/usr/lib/swift. This is upstream's stdlib-only CMake build (the one
# build-script drives, as in cmake/caches/Runtime-*.cmake) configured directly.
# Concurrency runs on libdispatch's global queues (the dispatch executor, as on Linux). It links
# against the libdispatch build tree of scripts/build-libdispatch-haiku.sh through its CMake
# package (dispatch_DIR), so the stdlib's own libdispatch ExternalProject is not built.
# Needs: sysroot/haiku-arm64 (scripts/extract-sysroot.sh; attached here if it is not),
# build/host-tools and build/host-llvm (scripts/build-host-tools.sh), the libdispatch C libraries
# (scripts/build-libdispatch-haiku.sh; run it again afterwards for the Dispatch overlay), Xcode,
# at least 40 GiB free.
# Also links swiftrt.o into the sysroot (see the end). Re-running reuses the build tree; delete
# build/stdlib-haiku-arm64 for a clean build.
# Compile programs against the result with scripts/swiftc-haiku.sh.
set -eu
root=$(cd "$(dirname "$0")/.." && pwd)
. "$root/scripts/haiku-arm64-flags.sh"
sysroot=$root/sysroot/haiku-$haiku_arch
build=$root/build/stdlib-haiku-$haiku_arch$haiku_variant
prefix=$root/build/haiku-$haiku_arch$haiku_variant-sdk/usr
dispatch=$root/build/libdispatch-haiku-$haiku_arch$haiku_variant/build
xcode_bin=$(dirname "$(xcrun -f swiftc)")
llvm_bin=$root/build/host-llvm/bin
export PATH="$root/build/host-tools/bin:$llvm_bin:$PATH"

df -h "$root"
free_gib=$(df -g "$root" | awk 'NR == 2 { print $4 }')
[ "$free_gib" -ge 40 ] || { echo "only $free_gib GiB free, need 40" >&2; exit 1; }
[ -f "$dispatch/libdispatch.so" ] ||
	{ echo "no $dispatch/libdispatch.so: run scripts/build-libdispatch-haiku.sh first" >&2; exit 1; }

if ! mount | grep -q " on $sysroot "; then
	hdiutil attach -quiet -nobrowse -mountpoint "$sysroot" "$root/$haiku_sysroot_image"
fi

# shortcut: Xcode's swift-frontend only injects glibc.modulemap (module SwiftGlibc, which Glibc
# re-exports) into the libc include directory for Linux, FreeBSD and OpenBSD, not for Haiku.
# This clang VFS overlay does the same injection by hand; it is used for the build and installed
# for programs that import Glibc. Interface verification does not get -Xcc flags, so it is off.
# Drop both once the host compiler is one built from swift/ with isOSHaiku() added to
# lib/ClangImporter/ClangIncludePaths.cpp.
# glibc_vfs <resource dir with glibc.modulemap and SwiftGlibc.h> <output yaml>
glibc_vfs() {
	mkdir -p "$(dirname "$2")"
	cat > "$2" <<-EOF
	{ "version": 0, "roots": [ { "name": "$sysroot/boot/system/develop/headers/posix",
	  "type": "directory", "contents": [
	  { "name": "module.modulemap", "type": "file", "external-contents": "$1/glibc.modulemap" },
	  { "name": "SwiftGlibc.h", "type": "file", "external-contents": "$1/SwiftGlibc.h" } ] } ] }
	EOF
}
glibc_vfs "$build/lib/swift/haiku/$haiku_cpu" "$build/glibc-vfs.yaml"
# The C++ interop overlays (Cxx, CxxStdlib) import libstdc++ as a module, so they need the
# libstdc++ module map overlay of libstdcxx-vfs.sh; the build takes it from the source map and
# keeps its module cache in the build tree. It is installed for programs too (swiftc-haiku.sh).
. "$root/scripts/libstdcxx-vfs.sh"
libstdcxx_vfs "$root/swift/stdlib/public/Cxx/libstdcxx" "$build"

# shortcut: host-llvm's LLVMConfig makes swift/CMakeLists.txt require LibEdit, which only the
# compiler tools use (off here). The x86_64 sysroot (extract-sysroot-x86_64.sh) has no
# libedit_devel, so it gets the runtime library and no header; drop once it has libedit_devel.
libedit=
[ "$haiku_arch" = arm64 ] || libedit="-DLibEdit_INCLUDE_DIRS=$sysroot/boot/system/develop/headers
	-DLibEdit_LIBRARIES=$sysroot/boot/system/lib/libedit.so.0"
# shortcut: Haiku's <sys/cdefs.h> defines __END_DECLS as "};", and Concurrency includes the
# libdispatch headers (which use it) as user headers, where swift/CMakeLists.txt makes
# -Wc++98-compat-extra-semi an error. Drop once Haiku's cdefs.h drops the semicolon.
# CMake's Swift language is only for compiler sources written in Swift (it would probe Xcode's
# swiftc for macOS), so it is kept off; the stdlib is compiled with SWIFT_NATIVE_SWIFT_TOOLS_PATH.
# Observation is on because swift-foundation's ProgressManager imports it.
# shellcheck disable=SC2086 # libedit is empty or two arguments
cmake -G Ninja -S "$root/swift" -B "$build" \
	$libedit \
	-DCMAKE_BUILD_TYPE=Release \
	-DCMAKE_SYSTEM_NAME=Haiku -DCMAKE_SYSTEM_PROCESSOR=$haiku_cpu \
	-DCMAKE_SYSROOT="$sysroot" \
	-DCMAKE_C_COMPILER="$xcode_bin/clang" -DCMAKE_CXX_COMPILER="$xcode_bin/clang++" \
	-DCMAKE_C_COMPILER_TARGET=$haiku_cpu-unknown-haiku -DCMAKE_CXX_COMPILER_TARGET=$haiku_cpu-unknown-haiku \
	-DCMAKE_ASM_COMPILER_TARGET=$haiku_cpu-unknown-haiku \
	-DCMAKE_AR="$llvm_bin/llvm-ar" -DCMAKE_RANLIB="$llvm_bin/llvm-ranlib" \
	-DCMAKE_C_FLAGS="$haiku_tls" -DCMAKE_CXX_FLAGS="$haiku_tls" \
	-DCMAKE_EXE_LINKER_FLAGS="--ld-path=$llvm_bin/ld.lld $haiku_ldflags" \
	-DCMAKE_SHARED_LINKER_FLAGS="--ld-path=$llvm_bin/ld.lld $haiku_ldflags" \
	-DCMAKE_INSTALL_PREFIX="$prefix" \
	-DCMAKE_Swift_COMPILER=CMAKE_Swift_COMPILER-NOTFOUND \
	-DLLVM_DIR="$root/build/host-llvm/lib/cmake/llvm" \
	-DSWIFT_HOST_VARIANT_SDK=HAIKU -DSWIFT_HOST_VARIANT_ARCH=$haiku_cpu \
	-DSWIFT_SDKS=HAIKU -DSWIFT_PRIMARY_VARIANT_SDK=HAIKU -DSWIFT_PRIMARY_VARIANT_ARCH=$haiku_cpu \
	-DSWIFT_SDK_HAIKU_ARCH_${haiku_cpu}_PATH="$sysroot" \
	-DSWIFT_NATIVE_SWIFT_TOOLS_PATH="$xcode_bin" \
	-DSWIFT_NATIVE_CLANG_TOOLS_PATH="$xcode_bin" \
	-DSWIFT_NATIVE_LLVM_TOOLS_PATH="$llvm_bin" \
	-DSWIFT_BUILD_RUNTIME_WITH_HOST_COMPILER=YES \
	-DSWIFT_USE_LINKER=lld \
	-DSWIFT_INCLUDE_TOOLS=NO -DSWIFT_INCLUDE_TESTS=NO -DSWIFT_INCLUDE_DOCS=NO \
	-DSWIFT_BUILD_SOURCEKIT=NO -DSWIFT_BUILD_REMOTE_MIRROR=NO \
	-DSWIFT_BUILD_DYNAMIC_STDLIB=YES -DSWIFT_BUILD_STATIC_STDLIB=NO \
	-DSWIFT_BUILD_DYNAMIC_SDK_OVERLAY=YES -DSWIFT_BUILD_STATIC_SDK_OVERLAY=NO \
	-DSWIFT_STDLIB_ASSERTIONS=NO -DSWIFT_STDLIB_BUILD_PRIVATE=NO \
	-DSWIFT_STDLIB_EXTRA_C_COMPILE_FLAGS=-Wno-error=c++98-compat-extra-semi \
	-DSWIFT_STDLIB_EXTRA_SWIFT_COMPILE_FLAGS="-Xcc;$haiku_tls;-Xcc;-ivfsoverlay;-Xcc;$build/glibc-vfs.yaml;-Xcc;-ivfsoverlay;-Xcc;$build/libstdcxx-vfs.yaml;-no-verify-emitted-module-interface" \
	-DSWIFT_ENABLE_EXPERIMENTAL_STRING_PROCESSING=YES \
	-DSWIFT_PATH_TO_STRING_PROCESSING_SOURCE="$root/swift-experimental-string-processing" \
	-DSWIFT_ENABLE_EXPERIMENTAL_CONCURRENCY=YES \
	-DSWIFT_STDLIB_SINGLE_THREADED_CONCURRENCY=NO -DSWIFT_CONCURRENCY_GLOBAL_EXECUTOR=dispatch \
	-DSWIFT_ENABLE_SYNCHRONIZATION=YES \
	-DSWIFT_ENABLE_EXPERIMENTAL_DISTRIBUTED=NO -DSWIFT_ENABLE_EXPERIMENTAL_OBSERVATION=YES \
	-DSWIFT_ENABLE_EXPERIMENTAL_DIFFERENTIABLE_PROGRAMMING=NO \
	-DSWIFT_ENABLE_BACKTRACING=NO -DSWIFT_ENABLE_RUNTIME_MODULE=NO -DSWIFT_ENABLE_VOLATILE=NO \
	-DSWIFT_ENABLE_DISPATCH=YES -DSWIFT_PATH_TO_LIBDISPATCH_SOURCE="$root/swift-corelibs-libdispatch" \
	-Ddispatch_DIR="$dispatch/cmake/modules" \
	-DSWIFT_ENABLE_EXPERIMENTAL_CXX_INTEROP=YES

# swift-stdlib-haiku is not in "all" but owns the libstdc++ modulemap copy that install expects.
ninja -C "$build" all swift-stdlib-haiku
ninja -C "$build" install
glibc_vfs "$prefix/lib/swift/haiku/$haiku_cpu" "$prefix/lib/swift/haiku/$haiku_cpu/glibc-vfs.yaml"
libstdcxx_vfs "$prefix/lib/swift/haiku" "$prefix/lib/swift/haiku/$haiku_cpu"
# The headers C++ code needs to include a generated Swift header (swiftToCxx/) or to annotate its
# types for Swift (swift/bridging), installed where the compiler build installs them; they are
# plain copies of these sources, so they need no compiler build.
mkdir -p "$prefix/lib/swift/swiftToCxx" "$prefix/include/swift"
cp "$root/swift/lib/PrintAsClang/_SwiftCxxInteroperability.h" \
	"$root/swift/lib/PrintAsClang/_SwiftStdlibCxxOverlay.h" \
	"$root/swift/lib/PrintAsClang/experimental-interoperability-version.json" "$prefix/lib/swift/swiftToCxx/"
cp "$root/swift/lib/ClangImporter/SwiftBridging/swift/bridging" \
	"$root/swift/lib/ClangImporter/SwiftBridging/swift/bridging.modulemap" "$prefix/include/swift/"
cp "$root/swift/lib/ClangImporter/SwiftBridging/module.modulemap" "$prefix/include/"
# shortcut: Xcode ships no swift-autolink-extract, which swiftc needs to link ELF programs. It is
# a mode of swift-frontend picked by argv[0]; swiftc-haiku.sh passes -tools-directory to find it.
mkdir -p "$prefix/bin"
ln -sf "$xcode_bin/swift-frontend" "$prefix/bin/swift-autolink-extract"
# shortcut: for -emit-library -static, swiftc runs "ar" from -tools-directory or else Xcode's,
# which only archives Mach-O (it writes an empty archive for ELF objects). Drop with the above.
ln -sf "$llvm_bin/llvm-ar" "$prefix/bin/ar"
# shortcut: with -sdk, swiftc links <sdk>/usr/lib/swift/haiku/aarch64/swiftrt.o, not the one in
# -resource-dir. Link it into the sysroot until there is a real Swift SDK bundle layout.
# The link is shared by both TLS variants (swiftrt.o has no TLS), so the native one keeps it.
mkdir -p "$sysroot/usr/lib/swift/haiku/$haiku_cpu"
[ -n "$haiku_variant" ] && [ -e "$sysroot/usr/lib/swift/haiku/$haiku_cpu/swiftrt.o" ] ||
	ln -sf "$prefix/lib/swift/haiku/$haiku_cpu/swiftrt.o" "$sysroot/usr/lib/swift/haiku/$haiku_cpu/swiftrt.o"
du -sh "$build" "$prefix"
