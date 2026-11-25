#!/bin/sh
## @file build-swiftpm-haiku.sh
## @brief Cross-build the Swift Package Manager (../swiftpm) to run on RenkuOS (aarch64-unknown-haiku)
##        on this Mac, and install it into the toolchain of scripts/build-swift-compiler-haiku.sh.
##
## @details Built as build-swift-driver-haiku.sh builds swift-driver: Xcode's clang with the sysroot,
## scripts/swiftc-haiku.sh, static libraries, one CMake tree per project in
## build/swiftpm-haiku-arm64/<project>. TSC, llbuild (with llbuildSwift), swift-argument-parser,
## SQLite and SwiftDriver are not rebuilt: their build-tree CMake packages in
## build/swift-driver-haiku-arm64 are used. Built here, in this order (Utilities/bootstrap's order):
##   swift-system, swift-collections, swift-tools-protocols, swift-asn1, swift-crypto (BoringSSL),
##   swift-certificates, swift-build (Swift Build: SwiftPM 6.4 needs it to link, even with the
##   native build system), then swiftpm's multi-call swift-package-manager with a static copy of
##   swift-syntax (SWIFTPM_PATH_TO_SWIFT_SYNTAX_SOURCE), and swiftpm's Runtimes project (the shared
##   PackageDescription, CompilerPluginSupport and PackagePlugin that manifests and plugins link).
## Installs into build/haiku-arm64-toolchain/usr, as swiftpm/Utilities/bootstrap installs:
##   bin/swift-package       the multi-call binary (as swift-package-manager it would need
##                           SWIFTPM_EXEC_NAME, see Sources/swift-package-manager/SwiftPM.swift);
##   bin/swift-build, swift-test, swift-run, swift-sdk  symlinks to swift-package;
##   lib/swift/pm/ManifestAPI  libPackageDescription.so, libCompilerPluginSupport.so and modules;
##   lib/swift/pm/PluginAPI    libPackagePlugin.so and its module;
##   share/pm/config.json and Swift Build's share/pm/SwiftBuild_*.resources.
## lib/libIndexStore.so* (swift test's test discovery) is installed by build-llvm-haiku.sh; this only
## checks it is there.
## The executable finds the SDK in lib/swift/haiku through RUNPATH $ORIGIN/../lib/swift/haiku; the
## runtime libraries through $ORIGIN/../../haiku (set by swiftpm's Runtimes CMake).
## The Haiku port is patches/{swift-system,swift-crypto,swift-certificates,swift-build,swiftpm}.patch
## (scripts/apply-patches.sh); on Haiku SwiftPM defaults to --build-system native.
## Checks, which fail the script: the installed ELF files have no R_AARCH64_TLS* relocation (the
## toolchain is emulated TLS). Prints their NEEDED and RUNPATH entries.
##
## @pre scripts/build-swift-driver-haiku.sh done (this reuses its build tree), the clones patched,
##      Xcode, about 10 GiB free.
## @note Re-running reuses the build trees; delete build/swiftpm-haiku-arm64 for a clean build.
## @see tests/native-swift/run.sh for how to copy the toolchain to a VM.
set -eu
root=$(cd "$(dirname "$0")/.." && pwd)
sysroot=$root/sysroot/haiku-arm64
drv=$root/build/swift-driver-haiku-arm64
build=$root/build/swiftpm-haiku-arm64
prefix=$root/build/haiku-arm64-toolchain/usr
llvm_bin=$root/build/host-llvm/bin
export PATH="$root/build/host-tools/bin:$llvm_bin:$PATH"

df -h "$root"
[ -f "$drv/cmake/modules/SwiftDriverConfig.cmake" ] ||
	{ echo "no $drv: run scripts/build-swift-driver-haiku.sh first" >&2; exit 1; }
[ -e "$prefix/lib/libIndexStore.so" ] ||
	{ echo "no $prefix/lib/libIndexStore.so: run scripts/build-llvm-haiku.sh first" >&2; exit 1; }

if ! mount | grep -q " on $sysroot "; then
	hdiutil attach -quiet -nobrowse -mountpoint "$sysroot" "$root/sysroot.sparseimage"
fi

. "$root/scripts/haiku-arm64-flags.sh"

## @brief Configure one CMake project for Haiku with the flags of build-swift-driver-haiku.sh.
## @param 1 source directory; @param 2 build directory; further arguments go to cmake.
configure() {
	src=$1 bld=$2
	shift 2
	cmake -G Ninja -S "$src" -B "$bld" \
		-DCMAKE_BUILD_TYPE=Release \
		-DCMAKE_SYSTEM_NAME=Haiku -DCMAKE_SYSTEM_PROCESSOR=aarch64 \
		-DCMAKE_SYSROOT="$sysroot" \
		-DCMAKE_C_COMPILER="$(xcrun -f clang)" -DCMAKE_CXX_COMPILER="$(xcrun -f clang++)" \
		-DCMAKE_C_COMPILER_TARGET=aarch64-unknown-haiku -DCMAKE_CXX_COMPILER_TARGET=aarch64-unknown-haiku \
		-DCMAKE_ASM_COMPILER_TARGET=aarch64-unknown-haiku \
		-DCMAKE_AR="$llvm_bin/llvm-ar" -DCMAKE_RANLIB="$llvm_bin/llvm-ranlib" \
		-DCMAKE_C_FLAGS="$haiku_tls" -DCMAKE_CXX_FLAGS="$haiku_tls" \
		-DCMAKE_LINKER_TYPE=HAIKU \
		-DCMAKE_C_USING_LINKER_HAIKU="--ld-path=$llvm_bin/ld.lld $haiku_ldflags" \
		-DCMAKE_CXX_USING_LINKER_HAIKU="--ld-path=$llvm_bin/ld.lld $haiku_ldflags" \
		-DCMAKE_Swift_USING_LINKER_HAIKU= \
		-DCMAKE_Swift_COMPILER="$root/scripts/swiftc-haiku.sh" \
		-DCMAKE_Swift_COMPILER_TARGET=aarch64-unknown-haiku \
		-DCMAKE_BUILD_WITH_INSTALL_RPATH=YES \
		-DFETCHCONTENT_FULLY_DISCONNECTED=ON \
		-DBUILD_TESTING=NO -DBUILD_EXAMPLES=NO \
		"$@"
}

# Swift links of executables pull in llbuild's and BoringSSL's C++, so they get libstdc++ and
# haiku-emutls-once.o (std::call_once, see its header) as in build-swift-driver-haiku.sh: SwiftPM's
# and Swift Build's own swbuild and SWBBuildServiceBundle (built, not installed).
swift_libs="-DCMAKE_Swift_STANDARD_LIBRARIES=$prefix/lib/haiku-emutls-once.o -lstdc++"

## @brief Configure and build one static dependency in $build/<name>.
## @param 1 clone name; further arguments go to cmake.
dep() {
	name=$1
	shift
	configure "$root/$name" "$build/$name" -DBUILD_SHARED_LIBS=NO "$swift_libs" "$@"
	ninja -C "$build/$name"
}

sqlite="-DSQLite3_INCLUDE_DIR=$root/swift-toolchain-sqlite/Sources/CSQLite/include
	-DSQLite3_LIBRARY=$drv/lib/libSQLite3.a"
from_drv="-DTSC_DIR=$drv/_deps/toolssupportcore-build/cmake/modules
	-DLLBuild_DIR=$drv/_deps/llbuild-build/cmake/modules
	-DArgumentParser_DIR=$drv/_deps/argumentparser-build/cmake/modules
	-DSwiftDriver_DIR=$drv/cmake/modules"
mods=$build/%s/cmake/modules
asn1=-DSwiftASN1_DIR=$(printf "$mods" swift-asn1)
crypto=-DSwiftCrypto_DIR=$(printf "$mods" swift-crypto)
system=-DSwiftSystem_DIR=$(printf "$mods" swift-system)
protocols=-DSwiftToolsProtocols_DIR=$(printf "$mods" swift-tools-protocols)

start=$(date +%s)
dep swift-system
dep swift-collections
dep swift-tools-protocols
dep swift-asn1
dep swift-crypto "$asn1"
dep swift-certificates "$asn1" "$crypto"
# shellcheck disable=SC2086 # $from_drv and $sqlite are lists of arguments
dep swift-build $from_drv $sqlite "$system" "$asn1" "$crypto" "$protocols"
echo "dependencies: $(( $(date +%s) - start )) s"

start=$(date +%s)
# shortcut: swift-syntax's install rule (AddSwiftHostLibrary.cmake) wants <name>.swiftmodule to be a
# directory, but a build without SWIFTSYNTAX_EMIT_MODULE makes it a file, so configuring a built tree
# fails; the tree is configured once. Delete build/swiftpm-haiku-arm64/swiftpm after changing the
# flags below, or when ninja's own re-run of cmake fails the same way.
[ -f "$build/swiftpm/build.ninja" ] ||
# shellcheck disable=SC2086
configure "$root/swiftpm" "$build/swiftpm" -DBUILD_SHARED_LIBS=NO -DSwiftPM_ENABLE_RUNTIME=NO \
	-DCMAKE_INSTALL_RPATH='$ORIGIN/../lib/swift/haiku' \
	"$swift_libs" \
	$from_drv $sqlite "$system" "$asn1" "$crypto" "$protocols" \
	-DSwiftCollections_DIR="$(printf "$mods" swift-collections)" \
	-DSwiftCertificates_DIR="$(printf "$mods" swift-certificates)" \
	-DSwiftBuild_DIR="$(printf "$mods" swift-build)" \
	-DCMAKE_DISABLE_FIND_PACKAGE_SwiftSyntax=YES \
	-DSWIFTPM_PATH_TO_SWIFT_SYNTAX_SOURCE="$root/swift-syntax"
ninja -C "$build/swiftpm" swift-package-manager
echo "swiftpm: $(( $(date +%s) - start )) s"

# The runtime libraries are shared: manifests and plugins link them at run time on RenkuOS.
start=$(date +%s)
# shortcut: the check of the emitted .swiftinterface runs a frontend without swiftc-haiku.sh's
# -Xcc -ivfsoverlay for the Glibc module map, so it cannot find SwiftGlibc and fails (as for the
# stdlib in build-stdlib-haiku.sh); it is skipped. Drop with a host compiler that knows Haiku.
configure "$root/swiftpm/Sources/Runtimes" "$build/runtimes" -DBUILD_SHARED_LIBS=YES \
	-DCMAKE_Swift_FLAGS=-no-verify-emitted-module-interface \
	-DCMAKE_INSTALL_PREFIX="$prefix" -DCMAKE_INSTALL_LIBDIR=lib
ninja -C "$build/runtimes"
echo "runtimes: $(( $(date +%s) - start )) s"

cp "$build/swiftpm/bin/swift-package-manager" "$prefix/bin/swift-package"
for name in swift-build swift-test swift-run swift-sdk; do
	ln -sf swift-package "$prefix/bin/$name"
done
rm -rf "$prefix/lib/swift/pm"
cmake --install "$build/runtimes"
mkdir -p "$prefix/share/pm"
cp "$root/swiftpm/Utilities/config.json" "$prefix/share/pm/"
cp -R "$build/swift-build/share/pm/" "$prefix/share/pm/"

elfs="$prefix/bin/swift-package $(find "$prefix/lib/swift/pm" -name '*.so' | sort)"
# shellcheck disable=SC2086
"$llvm_bin/llvm-readelf" -d $elfs | grep -E 'File:|NEEDED|RUNPATH'
# shellcheck disable=SC2086
if "$llvm_bin/llvm-readelf" -r $elfs | grep -E 'File:|R_AARCH64_TLS' | grep -B1 R_AARCH64_TLS; then
	echo "TLS relocations above: the toolchain is emulated TLS" >&2
	exit 1
fi
ls -l "$prefix/bin" | grep -E 'swift-(package|build|test|run|sdk)'
find "$prefix/lib/swift/pm" "$prefix/share/pm" -maxdepth 1
du -sh "$build" "$prefix/bin/swift-package" "$prefix/lib/swift/pm" "$prefix/share/pm"
