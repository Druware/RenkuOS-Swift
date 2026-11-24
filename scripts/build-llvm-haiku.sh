#!/bin/sh
# Cross-build LLVM, clang and lld from llvm-project for aarch64-unknown-haiku (the binaries run on
# RenkuOS) on this Mac with Xcode's clang against sysroot/haiku-arm64, and install them into
# build/haiku-arm64-toolchain/usr: bin/ (clang, clang++, ld.lld and the LLVM binutils), the static
# LLVM and clang libraries with their CMake packages (lib/cmake/{llvm,clang}), the headers,
# and clang's resource dir (lib/clang/<version>) with its headers. The library components also
# bring the few shared libraries LLVM and clang define (libLTO, libclang, libclang-cpp, ...).
# Release with assertions, as Swift's CI builds LLVM, with the AArch64 and X86 targets. This is what a cross-built Swift
# compiler links against; the Swift compiler itself is not built here.
# The tblgens and llvm-config come from build/host-llvm/bin (LLVM_NATIVE_TOOL_DIR), so no native
# build tree is configured inside this one.
# The clang driver patch (patches/llvm-project.patch) makes the installed clang target RenkuOS as
# it is today without extra flags; this build itself still passes the loader workarounds from
# haiku-arm64-flags.sh, since Xcode's clang does not have that patch. Every LLVM executable and
# shared library links scripts/haiku-emutls-once.cpp (std::call_once under emulated TLS), which is
# also installed as lib/haiku-emutls-once.o for whatever links the installed static libraries.
# Needs: sysroot/haiku-arm64 (scripts/extract-sysroot.sh; attached here if it is not),
# build/host-tools and build/host-llvm (scripts/build-host-tools.sh), Xcode, at least 60 GiB free.
# Re-running reuses the build tree; delete build/llvm-haiku-arm64 for a clean build.
# Test: tests/native-clang/run.sh.
set -eu
root=$(cd "$(dirname "$0")/.." && pwd)
sysroot=$root/sysroot/haiku-arm64
build=$root/build/llvm-haiku-arm64
prefix=$root/build/haiku-arm64-toolchain/usr
llvm_bin=$root/build/host-llvm/bin
export PATH="$root/build/host-tools/bin:$llvm_bin:$PATH"

df -h "$root"
free_gib=$(df -g "$root" | awk 'NR == 2 { print $4 }')
[ "$free_gib" -ge 60 ] || { echo "only $free_gib GiB free, need 60" >&2; exit 1; }
[ -x "$llvm_bin/clang-tblgen" ] ||
	{ echo "no $llvm_bin/clang-tblgen: run scripts/build-host-tools.sh first" >&2; exit 1; }

if ! mount | grep -q " on $sysroot "; then
	hdiutil attach -quiet -nobrowse -mountpoint "$sysroot" "$root/sysroot.sparseimage"
fi

. "$root/scripts/haiku-arm64-flags.sh"

mkdir -p "$build"
once=$build/haiku-emutls-once.o
xcrun clang++ --target=aarch64-unknown-haiku --sysroot="$sysroot" $haiku_tls -fPIC -O2 \
	-c "$root/scripts/haiku-emutls-once.cpp" -o "$once"
ldflags="--ld-path=$llvm_bin/ld.lld $haiku_ldflags $once"

# Only these components are built and installed (ninja install-distribution), not every LLVM and
# clang tool; the libraries, headers and CMake packages are what Swift builds against.
components="clang;clang-resource-headers;lld"
components="$components;llvm-ar;llvm-ranlib;llvm-objcopy;llvm-strip;llvm-readelf;llvm-nm;llvm-objdump"
components="$components;llvm-config;llvm-tblgen"
components="$components;llvm-libraries;llvm-headers;cmake-exports"
components="$components;clang-libraries;clang-headers;clang-cmake-exports"

# zlib and zstd are in the sysroot and RenkuOS's base system; FORCE_ON fails instead of silently
# dropping them. libxml2 only serves llvm-mt and Windows manifests, libedit only line editing.
cmake -G Ninja -S "$root/llvm-project/llvm" -B "$build" \
	-DCMAKE_BUILD_TYPE=Release -DLLVM_ENABLE_ASSERTIONS=ON \
	-DCMAKE_SYSTEM_NAME=Haiku -DCMAKE_SYSTEM_PROCESSOR=aarch64 \
	-DCMAKE_SYSROOT="$sysroot" \
	-DCMAKE_C_COMPILER="$(xcrun -f clang)" -DCMAKE_CXX_COMPILER="$(xcrun -f clang++)" \
	-DCMAKE_C_COMPILER_TARGET=aarch64-unknown-haiku -DCMAKE_CXX_COMPILER_TARGET=aarch64-unknown-haiku \
	-DCMAKE_ASM_COMPILER_TARGET=aarch64-unknown-haiku \
	-DCMAKE_AR="$llvm_bin/llvm-ar" -DCMAKE_RANLIB="$llvm_bin/llvm-ranlib" \
	-DCMAKE_C_FLAGS="$haiku_tls" -DCMAKE_CXX_FLAGS="$haiku_tls" \
	-DCMAKE_EXE_LINKER_FLAGS="$ldflags" -DCMAKE_SHARED_LINKER_FLAGS="$ldflags" \
	-DCMAKE_MODULE_LINKER_FLAGS="$ldflags" \
	-DCMAKE_INSTALL_PREFIX="$prefix" \
	-DLLVM_HOST_TRIPLE=aarch64-unknown-haiku \
	-DLLVM_NATIVE_TOOL_DIR="$llvm_bin" \
	-DLLVM_ENABLE_PROJECTS="clang;lld" \
	-DLLVM_TARGETS_TO_BUILD="AArch64;X86" \
	-DLLVM_DISTRIBUTION_COMPONENTS="$components" \
	-DLLVM_INCLUDE_TESTS=OFF -DLLVM_INCLUDE_BENCHMARKS=OFF -DLLVM_INCLUDE_EXAMPLES=OFF \
	-DLLVM_INCLUDE_DOCS=OFF -DLLVM_ENABLE_BINDINGS=OFF \
	-DLLVM_ENABLE_ZLIB=FORCE_ON -DLLVM_ENABLE_ZSTD=FORCE_ON \
	-DLLVM_ENABLE_LIBXML2=OFF -DLLVM_ENABLE_LIBEDIT=OFF -DLLVM_ENABLE_LIBPFM=OFF

start=$(date +%s)
ninja -C "$build" install-distribution
echo "build and install: $(( $(date +%s) - start )) s"
cp "$once" "$prefix/lib/haiku-emutls-once.o"
"$llvm_bin/llvm-readelf" -d "$prefix/bin/clang" | grep -E 'NEEDED|RUNPATH'
du -sh "$build" "$prefix"
